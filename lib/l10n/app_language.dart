import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Languages the app can display. Slovak is the source language, so it needs
/// no catalog; the other three are loaded from assets/i18n/<code>.json.
const List<String> supportedLanguages = <String>['sk', 'en', 'de', 'cs'];

/// Language used when the phone's language is not supported.
const String fallbackLanguage = 'en';

/// Current UI language. Widgets listen to it (or simply call [tr] in build).
final ValueNotifier<String> appLanguage = ValueNotifier<String>('sk');

String? normalizeLanguageCode(String? code) {
  final value = (code ?? '').trim().toLowerCase().replaceAll('_', '-');
  if (value.isEmpty) return null;
  final primary = value.split('-').first;
  return supportedLanguages.contains(primary) ? primary : null;
}

/// First launch picks the phone's language; unsupported ones fall back to
/// English. A saved choice always wins.
String resolveInitialLanguage(String? savedCode, {Locale? deviceLocale}) {
  final saved = normalizeLanguageCode(savedCode);
  if (saved != null) return saved;
  final locale = deviceLocale ?? PlatformDispatcher.instance.locale;
  return normalizeLanguageCode(locale.languageCode) ?? fallbackLanguage;
}

/// Translates [source] (Slovak) into the current [appLanguage].
///
/// When [args] are given, the catalog entry is used as a template where {0},
/// {1}… are replaced by the arguments (or by the source itself in Slovak).
String tr(String source, [List<Object?> args = const <Object?>[]]) {
  final lang = appLanguage.value;
  if (args.isNotEmpty) {
    final entry = _catalogFor(lang).exact[source] ?? _catalogFor(lang).values[source];
    if (entry == null) return _format(source, args.map((e) => '$e').toList());
    return _render(lang, entry, args.map((e) => '$e').toList());
  }
  if (lang == 'sk') return source;
  final cacheKey = '$lang\u0000$source';
  final cached = _translationCache[cacheKey];
  if (cached != null) return cached;

  // Keep surrounding whitespace (some labels are built as ' text ') but look
  // up and match the trimmed core.
  final trimmed = source.trim();
  final lead = source.substring(0, source.length - source.trimLeft().length);
  final trail = source.substring(source.trimRight().length);
  final core = trimmed.isEmpty ? source : trimmed;

  var translated = core;
  final catalog = _catalogFor(lang);
  final exact = catalog.exact[core];
  if (exact != null) {
    translated = exact is String ? exact : (exact as Map)['other']?.toString() ?? core;
  } else {
    var matched = false;
    for (final rule in catalog.patterns) {
      final match = rule.regex.firstMatch(core);
      if (match == null) continue;
      final maxSlot = rule.nums.isEmpty ? match.groupCount : rule.nums.reduce((a, b) => a > b ? a : b);
      final captures = List<String>.filled(maxSlot + 1, '');
      for (var i = 1; i <= match.groupCount; i++) {
        final slot = i - 1 < rule.nums.length ? rule.nums[i - 1] : i - 1;
        captures[slot] = match.group(i) ?? '';
      }
      translated = _render(lang, rule.value, captures);
      matched = true;
      break;
    }
    if (!matched) translated = core;
  }
  final result = identical(core, source) || core == source
      ? translated
      : '$lead$translated$trail';
  if (_translationCache.length > 6000) _translationCache.clear();
  _translationCache[cacheKey] = result;
  return result;
}

String _format(String template, List<String> args) {
  var out = template;
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', args[i]);
  }
  return out;
}

String _render(String lang, Object value, List<String> args) {
  if (value is Map) {
    var firstArg = '';
    for (final arg in args) {
      if (arg.isNotEmpty) {
        firstArg = arg;
        break;
      }
    }
    final numberText = firstArg.trim().replaceAll(' ', '').replaceAll('\u00a0', '').replaceAll(',', '.');
    final number = num.tryParse(numberText);
    final category = _pluralCategory(lang, number);
    final template =
        (value[category] ?? value['other'] ?? value.values.first).toString();
    return _format(template, args);
  }
  return _format(value.toString(), args);
}

String _pluralCategory(String lang, num? n) {
  if (n == null) return 'other';
  final isInteger = n == n.roundToDouble();
  if (lang == 'cs' || lang == 'sk') {
    if (isInteger && n == 1) return 'one';
    if (isInteger && n >= 2 && n <= 4) return 'few';
    return 'other';
  }
  if (n == 1) return 'one';
  return 'other';
}

final Map<String, String> _translationCache = <String, String>{};
final Map<String, _LanguageCatalog> _catalogs = <String, _LanguageCatalog>{};
Future<void>? _loadFuture;

_LanguageCatalog _catalogFor(String lang) {
  if (lang == 'sk') return _emptyCatalog;
  return _catalogs[lang] ?? _emptyCatalog;
}

final _LanguageCatalog _emptyCatalog = _LanguageCatalog.empty();

class _PatternRule {
  const _PatternRule(this.regex, this.value, this.nums);
  final RegExp regex;
  final Object value;
  final List<int> nums;
}

class _LanguageCatalog {
  _LanguageCatalog.empty();

  _LanguageCatalog(Map<String, dynamic> raw) {
    final exactMap = <String, Object>{};
    final valueMap = <String, Object>{};
    final rules = <_PatternRule>[];
    for (final entry in raw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (value is String) {
        valueMap[key] = value;
        if (_placeholderPattern.hasMatch(key)) {
          rules.add(_buildRule(key, value));
        } else {
          exactMap[key] = value;
        }
      } else if (value is Map) {
        final plural = <String, String>{
          for (final e in value.entries) e.key.toString(): e.value.toString(),
        };
        valueMap[key] = plural;
        if (_placeholderPattern.hasMatch(key)) {
          rules.add(_buildRule(key, plural));
        } else {
          exactMap[key] = plural['other'] ?? plural.values.first;
        }
      }
    }
    rules.sort((a, b) => b.regex.pattern.length.compareTo(a.regex.pattern.length));
    exact = exactMap;
    values = valueMap;
    patterns = rules;
  }

  Map<String, Object> exact = const <String, Object>{};
  Map<String, Object> values = const <String, Object>{};
  List<_PatternRule> patterns = const <_PatternRule>[];

  static final RegExp _placeholderPattern = RegExp(r'\{\d+\}');

  static _PatternRule _buildRule(String key, Object value) {
    final parts = <String>[];
    final nums = <int>[];
    var last = 0;
    for (final match in _placeholderPattern.allMatches(key)) {
      parts.add(RegExp.escape(key.substring(last, match.start)));
      parts.add('(.+?)');
      nums.add(int.parse(match.group(0)!.replaceAll('{', '').replaceAll('}', '')));
      last = match.end;
    }
    parts.add(RegExp.escape(key.substring(last)));
    return _PatternRule(RegExp('^${parts.join()}\$', dotAll: true), value, nums);
  }

}

/// Loads the translation catalogs from assets/i18n. Missing catalogs simply
/// leave the Slovak source text in place.
Future<void> loadTranslations() {
  return _loadFuture ??= _loadTranslations();
}

Future<void> _loadTranslations() async {
  for (final lang in supportedLanguages) {
    if (lang == 'sk') continue;
    try {
      final text = await rootBundle.loadString('assets/i18n/$lang.json');
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        final raw = <String, dynamic>{
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        };
        _catalogs[lang] = _LanguageCatalog(raw);
      }
    } catch (_) {
      // A missing or broken catalog keeps the Slovak defaults.
    }
  }
  _translationCache.clear();
}

/// Replaces the loaded catalogs (used by tests).
@visibleForTesting
void setTranslationCatalogsForTest(Map<String, Map<String, dynamic>> catalogs) {
  _catalogs.clear();
  _translationCache.clear();
  for (final entry in catalogs.entries) {
    _catalogs[entry.key] = _LanguageCatalog(entry.value);
  }
}

/// Sets the active language to a supported code and returns the normalized one.
String setAppLanguage(String? code) {
  final next = normalizeLanguageCode(code) ?? fallbackLanguage;
  appLanguage.value = next;
  return next;
}

/// Makes sure the web state's language matches the native one on first launch.
@visibleForTesting
void resetTranslationsForTest() {
  _catalogs.clear();
  _translationCache.clear();
  _loadFuture = null;
  appLanguage.value = 'sk';
}
