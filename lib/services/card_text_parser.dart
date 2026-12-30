import 'dart:math' as math;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class _LineCandidate {
  final String text;
  final double height;
  final double top;

  _LineCandidate(this.text, this.height, this.top);
}

/// Extracts a usable search query (card name + collector number) from the
/// noisy text ML Kit returns for a photo of a trading card.
class CardTextParser {
  /// Unicode ranges for Japanese kana, CJK ideographs and Hangul. Keeping
  /// these characters lets Japanese, Chinese and Korean card names reach the
  /// search API.
  static const String _cjkRange =
      r'\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff'
      r'\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f';

  static final RegExp _leadingJunk = RegExp(
    r'^[^A-Za-zÀ-ž' + _cjkRange + r']+',
  );
  static final RegExp _trailingJunk = RegExp(
    r"[^A-Za-zÀ-ž0-9\.\-\'\s" + _cjkRange + r']+$',
  );
  static final RegExp _hasCjk = RegExp('[$_cjkRange]');
  static final RegExp _cjkLabel = RegExp(
    r'^(たねポケモン|1進化ポケモン|2進化ポケモン|グッズ|サポート|スタジアム|エネルギー|ポケモン|'
    r'基础|基礎|1阶进化|1階進化|2阶进化|2階進化|物品|支援者|竞技场|競技場|能量|宝可梦|寶可夢|'
    r'기본|1진화|2진화|고대|미래|테라|패러독스|아이템|포켓몬의 도구|서포트|스타디움|에너지|기본 에너지|특수 에너지|트레이너스|포켓몬|'
    r'古代|未来|未來|テラ|パラドックス)$',
  );

  /// Artwork badges / card furniture that OCR sometimes reads as a line in
  /// the title band. Checked after stripping punctuation so "Ancient™" or
  /// "Ancient." is rejected too.
  static const Set<String> _badgeWords = {
    'ANCIENT',
    'ANCIENTTRAIT',
    'FUTURE',
    'PARADOX',
    'SINGLESTRIKE',
    'RAPIDSTRIKE',
    'FUSIONSTRIKE',
    'TEAMFLARE',
    'RADIANT',
    'VUNION',
    'VSTAR',
    'VMAX',
    'RULEBOX',
    'BASIC',
    'STAGE',
    'STAGE1',
    'STAGE2',
    'TERA',
    'TRAINER',
    'SUPPORTER',
    'ITEM',
    'STADIUM',
    'TOOL',
    'ENERGY',
    'POKEMON',
  };

  /// Collector number as printed: "049/182", "TG01/TG30", "GG01/GG70", "S-P".
  /// Digit positions also accept the letters OCR confuses with digits; they
  /// are repaired in [_normalizeNumberToken].
  static final RegExp _numberPattern = RegExp(
    r'([A-Z]{0,3}[0-9OoIl]{1,3})\s*[/|\\]\s*([A-Z0-9OoIl-]{1,8})',
    caseSensitive: false,
  );

  /// Language marks printed next to the set code ("PRE EN 030/131").
  static const Set<String> _languageMarks = {
    'EN',
    'DE',
    'FR',
    'IT',
    'ES',
    'PT',
    'JA',
    'KO',
    'ZH',
    'RU',
    'PL',
    'NL',
  };

  /// Set code right before the language mark / collector number on modern
  /// cards, e.g. "PRE" in "PRE EN 030/131".
  static final RegExp _setCodePattern = RegExp(
    r'\b([A-Z]{2,5}[0-9]?(?:\.[0-9]{1,2})?[A-Z]?)\s+(?:[A-Z]{2,3}\s+)?(?=[A-Z]{0,3}\d{1,3}\s*[/|\\])',
  );

  String _formatNumberMatch(RegExpMatch match) {
    var left = _normalizeNumberToken(match.group(1)!);
    var right = _normalizeNumberToken(match.group(2)!);
    // The tiny rarity symbol right after the total is sometimes read as a
    // trailing zero ("63/122●" -> "63/1220"). Real sets never have a 4-digit
    // total, so drop that trailing zero when the remaining total is a normal
    // 3-digit set size.
    if (RegExp(r'^\d{4}0?$').hasMatch(right) &&
        right.length == 4 &&
        right.endsWith('0')) {
      right = right.substring(0, 3);
    }
    // Regulation mark / set-code letters occasionally get glued to the
    // numerator ("D085/202", "HSSP013/191"). Real letter-prefixed collector
    // numbers have matching letters in the denominator (TG01/TG30), so a
    // purely numeric total means the glued prefix is OCR noise.
    if (RegExp(r'^\d{1,4}$').hasMatch(right)) {
      final prefixed = RegExp(r'^[A-Za-z]+(\d{1,4})$').firstMatch(left);
      if (prefixed != null) left = prefixed.group(1)!;
    }
    return '$left/$right';
  }

  /// Repairs classic OCR digit confusions inside a collector number
  /// ("O30/131" -> "030/131", "030/13l" -> "030/131").
  static String _normalizeNumberToken(String raw) {
    var text = raw.trim().replaceAll(RegExp(r'\s+'), '');
    text = text.replaceAllMapped(RegExp(r'^[Oo](?=\d)'), (_) => '0');
    text = text.replaceAllMapped(RegExp(r'(?<=\d)[Oo]$'), (_) => '0');
    text = text.replaceAllMapped(RegExp(r'(?<=\d)[Oo](?=\d)'), (_) => '0');
    text = text.replaceAllMapped(RegExp(r'^[Il|](?=\d)'), (_) => '1');
    text = text.replaceAllMapped(RegExp(r'(?<=\d)[Il|](?=\d|$)'), (_) => '1');
    return text;
  }

  static bool _isAsciiAlnum(int code) {
    return (code >= 48 && code <= 57) ||
        (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122);
  }

  /// Rejects slash-like matches inside words or copyright lines such as
  /// "Nintendo/Creatures", which otherwise looked like "endo/Creature" and
  /// hid the real standalone collector number on basic energies.
  static bool _isPlausibleSlashMatch(RegExpMatch match, String source) {
    if (match.start > 0 && _isAsciiAlnum(source.codeUnitAt(match.start - 1))) {
      return false;
    }
    if (match.end < source.length &&
        _isAsciiAlnum(source.codeUnitAt(match.end))) {
      return false;
    }
    final left = _normalizeNumberToken(match.group(1)!);
    final right = _normalizeNumberToken(match.group(2)!);
    if (left.length > 6 || right.length > 6) return false;
    if (!RegExp(r'\d').hasMatch(left)) return false;
    if (!RegExp(r'\d').hasMatch(right) &&
        !RegExp(r'^[A-Z]{1,3}(?:-[A-Z]{1,3})?$').hasMatch(right)) {
      return false;
    }
    return true;
  }

  /// Collector number from raw OCR text of the bottom strip. The strip only
  /// holds the number line, so the last match is the printed number.
  String? parseNumberFromText(String text) {
    final matches = _numberPattern
        .allMatches(text)
        .where((match) => _isPlausibleSlashMatch(match, text))
        .toList();
    if (matches.isNotEmpty) return _formatNumberMatch(matches.last);
    // OCR often glues the tiny set code straight to the collector number
    // ("SV6a003/064C", "5y6a003/064c"), which the word-boundary pattern above
    // rejects because the number is preceded by a letter.
    final glued = _gluedNumber(text);
    if (glued != null) return glued;
    // A thin "/" between the collector number and the total is frequently
    // read as "1" ("077/203★" -> "0771203★", "63/122" -> "631122"). Recover
    // those splits from the bare digit run in the bottom strip.
    final recovered = _recoverSlashlessNumbers(text);
    return recovered.isEmpty ? null : recovered.first;
  }

  /// All plausible collector-number readings from raw OCR text (best first).
  /// Includes repaired slash-less runs such as "0771203★" -> "077/203".
  List<String> parseNumberCandidatesFromText(String text) {
    final result = <String>[];
    void add(String? value) {
      if (value != null && value.isNotEmpty && !result.contains(value)) {
        result.add(value);
      }
    }

    final matches = _numberPattern
        .allMatches(text)
        .where((match) => _isPlausibleSlashMatch(match, text))
        .toList();
    if (matches.isNotEmpty) add(_formatNumberMatch(matches.last));
    add(_gluedNumber(text));
    for (final value in _recoverSlashlessNumbers(text)) {
      add(value);
    }
    return result;
  }

  /// Repairs a collector number whose slash was OCR'ed as "1"/"l"/"I".
  ///
  /// A 5-7 digit run can be split around an interior slash-like digit into
  /// "left/total". Only plausible splits are returned (left <= right, both
  /// within normal set sizes), and a trailing rarity zero ("6311220") is
  /// trimmed before splitting so "63/122" is still recovered.
  List<String> _recoverSlashlessNumbers(String text) {
    final candidates = <({String value, int score})>[];
    for (final match in RegExp(
      // Allow a short glued prefix (regulation mark D/E/F… or set letters)
      // before the slash-less run, e.g. OCR "D0851202★" for 085/202.
      r'(?<![A-Za-z0-9])[A-Za-z]{0,3}([0-9OoIl|]{5,8})(?:(?![A-Za-z0-9])|(?:[A-Za-z](?![A-Za-z0-9])))',
    ).allMatches(text)) {
      final digits = _normalizeNumberToken(match.group(1)!);
      if (!RegExp(r'^\d{5,8}$').hasMatch(digits)) continue;
      for (var i = 1; i < digits.length - 1; i++) {
        if (digits[i] != '1') continue;
        final left = digits.substring(0, i);
        final fullRight = digits.substring(i + 1);
        if (left.isEmpty || left.length > 4) continue;
        if (fullRight.isEmpty || fullRight.length > 4) continue;
        final leftValue = int.tryParse(left);
        if (leftValue == null || leftValue <= 0 || leftValue > 500) continue;
        final rights = <String>[fullRight];
        if (fullRight.length == 4 && fullRight.endsWith('0')) {
          rights.add(fullRight.substring(0, 3));
        }
        for (final right in rights) {
          if (right.isEmpty ||
              right.length > 3 && right.length != fullRight.length) {
            continue;
          }
          final rightValue = int.tryParse(right);
          if (rightValue == null || rightValue < 10 || rightValue > 500) {
            continue;
          }
          if (leftValue > rightValue) continue;
          var score = 0;
          if (right.length == 3) score += 2;
          if (left.length == 3 && left.startsWith('0')) score += 1;
          if (rightValue >= 30) score += 1;
          candidates.add((value: '$left/$right', score: score));
        }
      }
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final result = <String>[];
    for (final candidate in candidates) {
      if (!result.contains(candidate.value)) result.add(candidate.value);
    }
    return result;
  }

  /// Repairs a collector number glued to the set code, e.g.
  /// `5y6a003/064c` -> `003/064`.
  String? _gluedNumber(String text) {
    String? result;
    for (final match in RegExp(
      r'([0-9OoIl]{1,4})\s*[/|\\]\s*([0-9OoIl]{1,4})[A-Za-z]?',
    ).allMatches(text)) {
      final left = _normalizeNumberToken(match.group(1)!);
      final right = _normalizeNumberToken(match.group(2)!);
      if (!RegExp(r'^\d{1,4}$').hasMatch(left) ||
          !RegExp(r'^\d{1,4}$').hasMatch(right)) {
        continue;
      }
      final leftValue = int.tryParse(left);
      final rightValue = int.tryParse(right);
      if (leftValue == null ||
          leftValue <= 0 ||
          rightValue == null ||
          rightValue <= 0) {
        continue;
      }
      result = '$left/$right';
    }
    return result;
  }

  /// Printed set code from the bottom strip, e.g. "PRE" from "PRE EN 030/131"
  /// or "MEE" from "MEE EN 014".
  String? parseSetCodeFromText(String text) {
    final match = _setCodePattern.firstMatch(text.toUpperCase());
    if (match != null) {
      final code = match.group(1)!;
      if (!_languageMarks.contains(code)) return code;
    }
    return parseSetAndStandaloneNumber(text)?.setCode;
  }

  /// Words that appear on the bottom of cards and must never be taken for a
  /// printed set code when looking for a standalone collector number.
  static const Set<String> _setCodeStopWords = {
    'HP',
    'NO',
    'TM',
    'CP',
    'EX',
    'GX',
    'V',
    'VMAX',
    'VSTAR',
    'POKEMON',
    'POKÉMON',
    'TRAINER',
    'ENERGY',
    'BASIC',
    'STAGE',
    'ITEM',
    'TOOL',
    'SUPPORTER',
    'STADIUM',
    'SPECIAL',
    'THE',
    'AND',
    'ILLUS',
    'CARD',
    'TOTAL',
    'LBS',
    'HT',
    'WT',
    'PKM',
    'PKMN',
    'PRIZE',
    'RULE',
    'BOX',
    'ENGLISH',
  };

  static String _normalizeCodeText(String text) {
    return text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9.]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _validSetCode(String code) {
    if (code.length < 2 || code.length > 8) return false;
    if (!RegExp(r'^[A-Z0-9][A-Z0-9.]*$').hasMatch(code)) return false;
    if (!RegExp(r'[A-Z]').hasMatch(code)) return false;
    if (_languageMarks.contains(code)) return false;
    if (_setCodeStopWords.contains(code)) return false;
    return true;
  }

  /// OCR often glues the language mark to the set code ("SVEEN 014" instead
  /// of "SVE EN 014"). Split a known language suffix when the prefix is a
  /// valid set code.
  static String? _stripLanguageSuffix(String code) {
    if (code.length >= 4) {
      // EM / EW / EH / FN are common OCR misreads of the EN language mark.
      for (final mark in <String>{..._languageMarks, 'EM', 'EW', 'EH', 'FN'}) {
        if (code.length > mark.length + 1 && code.endsWith(mark)) {
          final prefix = code.substring(0, code.length - mark.length);
          if (_validSetCode(prefix)) return prefix;
        }
      }
    }
    return _validSetCode(code) ? code : null;
  }

  /// Repairs a set code split by OCR into single letters ("SV E EN 010" ->
  /// "SVE EN 010"). A one-letter token is attached to the previous all-letter
  /// token, which is how the tiny SVE / PRE logo gets misread.
  static String _joinSplitCodeTokens(String normalized) {
    final tokens = normalized.split(' ');
    final out = <String>[];
    for (final token in tokens) {
      if (token.length == 1 &&
          RegExp(r'^[A-Z]$').hasMatch(token) &&
          out.isNotEmpty &&
          RegExp(r'^[A-Z]{1,4}$').hasMatch(out.last)) {
        out[out.length - 1] = '${out.last}$token';
      } else {
        out.add(token);
      }
    }
    return out.join(' ');
  }

  /// Set code + standalone collector number without a "/total" part.
  ///
  /// Modern special sets and basic energies print e.g. "MEE EN 014",
  /// "SVE 014", "SV7a 014" or "CSV5C 052" — the number has no slash, so the
  /// slash pattern above never sees it. Missing that number makes cards whose
  /// printed title differs from the catalogue name (e.g. "Basic Energy" vs
  /// "Basic Fighting Energy") unfindable.
  ({String? setCode, String? number})? parseSetAndStandaloneNumber(
    String text,
  ) {
    final normalized = _normalizeCodeText(text);
    if (normalized.isEmpty) return null;
    ({String? setCode, String? number})? fallback;
    ({String? setCode, String? number})? result;

    void consider(String rawCode, String rawNumber) {
      final code = _stripLanguageSuffix(rawCode);
      if (code == null) return;
      final numberText = _normalizeNumberToken(rawNumber);
      if (!RegExp(r'^\d{1,4}$').hasMatch(numberText)) return;
      final value = int.tryParse(numberText);
      if (value == null || value <= 0 || value > 999) return;
      final pair = (setCode: code, number: numberText);
      if (numberText.length >= 2 && numberText.startsWith('0')) {
        result ??= pair;
      } else {
        fallback ??= pair;
      }
    }

    void scan(String source) {
      // "SVE EN 014", "MEE 014", "SV7a 014", "SVEEN O10" and OCR'ed
      // "SVEEN J014". A stray one-letter prefix before the number is ignored.
      final separated = RegExp(
        r'(?:^|\s)([A-Z]{2,5}[0-9]?(?:\.[0-9]{1,2})?[A-Z]?)\s+'
        r'(?:(?:[A-Z]{2,3})\s+)?'
        r'(?:[A-HJ-NP-Z](?=[0-9OoIl|]{2,4}(?=\s|$)))?'
        r'([0-9OoIl|]{1,4})(?=\s|$)',
      );
      for (final match in separated.allMatches(source)) {
        consider(match.group(1)!, match.group(2)!);
      }

      // "SVE014" or "SVE O10" (set code and number glued by OCR).
      final glued = RegExp(r'(?:^|\s)([A-Z]{2,5})([0-9OoIl|]{1,4})(?=\s|$)');
      for (final match in glued.allMatches(source)) {
        consider(match.group(1)!, match.group(2)!);
      }
    }

    scan(normalized);
    final joined = _joinSplitCodeTokens(normalized);
    if (joined != normalized) scan(joined);
    return result ?? fallback;
  }

  /// A standalone bottom-line number when the set code could not be read.
  /// Copyright years (1999-2099) are ignored, and OCR-confused tokens such
  /// as "O10", "01O" or a noisy prefix "J014" are repaired.
  String? parseStandaloneNumber(String text) {
    final normalized = _normalizeCodeText(text);
    if (normalized.isEmpty) return null;
    String? fallback;
    for (final match in RegExp(
      r'(?:^|\s)([A-Za-z]{0,2}[0-9OoIl|]{2,4})(?=\s|$)',
    ).allMatches(normalized)) {
      final token = match.group(1)!;
      final digits = _normalizeNumberToken(
        RegExp(r'^[OoIl|]+[0-9OoIl|]+$').hasMatch(token)
            ? token
            : token.replaceFirst(RegExp(r'^[A-Za-z]+'), ''),
      );
      if (!RegExp(r'^\d{2,4}$').hasMatch(digits)) continue;
      final value = int.tryParse(digits);
      if (value == null || value <= 0 || value > 999) continue;
      if (value >= 1990 && value <= 2099) continue;
      if (digits.length >= 2 && digits.startsWith('0')) return digits;
      fallback ??= digits;
    }
    return fallback;
  }

  /// MTG bottom line: rarity letter + collector number + set code + language,
  /// e.g. "C 0109  HOB • EN" or "H 0014  HOB • EN".
  ({String? setCode, String? number})? parseMtgCollectorInfo(String text) {
    final normalized = _normalizeCodeText(text);
    if (normalized.isEmpty) return null;
    String? setCode;
    final setMatch = RegExp(
      r'(?:^|\s)([A-Z]{2,4}[0-9]?)\s+(?:[A-Z]{1,3}\s+)?EN(?=\s|$)',
    ).firstMatch(normalized);
    if (setMatch != null && _validSetCode(setMatch.group(1)!)) {
      setCode = setMatch.group(1);
    }
    if (setCode == null) {
      // OCR may glue the language mark to the set code ("HOBEN").
      for (final token in normalized.split(' ')) {
        final code = _stripLanguageSuffix(token);
        if (code != null && code != token) {
          setCode = code;
          break;
        }
      }
    }
    String? number;
    final prefixed = RegExp(r'(?:^|\s)([CLURMPHS1])\s*(\d{2,4})(?=\s|$)')
        .allMatches(normalized);
    for (final match in prefixed) {
      final digits = match.group(2)!;
      final value = int.tryParse(digits);
      if (value == null || value <= 0 || value > 999) continue;
      number = digits.padLeft(3, '0');
      break;
    }
    if (number == null) {
      final padded = RegExp(r'(?:^|\s)(0\d{2,3})(?=\s|$)')
          .firstMatch(normalized);
      if (padded != null) {
        final value = int.tryParse(padded.group(1)!);
        if (value != null && value > 0 && value <= 999) {
          number = padded.group(1);
        }
      }
    }
    if (setCode == null && number == null) return null;
    return (setCode: setCode, number: number);
  }

  /// Returns e.g. "Misty's Gyarados 049/182", "Gyarados", or "049/182".
  ///
  /// [imageWidth] and [imageHeight] are the real photo dimensions. They are
  /// used to locate the top/bottom of the card; if they are not available the
  /// largest text bounds are used as a fallback.
  String? parseLines(
    List<TextLine> lines, {
    double imageWidth = 0,
    double imageHeight = 0,
  }) {
    if (lines.isEmpty) return null;

    double maxX = 0;
    double maxY = 0;
    for (final line in lines) {
      final box = line.boundingBox;
      maxX = math.max(maxX, box.right);
      maxY = math.max(maxY, box.bottom);
    }

    final width = imageWidth > 0 ? imageWidth : maxX;
    final height = imageHeight > 0 ? imageHeight : maxY;
    if (width <= 0 || height <= 0) return null;

    final number = _findCardNumber(lines, height);
    final name = _findCardName(lines, width, height);

    if (name != null && number != null) return '$name $number';
    if (name != null) return name;
    if (number != null) return number;
    return null;
  }

  /// Fallback for when no lines are available: first line that does not look
  /// like card furniture (HP, stage label, copyright...).
  String? parsePlainText(String text) {
    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty);

    for (final line in lines) {
      if (_isJunk(line)) continue;
      final cleaned = _cleanName(line);
      if (cleaned.isEmpty) continue;
      if (_looksLikeRulesText(cleaned)) continue;
      return cleaned;
    }
    // If every line is card furniture (for example only the "Ancient" /
    // "Future" badge in the artwork), there is no usable name. Returning the
    // raw text here made the live scanner search for "Ancient".
    return null;
  }

  /// Card number is printed at the bottom, e.g. "049/182" or "TG01/TG30".
  String? _findCardNumber(List<TextLine> lines, double maxY) {
    // ML Kit sometimes reads the slash as a vertical bar. The part after the
    // slash may be a total ("182") or a promo suffix ("S-P", "SV-P").
    String? best;
    double bestScore = -1;
    for (final line in lines) {
      // Collector numbers live in the bottom band. Rules text can contain
      // fractions such as "a 6/6 red Dragon token" in the middle of the card;
      // those must never be mistaken for a collector number.
      if (line.boundingBox.top / maxY < 0.68) continue;
      String? matchText;
      for (final candidate in _numberPattern.allMatches(line.text)) {
        if (_isPlausibleSlashMatch(candidate, line.text)) {
          matchText = _formatNumberMatch(candidate);
          break;
        }
      }
      matchText ??= _gluedNumber(line.text);
      matchText ??= _recoverSlashlessNumbers(line.text).firstOrNull;
      if (matchText == null) continue;
      // Prefer the match closest to the bottom of the image.
      final score = line.boundingBox.top / maxY;
      if (score > bestScore) {
        bestScore = score;
        best = matchText;
      }
    }
    if (best != null) return best;

    // Promo cards often print only "SWSH001" or "SM01", without a total.
    final promoRegex = RegExp(r'\b([A-Z]{2,4}\d{2,4})\b', caseSensitive: false);
    for (final line in lines) {
      if (line.boundingBox.top / maxY < 0.75) continue;
      final match = promoRegex.firstMatch(line.text);
      if (match != null) return match.group(1);
    }

    return null;
  }

  /// Card name is the largest text in the upper part of the card.
  ///
  /// Scoring by letter count used to pick rules text printed right below the
  /// name (the Tera rule on modern ex cards, for example). The name is the
  /// tallest line in the title band, so height decides and sentence-like
  /// lines are discarded first.
  String? _findCardName(List<TextLine> lines, double maxX, double maxY) {
    final candidates = <_LineCandidate>[];

    for (final line in lines) {
      final text = line.text.trim();
      if (text.isEmpty) continue;

      final box = line.boundingBox;

      // Name lives in the top part of the card.
      if (box.top > maxY * 0.40) continue;

      // Ignore text at the very edges (background/table).
      final centerX = box.center.dx;
      if (centerX < maxX * 0.10 || centerX > maxX * 0.90) continue;

      if (_isJunk(text)) continue;
      if (_looksLikeRulesText(text)) continue;

      final cleaned = _cleanName(text);
      if (cleaned.isEmpty) continue;
      if (_looksLikeRulesText(cleaned)) continue;

      candidates.add(_LineCandidate(cleaned, box.height, box.top));
    }

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      // The name is printed in the largest type of the top band.
      if ((a.height - b.height).abs() > 0.5) {
        return b.height.compareTo(a.height);
      }
      // Same size: the name sits higher than attack names.
      final byTop = a.top.compareTo(b.top);
      if (byTop != 0) return byTop;
      return b.text.length.compareTo(a.text.length);
    });

    return candidates.first.text;
  }

  /// Rules, ability and flavour sentences printed in the top part of modern
  /// cards (e.g. the Tera rule) must never be taken for the card name.
  bool _looksLikeRulesText(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return true;
    final words = text
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .length;
    if (text.length > 42) return true;
    // Card names may have five or more words ("Burn, Burn, Tree and Fern",
    // "The Eagles Are Coming!"), so word count alone is not a rule-text
    // signal. Sentence punctuation and rules-like markers are.
    if (RegExp(r'[,;:]$').hasMatch(text)) return true;
    if (words >= 3 && RegExp(r'\.$').hasMatch(text)) return true;
    if (words >= 3) {
      final lower = ' ${text.toLowerCase()} ';
      const markers = [
        ' your ',
        ' you ',
        ' this ',
        ' during ',
        ' damage ',
        ' attacks ',
        ' attack ',
        ' prevent ',
        ' bench',
        ' turn ',
        ' opponent',
        ' as long ',
      ];
      for (final marker in markers) {
        if (lower.contains(marker)) return true;
      }
    }
    return false;
  }

  bool _isJunk(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return true;
    final upper = text.toUpperCase();
    final lettersOnly = upper.replaceAll(RegExp(r'[^A-Z]'), '');
    if (lettersOnly.isNotEmpty &&
        lettersOnly.length <= 16 &&
        text.length <= 24 &&
        _badgeWords.contains(lettersOnly)) {
      return true;
    }

    // Card type / stage labels.
    if (RegExp(
      r'^(BASIC|STAGE\s*\d|STAGEI|STAGEII|STAGE|EVOLUTION|EVOLVES\s+FROM|TERA|TRAINER|SUPPORTER|ITEM|STADIUM|TOOL|ENERGY|POKÉMON|POKEMON|ANCIENT|FUTURE|PARADOX|SINGLE\s+STRIKE|RAPID\s+STRIKE|FUSION\s+STRIKE|TEAM\s+FLARE|RADIANT|V-UNION|VSTAR|VMAX|RULE\s+BOX)$',
    ).hasMatch(upper)) {
      return true;
    }
    if (RegExp(r'^[A-Za-z]\s*\d+$').hasMatch(text)) return true;
    if (RegExp(r'^EVOLVES\s+FROM\b', caseSensitive: false).hasMatch(text)) {
      return true;
    }
    if (_looksLikeFurnitureLabel(text)) return true;

    // Japanese and Chinese card type / stage labels.
    if (_cjkLabel.hasMatch(text)) return true;

    // HP values: "HP 120", "120 HP", "120".
    if (RegExp(r'^(HP\s*)?\d{1,3}(\s*HP)?$').hasMatch(upper)) return true;
    if (RegExp(r'^\s*HP\s*\d+', caseSensitive: false).hasMatch(text)) {
      return true;
    }

    // Very short tokens / symbols. Two-character CJK names (e.g. 超夢) are
    // valid card names, so only reject them when they are a single character.
    final hasCjk = _hasCjk.hasMatch(text);
    if (text.length <= 2 && !hasCjk) return true;
    if (text.length <= 1 && hasCjk) return true;

    // Card species line: "NO. 0219 Lava Pokémon HT. 2'7\" WT. 121.3 lbs."
    if (RegExp(
      r'^(NO\.?|HT\.?|WT\.?)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return true;
    }
    if (upper.contains(' HT.') ||
        upper.contains(' WT') ||
        upper.contains('LBS.')) {
      return true;
    }

    // Copyright / artist lines.
    if (upper.contains('ILLUS') ||
        upper.contains('NINTENDO') ||
        upper.contains('CREATURES') ||
        upper.contains('GAME FREAK') ||
        upper.contains('©')) {
      return true;
    }

    // Attack / stat labels.
    if (upper.contains('WEAKNESS') ||
        upper.contains('RESISTANCE') ||
        upper.contains('RETREAT')) {
      return true;
    }

    // Numbers only.
    if (RegExp(r'^[\d\s/]+$').hasMatch(text)) return true;

    // Lines that are mostly digits (damage counters, HP, etc.).
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digits > text.length * 0.35) return true;

    return false;
  }

  static const Set<String> _furnitureLabels = {
    'TRAINER',
    'BASIC',
    'STAGE',
    'POKEMON',
    'SUPPORTER',
    'ITEM',
    'STADIUM',
    'TOOL',
    'ENERGY',
    'ANCIENT',
    'FUTURE',
    'RADIANT',
    'PARADOX',
  };

  /// OCR often reads the large decorative TRAINER header as "TRANER",
  /// "TRAINFR", etc. Treat one-edit variants of known card furniture labels
  /// as junk too, so the real card name below it is selected.
  bool _looksLikeFurnitureLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    if (!RegExp(r'^[A-Za-z ]+$').hasMatch(trimmed)) return false;
    final letters = trimmed.toUpperCase().replaceAll(' ', '');
    if (letters.length < 4 || letters.length > 10) return false;
    for (final label in _furnitureLabels) {
      if (letters == label) return true;
      if ((letters.length - label.length).abs() <= 1 &&
          _labelDistance(letters, label) <= 1) {
        return true;
      }
    }
    return false;
  }

  int _labelDistance(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0);
      current[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var best = previous[j] + 1;
        final ins = current[j - 1] + 1;
        final sub = previous[j - 1] + cost;
        if (ins < best) best = ins;
        if (sub < best) best = sub;
        current[j] = best;
      }
      previous = current;
    }
    return previous[b.length];
  }

  /// Stage / type / artwork badges that OCR can glue to the card title in
  /// Korean, Japanese and Chinese (e.g. "기본 땅을기는날개", "고대").
  static const List<String> _cjkNameLabels = [
    '1進化ポケモン',
    '2進化ポケモン',
    'たねポケモン',
    '1階進化',
    '2階進化',
    '1阶进化',
    '2阶进化',
    '기본 에너지',
    '특수 에너지',
    '포켓몬의 도구',
    '기본',
    '1진화',
    '2진화',
    '고대',
    '미래',
    '테라',
    'パラドックス',
    '基礎',
    '基础',
    '古代',
    '未来',
    '未來',
    'テラ',
  ];

  String _stripCjkNameLabels(String raw) {
    var name = raw.trim();
    if (name.isEmpty) return name;
    for (final label in _cjkNameLabels) {
      if (!name.startsWith(label) || name.length <= label.length) continue;
      final rest = name.substring(label.length);
      if (rest.startsWith(' ') ||
          RegExp(r'^[\uac00-\ud7a3\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]')
              .hasMatch(rest)) {
        final candidate = rest.trim();
        if (candidate.isNotEmpty) {
          name = candidate;
          break;
        }
      }
    }
    for (final label in _cjkNameLabels) {
      final suffix = ' $label';
      if (name.endsWith(suffix) && name.length > suffix.length) {
        name = name.substring(0, name.length - suffix.length).trim();
        break;
      }
    }
    return name;
  }

  String _cleanName(String raw) {
    var name = raw;

    // Normalize typographic quotes that OCR often produces.
    name = name
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('`', "'")
        .replaceAll('´', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"');

    // Remove trailing HP / damage numbers.
    name = name.replaceAll(
      RegExp(r'\s*(HP\s*\d+|\d+\s*HP)\s*$', caseSensitive: false),
      '',
    );
    // A bare 2-3 digit number after the name is an HP value that OCR glued
    // to the name ("Jolteon ex 260").
    name = name.replaceAll(RegExp(r'\s+\d{2,3}\s*$'), '');
    // Old cards print the level right next to the name ("Nidorino LV.25
    // 90 HP"); OCR sometimes reads LV as "1v" or "lv".
    name = name.replaceAll(
      RegExp(r'\s+(?:LV|1V|IV)\.?\s*\d{1,2}\s*$', caseSensitive: false),
      '',
    );

    // Remove trailing artwork badge words glued to the title by OCR
    // ("Scream Tail Ancient" -> "Scream Tail").
    name = name.replaceAll(
      RegExp(
        r'\s+(?:Ancient|Future|Paradox|Radiant|VSTAR|VMAX|Rule\s*Box)\s*$',
        caseSensitive: false,
      ),
      '',
    );

    // Remove leading stage labels, even when OCR glues them to the name
    // ("STAGE1Gourgeist", "BASICSkrelp").
    name = name.replaceAll(
      RegExp(r'^\s*(?:BASIC|STAGE\s*\d|STAGE)\s*', caseSensitive: false),
      '',
    );
    // OCR can glue the big TRAINER header to the card name on one line.
    final leadingFurniture = RegExp(r'^([A-Za-z]{4,10})\s+(.+)$')
        .firstMatch(name);
    if (leadingFurniture != null &&
        _looksLikeFurnitureLabel(leadingFurniture.group(1)!)) {
      name = leadingFurniture.group(2)!;
    } else {
      // OCR can also glue the furniture label without a space
      // ("BASICRellor", "BASICKoraidon").
      final gluedFurniture = RegExp(r'^([A-Za-z]{4,10})(?=[A-Z][a-z])')
          .firstMatch(name);
      if (gluedFurniture != null &&
          _looksLikeFurnitureLabel(gluedFurniture.group(1)!)) {
        name = name.substring(gluedFurniture.group(1)!.length);
      }
    }

    // Remove leading/trailing CJK stage/badge labels glued to the title.
    name = _stripCjkNameLabels(name);

    // Remove leading/trailing symbols, keep letters, digits, apostrophes, dots,
    // dashes and CJK characters.
    name = name.replaceAll(_leadingJunk, '');
    name = name.replaceAll(_trailingJunk, '');

    // Collapse whitespace.
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();

    return name;
  }
}
