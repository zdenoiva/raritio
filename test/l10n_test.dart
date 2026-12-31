import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter/material.dart' as material;
import 'package:flutter_test/flutter_test.dart';

import 'package:raritio/l10n/app_language.dart';
import 'package:raritio/l10n/localized_material.dart' as l10n;

void main() {
  tearDown(() {
    appLanguage.value = 'sk';
    setTranslationCatalogsForTest(const {});
  });

  test('first launch follows the phone language and falls back to English', () {
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('sk')), 'sk');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('cs', 'CZ')), 'cs');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('de', 'AT')), 'de');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('en', 'US')), 'en');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('pl')), 'en');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('hu', 'HU')), 'en');
    expect(resolveInitialLanguage(null, deviceLocale: const material.Locale('fr')), 'en');
    // A saved choice always wins over the phone language.
    expect(resolveInitialLanguage('de', deviceLocale: const material.Locale('sk')), 'de');
    // Unknown saved values fall back to the phone language.
    expect(resolveInitialLanguage('xx', deviceLocale: const material.Locale('cs')), 'cs');
  });

  test('Catalan/Spanish etc. never leak through; only sk/en/de/cs are valid', () {
    expect(normalizeLanguageCode('sk-SK'), 'sk');
    expect(normalizeLanguageCode('de_DE'), 'de');
    expect(normalizeLanguageCode('cs-CZ'), 'cs');
    expect(normalizeLanguageCode('en-GB'), 'en');
    expect(normalizeLanguageCode('pl-PL'), isNull);
    expect(normalizeLanguageCode(''), isNull);
    expect(setAppLanguage('pl'), 'en');
    expect(appLanguage.value, 'en');
  });

  test('exact, pattern and plural translations', () {
    setTranslationCatalogsForTest({
      'en': {
        'Uložiť': 'Save',
        'Záloha uložená: {0}': 'Backup saved: {0}',
        '{0} kariet': {'one': '{0} card', 'other': '{0} cards'},
        'Zostal {0} — záloha „{1}“ sa neprevzala.': {
          'one': 'Kept {0} — backup {1} not adopted.',
          'other': 'Kept {0} — backup {1} not adopted.',
        },
      },
      'cs': {
        'Uložiť': 'Uložit',
        '{0} kariet': {'one': '{0} karta', 'few': '{0} karty', 'other': '{0} karet'},
      },
    });
    appLanguage.value = 'en';
    expect(tr('Uložiť'), 'Save');
    expect(
      tr('Záloha uložená: /Downloads/Raritio/a.raritio'),
      'Backup saved: /Downloads/Raritio/a.raritio',
    );
    expect(tr('1 kariet'), '1 card');
    expect(tr('12 kariet'), '12 cards');
    expect(tr('Neznámy text'), 'Neznámy text');
    expect(
      tr('Zostal „Gandalf“ — záloha „Hráč“ sa neprevzala.'),
      'Kept „Gandalf“ — backup Hráč not adopted.',
    );
    // Explicit arguments use the catalog template too.
    expect(tr('Záloha uložená: {0}', ['/x']), 'Backup saved: /x');

    appLanguage.value = 'cs';
    expect(tr('Uložiť'), 'Uložit');
    expect(tr('1 kariet'), '1 karta');
    expect(tr('3 kariet'), '3 karty');
    expect(tr('10 kariet'), '10 karet');

    appLanguage.value = 'sk';
    expect(tr('Uložiť'), 'Uložiť');
    expect(tr('{0} kariet', [5]), '5 kariet');
  });

  testWidgets('localized Text widget rebuilds with the selected language', (
    tester,
  ) async {
    setTranslationCatalogsForTest({
      'en': {'Uložiť': 'Save'},
      'de': {'Uložiť': 'Speichern'},
    });
    appLanguage.value = 'en';
    await tester.pumpWidget(
      material.ValueListenableBuilder<String>(
        valueListenable: appLanguage,
        builder: (context, language, _) =>
            material.MaterialApp(home: l10n.Text('Uložiť', key: ValueKey(language))),
      ),
    );
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Uložiť'), findsNothing);

    appLanguage.value = 'de';
    await tester.pumpAndSettle();
    expect(find.text('Speichern'), findsOneWidget);

    appLanguage.value = 'sk';
    await tester.pumpAndSettle();
    expect(find.text('Uložiť'), findsOneWidget);
  });

  test('shipped catalogs exist for en/de/cs, share keys and keep placeholders', () {
    Map<String, dynamic> load(String lang) {
      final file = File('assets/i18n/$lang.json');
      expect(file.existsSync(), isTrue, reason: 'assets/i18n/$lang.json missing');
      return Map<String, dynamic>.from(jsonDecode(file.readAsStringSync()) as Map);
    }

    final en = load('en');
    final de = load('de');
    final cs = load('cs');
    expect(en.length, greaterThan(900));
    expect(de.keys.toSet(), en.keys.toSet());
    expect(cs.keys.toSet(), en.keys.toSet());
    expect(en['Uložiť'], 'Save');
    expect(en['Nastavenia'], 'Settings');

    final placeholder = RegExp(r'\{(\d+)\}');
    final missing = <String>[];
    for (final key in en.keys) {
      final keyNumbers = placeholder.allMatches(key).map((m) => m.group(1)).toSet();
      for (final lang in ['en', 'de', 'cs']) {
        final catalog = lang == 'en' ? en : (lang == 'de' ? de : cs);
        final value = catalog[key];
        final templates = value is Map
            ? value.values.map((e) => e.toString())
            : <String>[value.toString()];
        for (final template in templates) {
          final numbers = placeholder.allMatches(template).map((m) => m.group(1)).toSet();
          if (numbers.length != keyNumbers.length || !numbers.containsAll(keyNumbers)) {
            missing.add('$lang: $key -> $template');
          }
        }
      }
    }
    expect(missing, isEmpty);
  });
}
