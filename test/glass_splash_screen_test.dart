import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/widgets/glass_splash_screen.dart';

void main() {
  testWidgets('Glass Aurora splash shows the brand, tagline and loader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(home: GlassSplashScreen()),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.bySemanticsLabel('RARITIO'), findsOneWidget);
    expect(
      find.text('Tvoja zbierka. Tvoje ceny. Tvoje karty.'),
      findsOneWidget,
    );
    expect(find.text('Načítavam zbierku…'), findsOneWidget);
    // Glowing sparkles from the app icon sit on the R card.
    expect(find.byKey(const ValueKey('splash-star-gold')), findsOneWidget);
    expect(find.byKey(const ValueKey('splash-star-light')), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('Glass Aurora splash fits a small phone without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: GlassSplashScreen()),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Načítavam zbierku…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
