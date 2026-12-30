import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PinBackupParameters {
  const PinBackupParameters({required this.salt, required this.iterations});

  final List<int> salt;
  final int iterations;
}

/// Backups are encrypted with AES-256-GCM.
///
/// New backups (v3) use a key derived from the user's 6-digit PIN with
/// PBKDF2-SHA256; the random salt and iteration count are stored in the header
/// so another device can decrypt after the PIN is entered. Legacy v2 backups
/// (app key, device key or password) remain supported for restore only.
class BackupCryptoService {
  BackupCryptoService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const int _iterations = 120000;
  static const int pinIterations = 210000;
  static const int minPinIterations = 10000;
  static const int maxPinIterations = 2000000;
  static const String pinKdf = 'pin-pbkdf2-sha256';
  static const String _deviceKeyName = 'raritio_backup_device_key';
  static const String _appKeySeed =
      'raritio-backup-app-v1-7c4f2a91e83b5d60a1c9f4e2b7d86350';

  final FlutterSecureStorage _storage;
  final Random _random = Random.secure();

  /// Encrypts a backup with the key derived from the user's PIN. The salt and
  /// iteration count are stored in the header so another device can derive the
  /// same key after the user enters the PIN.
  Future<String> encryptWithPinKey(
    String plaintext, {
    required SecretKey key,
    required List<int> salt,
    required int iterations,
  }) async {
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: key,
    );
    return jsonEncode({
      'format': 'raritio-backup',
      'version': 3,
      'encryption': 'aes-256-gcm',
      'kdf': pinKdf,
      'iterations': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'ciphertext': base64Encode(box.cipherText),
    });
  }

  /// Convenience helper used by tests and migration tooling. The app itself
  /// uses the cached key from [AppPinService] so automatic backups do not need
  /// the PIN on every launch.
  Future<String> encryptWithPin(
    String plaintext,
    String pin, {
    List<int>? salt,
    int iterations = pinIterations,
  }) async {
    final actualSalt = salt ?? _randomBytes(16);
    final key = await _deriveKeyWithIterations(pin, actualSalt, iterations);
    return encryptWithPinKey(
      plaintext,
      key: key,
      salt: actualSalt,
      iterations: iterations,
    );
  }

  Future<String> decryptWithPin(String payload, String pin) async {
    final map = _parse(payload);
    final params = _pinParameters(map);
    final key = await _deriveKeyWithIterations(
      pin,
      params.salt,
      params.iterations,
    );
    return _decryptBox(map, key);
  }

  /// Returns the PIN KDF header, or null when this is not a PIN backup.
  PinBackupParameters? pinParameters(String payload) {
    try {
      final map = _parse(payload);
      if (map['kdf'] != pinKdf) return null;
      return _pinParameters(map);
    } catch (_) {
      return null;
    }
  }

  PinBackupParameters _pinParameters(Map<String, dynamic> map) {
    if (map['kdf'] != pinKdf) {
      throw const FormatException('Záloha nie je chránená PINom.');
    }
    final iterations = int.tryParse('${map['iterations'] ?? ''}') ?? 0;
    if (iterations < minPinIterations || iterations > maxPinIterations) {
      throw const FormatException('Neplatné parametre šifrovania zálohy.');
    }
    final saltRaw = map['salt'];
    if (saltRaw is! String || saltRaw.isEmpty) {
      throw const FormatException('Záloha nemá soľ.');
    }
    final salt = base64Decode(saltRaw);
    if (salt.length < 16 || salt.length > 64) {
      throw const FormatException('Neplatná soľ zálohy.');
    }
    return PinBackupParameters(salt: salt, iterations: iterations);
  }

  Future<String> encryptWithPassword(String plaintext, String password) async {
    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(password, salt);
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      nonce: nonce,
    );
    return jsonEncode({
      'format': 'raritio-backup',
      'version': 2,
      'encryption': 'aes-256-gcm',
      'kdf': 'pbkdf2-sha256',
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'ciphertext': base64Encode(box.cipherText),
    });
  }

  Future<String> decryptWithPassword(String payload, String password) async {
    final map = _parse(payload);
    if (map['kdf'] != 'pbkdf2-sha256') {
      throw const FormatException('Záloha nie je chránená heslom.');
    }
    final salt = base64Decode(map['salt'] as String);
    final key = await _deriveKey(password, salt);
    return _decryptBox(map, key);
  }

  Future<String> encryptWithAppKey(String plaintext) async {
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: _appKey(),
    );
    return jsonEncode({
      'format': 'raritio-backup',
      'version': 2,
      'encryption': 'aes-256-gcm',
      'kdf': 'app',
      'keyId': 'raritio-app-v1',
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'ciphertext': base64Encode(box.cipherText),
    });
  }

  Future<String> decryptWithAppKey(String payload) async {
    final map = _parse(payload);
    if (map['kdf'] != 'app') {
      throw const FormatException('Záloha nie je šifrovaná app kľúčom.');
    }
    return _decryptBox(map, _appKey());
  }

  Future<String> encryptWithDeviceKey(String plaintext) async {
    final key = await _deviceKey();
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: key,
    );
    return jsonEncode({
      'format': 'raritio-backup',
      'version': 2,
      'encryption': 'aes-256-gcm',
      'kdf': 'device',
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'ciphertext': base64Encode(box.cipherText),
    });
  }

  Future<String> decryptWithDeviceKey(String payload) async {
    final map = _parse(payload);
    if (map['kdf'] != 'device') {
      throw const FormatException('Záloha nie je viazaná na toto zariadenie.');
    }
    return _decryptBox(map, await _deviceKey());
  }

  bool isEncrypted(String payload) {
    try {
      return _parse(payload)['format'] == 'raritio-backup';
    } catch (_) {
      return false;
    }
  }

  String? encryptionKind(String payload) {
    try {
      return _parse(payload)['kdf']?.toString();
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _parse(String payload) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) throw const FormatException('Neplatná záloha.');
    final map = Map<String, dynamic>.from(decoded);
    if (map['format'] != 'raritio-backup' ||
        map['encryption'] != 'aes-256-gcm') {
      throw const FormatException('Neznámy formát zálohy.');
    }
    return map;
  }

  Future<SecretKey> _deriveKey(String password, List<int> salt) {
    return _deriveKeyWithIterations(password, salt, _iterations);
  }

  Future<SecretKey> _deriveKeyWithIterations(
    String password,
    List<int> salt,
    int iterations,
  ) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  Future<String> _decryptBox(Map<String, dynamic> map, SecretKey key) async {
    final box = SecretBox(
      base64Decode(map['ciphertext'] as String),
      nonce: base64Decode(map['nonce'] as String),
      mac: Mac(base64Decode(map['mac'] as String)),
    );
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
    return utf8.decode(clear);
  }

  SecretKey _appKey() {
    return SecretKey(sha256.convert(utf8.encode(_appKeySeed)).bytes);
  }

  Future<SecretKey> _deviceKey() async {
    final existing = await _storage.read(key: _deviceKeyName);
    if (existing != null && existing.isNotEmpty) {
      return SecretKey(base64Decode(existing));
    }
    final key = _randomBytes(32);
    await _storage.write(key: _deviceKeyName, value: base64Encode(key));
    return SecretKey(key);
  }

  List<int> _randomBytes(int length) {
    return List<int>.generate(length, (_) => _random.nextInt(256));
  }
}
