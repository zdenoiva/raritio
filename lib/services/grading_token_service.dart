import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Ximilar (Card Grader) API token.
///
/// The token is stored only on this device in Android Keystore-backed secure
/// storage and is never baked into the APK from a build secret. It is included
/// in PIN-encrypted backups so grading can be restored on a new device.
class GradingTokenService {
  static const String _storageKey = 'ximilar_card_grader_token';

  GradingTokenService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<String> getToken() async {
    try {
      return (await _storage.read(key: _storageKey))?.trim() ?? '';
    } catch (_) {
      // Secure storage may be unavailable on a freshly reset device.
      return '';
    }
  }

  Future<bool> isConfigured() async {
    return (await getToken()).isNotEmpty;
  }

  Future<void> saveToken(String token) async {
    final value = token.trim();
    if (value.isEmpty) {
      await clearToken();
      return;
    }
    await _storage.write(key: _storageKey, value: value);
  }

  Future<void> clearToken() async {
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {}
  }
}
