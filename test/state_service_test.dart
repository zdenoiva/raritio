import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/state_service.dart';

void main() {
  final service = StateService();

  test('createBackup wraps state in an envelope', () {
    final stateJson = jsonEncode({
      'binders': [
        {'id': 'b1', 'name': 'Balík', 'cards': <dynamic>[]},
      ],
      'currentBinderId': 'b1',
    });

    final backup = service.createBackup(stateJson);
    final decoded = jsonDecode(backup) as Map<String, dynamic>;

    expect(decoded['app'], 'raritio');
    expect(decoded['version'], 3);
    expect(decoded['state'], isA<Map>());
    expect((decoded['state'] as Map)['binders'], isA<List>());
  });

  test('backup can carry account session metadata', () {
    final stateJson = jsonEncode({'binders': <dynamic>[]});
    final backup = service.createBackup(
      stateJson,
      account: {
        'userId': 'u1',
        'nickname': 'Tester',
        'friendCode': 'ABC123',
        'refreshToken': 'refresh',
      },
    );
    final envelope = service.extractEnvelope(backup);
    expect(envelope, isNotNull);
    expect((envelope!['account'] as Map)['friendCode'], 'ABC123');
    expect(service.extractState(backup), isNotNull);
  });

  test('backup can carry device secrets for a full transfer', () {
    final stateJson = jsonEncode({
      'binders': <dynamic>[],
      'settings': {'autoBackup': true, 'performanceMode': 'auto'},
    });
    final backup = service.createBackup(
      stateJson,
      secrets: {
        'ximilarToken': 'test-token',
        'appLockEnabled': true,
      },
    );
    final envelope = service.extractEnvelope(backup)!;
    final secrets = envelope['secrets'] as Map;
    expect(secrets['ximilarToken'], 'test-token');
    expect(secrets['appLockEnabled'], true);
    final state = envelope['state'] as Map;
    expect((state['settings'] as Map)['autoBackup'], true);
  });

  test('extractState accepts a backup envelope', () {
    final state = {
      'binders': [
        {'id': 'b1', 'name': 'Balík', 'cards': <dynamic>[]},
      ],
      'currentBinderId': 'b1',
    };

    final backup = jsonEncode({'app': 'raritio', 'version': 1, 'state': state});

    final extracted = service.extractState(backup);

    expect(extracted, isNotNull);
    expect(extracted!['currentBinderId'], 'b1');
  });

  test('extractState accepts the old Holodex backup envelope', () {
    final backup = jsonEncode({
      'app': 'holodex_tcg',
      'version': 1,
      'state': {'binders': <dynamic>[], 'currentBinderId': 'b1'},
    });

    final extracted = service.extractState(backup);

    expect(extracted, isNotNull);
    expect(extracted!['currentBinderId'], 'b1');
  });

  test('extractState accepts a raw state object', () {
    final raw = jsonEncode({'binders': <dynamic>[], 'currentBinderId': 'b1'});

    final extracted = service.extractState(raw);

    expect(extracted, isNotNull);
    expect(extracted!['binders'], isA<List>());
  });

  test('extractState rejects invalid files', () {
    expect(service.extractState('not json'), isNull);
    expect(service.extractState(jsonEncode({'foo': 'bar'})), isNull);
    expect(
      service.extractState(jsonEncode({'app': 'raritio', 'state': {}})),
      isNull,
    );
  });

  test('backup file name uses the encrypted backup extension', () {
    final name = service.backupFileName();

    expect(name, startsWith('raritio-zaloha-'));
    expect(name, endsWith('.raritio'));
  });
}
