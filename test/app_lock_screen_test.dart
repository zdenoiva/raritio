import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/app_pin_service.dart';
import 'package:raritio/services/app_security_controller.dart';
import 'package:raritio/widgets/app_lock_screen.dart';

import 'app_pin_service_test.dart' show MemorySecretStore;

// UI-only fake: real PBKDF2 verification is covered by unit tests.
class _FakePinService extends AppPinService {
  _FakePinService() : super(store: MemorySecretStore(), iterations: 10000);

  @override
  Future<void> load() async {}

  @override
  bool get hasPin => true;

  @override
  bool get appLockEnabled => true;

  @override
  bool get backupKeyReady => true;

  @override
  Future<bool> verifyPin(String pin) async => pin == '246813';

  @override
  Future<void> setAppLockEnabled(bool enabled) async {}
}

Future<AppLockController> _lockedController() async {
  final controller = AppLockController(_FakePinService());
  await controller.initialize();
  return controller;
}

void main() {
  testWidgets('native lock screen unlocks with the correct six-digit PIN', (
    tester,
  ) async {
    final controller = await _lockedController();
    await tester.pumpWidget(
      MaterialApp(home: AppLockScreen(controller: controller)),
    );
    expect(find.text('Raritio je zamknuté'), findsOneWidget);
    expect(controller.locked, isTrue);

    for (final digit in '246813'.split('')) {
      await tester.tap(find.byKey(ValueKey('lock-key-$digit')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(controller.locked, isFalse);
  });

  testWidgets('wrong PIN shows an error and keeps the app locked', (
    tester,
  ) async {
    final controller = await _lockedController();
    await tester.pumpWidget(
      MaterialApp(home: AppLockScreen(controller: controller)),
    );
    for (final digit in '111111'.split('')) {
      await tester.tap(find.byKey(ValueKey('lock-key-$digit')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(controller.locked, isTrue);
    expect(find.text('Nesprávny PIN. Skús to znova.'), findsOneWidget);
    expect(find.text('Raritio je zamknuté'), findsOneWidget);
  });

  testWidgets('backspace removes the last entered digit', (tester) async {
    final controller = await _lockedController();
    await tester.pumpWidget(
      MaterialApp(home: AppLockScreen(controller: controller)),
    );
    await tester.tap(find.byKey(const ValueKey('lock-key-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lock-key-backspace')));
    await tester.pump();
    expect(controller.locked, isTrue);
    expect(find.text('Raritio je zamknuté'), findsOneWidget);
  });
}
