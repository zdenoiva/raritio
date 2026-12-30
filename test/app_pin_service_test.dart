import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/app_pin_service.dart';
import 'package:raritio/services/backup_crypto_service.dart';

class MemorySecretStore implements SecretStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

void main() {
  const pin = '246813';
  const otherPin = '864213';

  test('validates six-digit non-trivial PINs', () {
    expect(AppPinService.validatePin(pin), isNull);
    expect(AppPinService.validatePin('12345'), isNotNull);
    expect(AppPinService.validatePin('1234567'), isNotNull);
    expect(AppPinService.validatePin('abcdef'), isNotNull);
    expect(AppPinService.validatePin('111111'), isNotNull);
    expect(AppPinService.validatePin('123456'), isNotNull);
    expect(AppPinService.validatePin('654321'), isNotNull);
  });

  test('creates, verifies and changes a PIN without storing the PIN', () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    expect(service.hasPin, isFalse);
    expect(service.appLockEnabled, isFalse);

    await service.createPin(pin);
    expect(service.hasPin, isTrue);
    expect(service.backupKeyReady, isTrue);
    expect(service.appLockEnabled, isFalse);
    expect(store.values.values.any((value) => value.contains(pin)), isFalse);
    expect(await service.verifyPin(pin), isTrue);
    expect(await service.verifyPin(otherPin), isFalse);

    await service.changePin(pin, otherPin);
    expect(await service.verifyPin(pin), isFalse);
    expect(await service.verifyPin(otherPin), isTrue);
    expect(service.salt, hasLength(16));

    final reloaded = AppPinService(store: store, iterations: 10000);
    await reloaded.load();
    expect(reloaded.hasPin, isTrue);
    expect(await reloaded.verifyPin(otherPin), isTrue);
  });

  test('app lock flag survives reload and requires a PIN', () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    await expectLater(service.setAppLockEnabled(true), throwsStateError);

    await service.createPin(pin, enableAppLock: true);
    expect(service.appLockEnabled, isTrue);
    await service.setAppLockEnabled(false);
    expect(service.appLockEnabled, isFalse);

    final reloaded = AppPinService(store: store, iterations: 10000);
    await reloaded.load();
    expect(reloaded.appLockEnabled, isFalse);
  });

  test('PIN-derived key encrypts backups that decrypt on a fresh install',
      () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    await service.createPin(pin);
    final crypto = BackupCryptoService();
    const plain = '{"app":"raritio","state":{"binders":[]},"secrets":{"ximilarToken":"tok"}}';
    final encrypted = await crypto.encryptWithPinKey(
      plain,
      key: service.backupKey!,
      salt: service.salt!,
      iterations: service.activeIterations,
    );

    final params = crypto.pinParameters(encrypted)!;
    final fresh = AppPinService(store: MemorySecretStore(), iterations: 10000);
    await fresh.load();
    await fresh.adoptPin(pin, salt: params.salt, iterations: params.iterations);
    expect(fresh.hasPin, isTrue);
    expect(await fresh.verifyPin(pin), isTrue);
    expect(await crypto.decryptWithPin(encrypted, pin), plain);
    expect(jsonEncode(await fresh.backupKey!.extractBytes()), contains('['));
  });
}
