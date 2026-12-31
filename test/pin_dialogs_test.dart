import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:raritio/widgets/pin_dialogs.dart';

void main() {
  void useSmallPhoneWithKeyboard(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 760);
    // Simulates a soft keyboard covering the bottom 280 logical pixels.
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
  }

  testWidgets(
    'create PIN dialog stays compact above the keyboard and never lets the '
    'buttons cover the repeat field',
    (tester) async {
      useSmallPhoneWithKeyboard(tester);
      String? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showCreatePinDialog(
                      context,
                      title: 'Nastav si PIN',
                      subtitle: 'PIN chráni zálohy a je súčasťou obnovy.',
                    );
                  },
                  child: const Text('Otvoriť'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Otvoriť'));
      await tester.pumpAndSettle();

      final first = find.byKey(const ValueKey('pin-create-first'));
      final second = find.byKey(const ValueKey('pin-create-second'));
      final save = find.byKey(const ValueKey('pin-create-save'));
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(save, findsOneWidget);

      // Compact dialog: it fits above the simulated keyboard.
      final keyboardTop = 760 - 280;
      final dialogRect = tester.getRect(
        find.byKey(const ValueKey('pin-dialog-surface')),
      );
      expect(dialogRect.height, lessThan(360));
      expect(dialogRect.bottom, lessThanOrEqualTo(keyboardTop));

      // The repeat field and the action row do not overlap.
      final firstRect = tester.getRect(first);
      final secondRect = tester.getRect(second);
      final saveRect = tester.getRect(save);
      expect(secondRect.top, greaterThan(firstRect.bottom));
      expect(saveRect.top, greaterThanOrEqualTo(secondRect.bottom));
      expect(saveRect.bottom, lessThanOrEqualTo(keyboardTop));
      expect(tester.takeException(), isNull);

      // Typing the sixth digit in the first field jumps to the repeat field.
      await tester.enterText(first, '258036');
      await tester.pump();
      final secondEditable = tester.widget<EditableText>(
        find.descendant(of: second, matching: find.byType(EditableText)),
      );
      expect(secondEditable.focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);

      await tester.enterText(second, '258036');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(result, '258036');
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('create PIN dialog keeps its error visible and does not close',
      (tester) async {
    useSmallPhoneWithKeyboard(tester);
    String? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showCreatePinDialog(context, title: 'PIN');
                },
                child: const Text('Otvoriť'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Otvoriť'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('pin-create-first')),
      '123456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pin-create-second')),
      '654321',
    );
    await tester.tap(find.byKey(const ValueKey('pin-create-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pin-create-error')), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(result, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('verify PIN dialog fits above the keyboard and validates the PIN',
      (tester) async {
    useSmallPhoneWithKeyboard(tester);
    bool? verified;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  verified = await showVerifyPinDialog(
                    context,
                    title: 'Zadaj PIN',
                    subtitle: 'PIN overí, že si to naozaj ty.',
                    verify: (pin) async => pin == '123456',
                  );
                },
                child: const Text('Overiť'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Overiť'));
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('pin-verify-input'));
    final submit = find.byKey(const ValueKey('pin-verify-submit'));
    final keyboardTop = 760 - 280;
    expect(
      tester.getRect(find.byKey(const ValueKey('pin-dialog-surface'))).height,
      lessThan(320),
    );
    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(keyboardTop));

    await tester.enterText(input, '111111');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pin-verify-error')), findsOneWidget);

    await tester.enterText(input, '123456');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(verified, isTrue);
    expect(find.byType(Dialog), findsNothing);
  });
}
