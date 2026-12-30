import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/app_pin_service.dart';
import 'package:raritio/services/app_security_controller.dart';

import 'app_pin_service_test.dart' show MemorySecretStore;

void main() {
  const pin = '246813';

  test('locks on cold start only when app lock is enabled', () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    await service.createPin(pin, enableAppLock: true);

    final controller = AppLockController(service);
    await controller.initialize();
    expect(controller.ready, isTrue);
    expect(controller.locked, isTrue);

    expect(await controller.unlock('111111'), isFalse);
    expect(controller.locked, isTrue);
    expect(await controller.unlock(pin), isTrue);
    expect(controller.locked, isFalse);
  });

  test('app lock disabled by default stays unlocked', () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    await service.createPin(pin);
    final controller = AppLockController(service);
    await controller.initialize();
    expect(controller.hasPin, isTrue);
    expect(controller.appLockEnabled, isFalse);
    expect(controller.locked, isFalse);
  });

  test('re-locks after a longer background stay', () async {
    final store = MemorySecretStore();
    final service = AppPinService(store: store, iterations: 10000);
    await service.load();
    await service.createPin(pin, enableAppLock: true);
    final controller = AppLockController(service);
    await controller.initialize();
    await controller.unlock(pin);

    final start = DateTime(2026, 12, 30, 12);
    controller.onAppPaused(start);
    controller.onAppResumed(start.add(const Duration(seconds: 30)));
    expect(controller.locked, isFalse);

    controller.onAppPaused(start);
    controller.onAppResumed(start.add(const Duration(seconds: 61)));
    expect(controller.locked, isTrue);
  });
}
