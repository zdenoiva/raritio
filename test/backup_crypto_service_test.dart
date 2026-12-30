import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/backup_crypto_service.dart';

void main() {
  final service = BackupCryptoService();

  test('encrypts and decrypts a backup with a password', () async {
    final plain = jsonEncode({
      'app': 'raritio',
      'state': {'binders': []},
    });
    final encrypted = await service.encryptWithPassword(
      plain,
      'test-heslo-123',
    );
    expect(encrypted, isNot(contains('binders')));
    expect(service.isEncrypted(encrypted), isTrue);
    expect(service.encryptionKind(encrypted), 'pbkdf2-sha256');
    expect(
      await service.decryptWithPassword(encrypted, 'test-heslo-123'),
      plain,
    );
  });

  test('encrypts and decrypts a passwordless app backup', () async {
    const plain = '{"app":"raritio","state":{"binders":[]}}';
    final encrypted = await service.encryptWithAppKey(plain);
    expect(encrypted, isNot(contains('binders')));
    expect(service.encryptionKind(encrypted), 'app');
    expect(await service.decryptWithAppKey(encrypted), plain);
  });

  test('rejects a wrong password', () async {
    final encrypted = await service.encryptWithPassword('secret', 'right-pass');
    expect(
      () => service.decryptWithPassword(encrypted, 'wrong-pass'),
      throwsA(anything),
    );
  });

  test('encrypts a v3 backup with PIN KDF header and decrypts it', () async {
    const plain = '{"app":"raritio","state":{"binders":[]}}';
    final encrypted = await service.encryptWithPin(
      plain,
      '246813',
      iterations: BackupCryptoService.minPinIterations,
    );
    final header = jsonDecode(encrypted) as Map<String, dynamic>;
    expect(header['version'], 3);
    expect(header['kdf'], BackupCryptoService.pinKdf);
    expect(encrypted, isNot(contains('binders')));
    expect(service.encryptionKind(encrypted), BackupCryptoService.pinKdf);
    final params = service.pinParameters(encrypted);
    expect(params, isNotNull);
    expect(params!.iterations, BackupCryptoService.minPinIterations);
    expect(params.salt.length, 16);
    expect(await service.decryptWithPin(encrypted, '246813'), plain);
    expect(
      () => service.decryptWithPin(encrypted, '111111'),
      throwsA(anything),
    );
  });

  test('rejects tampered or too-weak PIN KDF headers', () async {
    const plain = '{"app":"raritio"}';
    final encrypted = await service.encryptWithPin(
      plain,
      '246813',
      iterations: BackupCryptoService.minPinIterations,
    );
    final map = jsonDecode(encrypted) as Map<String, dynamic>;
    map['iterations'] = 5;
    expect(
      () => service.decryptWithPin(jsonEncode(map), '246813'),
      throwsA(anything),
    );
    map['iterations'] = 999999999;
    expect(
      () => service.decryptWithPin(jsonEncode(map), '246813'),
      throwsA(anything),
    );
  });
}
