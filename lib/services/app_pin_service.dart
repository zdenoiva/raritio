import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal secret storage used by the PIN service.
///
/// Production uses Android Keystore-backed [FlutterSecureStorage]; tests use
/// an in-memory implementation.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecretStore implements SecretStore {
  const FlutterSecretStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Owns the 6-digit app PIN, the backup encryption key derived from it and the
/// optional app-lock flag.
///
/// The PIN itself is never stored. Only a random salt, a verifier and the
/// derived backup key (in Android Keystore-backed storage) are kept. A backup
/// created on another device can re-derive the same key from the PIN and the
/// salt stored in the backup header.
class AppPinService {
  AppPinService({
    SecretStore? store,
    this.iterations = defaultIterations,
  }) : _store = store ?? const FlutterSecretStore();

  static const int defaultIterations = 210000;
  static const int pinLength = 6;

  static const String _saltKey = 'raritio_pin_salt_v1';
  static const String _verifierKey = 'raritio_pin_verifier_v1';
  static const String _backupKeyKey = 'raritio_pin_backup_key_v1';
  static const String _iterationsKey = 'raritio_pin_iterations_v1';
  static const String _appLockKey = 'raritio_app_lock_enabled';

  final SecretStore _store;
  final int iterations;
  final Random _random = Random.secure();

  bool _loaded = false;
  bool _hasPin = false;
  bool _appLockEnabled = false;
  int _activeIterations = defaultIterations;
  List<int>? _salt;
  String? _verifier;
  SecretKey? _backupKey;

  bool get loaded => _loaded;
  bool get hasPin => _hasPin;
  bool get appLockEnabled => _hasPin && _appLockEnabled;
  bool get backupKeyReady => _hasPin && _salt != null && _backupKey != null;
  int get activeIterations => _activeIterations;
  List<int>? get salt => _salt == null ? null : List<int>.unmodifiable(_salt!);
  SecretKey? get backupKey => _backupKey;

  /// Loads the PIN metadata from secure storage. Safe to call repeatedly.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final saltRaw = await _store.read(_saltKey);
      final verifier = await _store.read(_verifierKey);
      final keyRaw = await _store.read(_backupKeyKey);
      final iterationsRaw = await _store.read(_iterationsKey);
      final appLockRaw = await _store.read(_appLockKey);

      final salt = saltRaw == null || saltRaw.isEmpty
          ? null
          : base64Decode(saltRaw);
      final keyBytes = keyRaw == null || keyRaw.isEmpty
          ? null
          : base64Decode(keyRaw);
      if (salt != null &&
          salt.length >= 16 &&
          verifier != null &&
          verifier.isNotEmpty &&
          keyBytes != null &&
          keyBytes.length == 32) {
        _salt = salt;
        _verifier = verifier;
        _backupKey = SecretKey(keyBytes);
        _activeIterations =
            int.tryParse(iterationsRaw ?? '') ?? defaultIterations;
        _hasPin = true;
        _appLockEnabled = appLockRaw == 'true';
      } else {
        _clearFields();
      }
    } catch (_) {
      // Corrupt/unavailable secure storage must not brick the app.
      _clearFields();
    }
    _loaded = true;
  }

  static String? validatePin(String pin) {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      return 'PIN musí mať presne 6 číslic.';
    }
    if (pin.split('').toSet().length == 1) {
      return 'PIN nemôže mať všetky číslice rovnaké.';
    }
    var ascending = true;
    var descending = true;
    for (var i = 1; i < pin.length; i++) {
      final diff = pin.codeUnitAt(i) - pin.codeUnitAt(i - 1);
      if (diff != 1) ascending = false;
      if (diff != -1) descending = false;
    }
    if (ascending || descending) {
      return 'PIN nemôže byť rad číslic za sebou.';
    }
    return null;
  }

  /// Creates the PIN and derives the backup key. Does not enable app lock
  /// unless [enableAppLock] is true.
  Future<void> createPin(String pin, {bool enableAppLock = false}) async {
    await load();
    final problem = validatePin(pin);
    if (problem != null) throw FormatException(problem);
    final salt = _randomBytes(16);
    final pinKey = await _derivePinKey(pin, salt, iterations);
    final verifier = _verifierFor(pinKey);
    final backupKey = SecretKey(pinKey);
    await _persistPin(
      salt: salt,
      pinKey: pinKey,
      verifier: verifier,
      backupKey: backupKey,
      activeIterations: iterations,
    );
    _appLockEnabled = enableAppLock;
    await _store.write(_appLockKey, _appLockEnabled ? 'true' : 'false');
  }

  /// Adopts the PIN and key parameters from an existing backup after the
  /// correct PIN decrypted it. Keeps the current app-lock preference and makes
  /// future automatic backups on this device use the same PIN.
  Future<void> adoptPin(
    String pin, {
    required List<int> salt,
    required int iterations,
  }) async {
    await load();
    final safeIterations = iterations.clamp(10000, 2000000);
    final pinKey = await _derivePinKey(pin, salt, safeIterations);
    final verifier = _verifierFor(pinKey);
    final backupKey = SecretKey(pinKey);
    await _persistPin(
      salt: List<int>.from(salt),
      pinKey: pinKey,
      verifier: verifier,
      backupKey: backupKey,
      activeIterations: safeIterations,
    );
    await _store.write(_appLockKey, _appLockEnabled ? 'true' : 'false');
  }

  Future<bool> verifyPin(String pin) async {
    await load();
    if (!_hasPin || _salt == null || _verifier == null) return false;
    if (!RegExp(r'^\d+$').hasMatch(pin)) return false;
    final pinKey = await _derivePinKey(pin, _salt!, _activeIterations);
    return _constantTimeEquals(_verifierFor(pinKey), _verifier!);
  }

  Future<void> changePin(String oldPin, String newPin) async {
    await load();
    if (!await verifyPin(oldPin)) {
      throw const FormatException('Súčasný PIN nie je správny.');
    }
    if (oldPin == newPin) {
      throw const FormatException('Nový PIN musí byť iný ako pôvodný.');
    }
    await replaceVerifiedPin(newPin);
  }

  /// Replaces the PIN after the caller has already verified the old one (for
  /// example through the native confirmation dialog). Generates a fresh salt
  /// so old derived keys are not reused.
  Future<void> replaceVerifiedPin(String newPin) async {
    await load();
    final problem = validatePin(newPin);
    if (problem != null) throw FormatException(problem);
    final salt = _randomBytes(16);
    final pinKey = await _derivePinKey(newPin, salt, iterations);
    await _persistPin(
      salt: salt,
      pinKey: pinKey,
      verifier: _verifierFor(pinKey),
      backupKey: SecretKey(pinKey),
      activeIterations: iterations,
    );
    await _store.write(_appLockKey, _appLockEnabled ? 'true' : 'false');
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    await load();
    if (enabled && !_hasPin) {
      throw StateError('Najprv nastav PIN.');
    }
    _appLockEnabled = enabled;
    await _store.write(_appLockKey, enabled ? 'true' : 'false');
  }

  Future<void> _persistPin({
    required List<int> salt,
    required List<int> pinKey,
    required String verifier,
    required SecretKey backupKey,
    required int activeIterations,
  }) async {
    final keyBytes = await backupKey.extractBytes();
    await _store.write(_saltKey, base64Encode(salt));
    await _store.write(_verifierKey, verifier);
    await _store.write(_backupKeyKey, base64Encode(keyBytes));
    await _store.write(_iterationsKey, '$activeIterations');
    _salt = List<int>.from(salt);
    _verifier = verifier;
    _backupKey = SecretKey(keyBytes);
    _activeIterations = activeIterations;
    _hasPin = true;
  }

  Future<List<int>> _derivePinKey(
    String pin,
    List<int> salt,
    int rounds,
  ) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: rounds,
      bits: 256,
    );
    final key = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  String _verifierFor(List<int> pinKey) {
    return sha256
        .convert(utf8.encode('raritio-pin-verifier-v1:${base64Encode(pinKey)}'))
        .toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  List<int> _randomBytes(int length) {
    return List<int>.generate(length, (_) => _random.nextInt(256));
  }

  void _clearFields() {
    _salt = null;
    _verifier = null;
    _backupKey = null;
    _hasPin = false;
    _appLockEnabled = false;
    _activeIterations = defaultIterations;
  }
}
