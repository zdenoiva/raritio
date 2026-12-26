import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'card_text_parser.dart';

/// Text plus the language whose OCR model produced it. The language is used
/// for the TCGdex search and for the flag shown on the card.
class OcrScanResult {
  final String text;
  final String rawText;
  final String language;

  const OcrScanResult({
    required this.text,
    required this.rawText,
    required this.language,
  });
}

class OcrNameResult {
  const OcrNameResult({
    required this.name,
    required this.language,
    required this.score,
  });

  final String name;
  final String language;
  final int score;
}

class _OcrCandidate {
  final String text;
  final String rawText;
  final String language;
  final int score;

  const _OcrCandidate(this.text, this.rawText, this.language, this.score);
}

/// True when parsed OCR text looks like a real card name written in Latin
/// script, not just a collector number, set code or a card furniture label.
bool isUsableLatinCardName(String parsed) {
  final text = parsed.trim();
  if (text.length < 3) return false;
  if (!RegExp(r'[A-Za-z]{2,}').hasMatch(text)) return false;
  if (RegExp(
    r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
  ).hasMatch(text)) {
    return false;
  }
  if (RegExp(
    r'^(?:HP|EX|GX|V|VMAX|VSTAR|BASIC|STAGE|TRAINER|ENERGY|ITEM|TOOL|SUPPORTER|STADIUM|POKEMON|POKÉMON|ANCIENT|FUTURE|PARADOX|RADIANT|TERA|RULE|BOX)$',
    caseSensitive: false,
  ).hasMatch(text)) {
    return false;
  }
  if (RegExp(
    r'^(?:CSV|CSM|CBB|CS|SV|SVE|SVEM|HOB)[A-Z0-9.\-]*$',
    caseSensitive: false,
  ).hasMatch(text)) {
    return false;
  }
  if (RegExp(
    r'^(?:HP|CP|LV\.?|NO\.?)\s*\d+$',
    caseSensitive: false,
  ).hasMatch(text)) {
    return false;
  }
  if (RegExp(r'\d').hasMatch(text) &&
      RegExp(r'^[A-Za-z]{0,4}\d').hasMatch(text)) {
    return false;
  }
  return true;
}

class OCRService {
  final CardTextParser _parser = CardTextParser();
  final Map<TextRecognitionScript, TextRecognizer> _recognizers = {};

  OCRService() {
    // Keep the Latin model warm for the common case. Japanese and Chinese
    // models are created lazily on the first scan that needs them.
    _recognizers[TextRecognitionScript.latin] = TextRecognizer(
      script: TextRecognitionScript.latin,
    );
  }

  TextRecognizer _recognizer(TextRecognitionScript script) {
    return _recognizers.putIfAbsent(
      script,
      () => TextRecognizer(script: script),
    );
  }

  /// A stalled ML Kit recognizer stays stuck forever. Drop and recreate it
  /// after a timeout so the next attempt / scan is fast again.
  void _resetRecognizer(TextRecognitionScript script) {
    final existing = _recognizers.remove(script);
    if (existing == null) return;
    try {
      existing.close();
    } catch (_) {}
  }

  Future<RecognizedText> _processWithRetry(
    File imageFile,
    TextRecognitionScript script, {
    required Duration timeout,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final inputImage = InputImage.fromFile(imageFile);
        return await _recognizer(
          script,
        ).processImage(inputImage).timeout(timeout);
      } on TimeoutException catch (e) {
        lastError = e;
        _resetRecognizer(script);
      } catch (e) {
        lastError = e;
        _resetRecognizer(script);
        if (attempt == 1) rethrow;
      }
    }
    throw lastError ?? TimeoutException('OCR timeout');
  }

  Future<OcrScanResult?> scanImage(File imageFile) async {
    final size = await _readImageSize(imageFile);

    // Most cards are Latin. Try that model first; only pay for the CJK models
    // when the Latin result is weak or empty.
    final latin = await _recognize(
      imageFile,
      TextRecognitionScript.latin,
      'en',
      size,
    );
    // Only trust the Latin model early when it actually produced a card-name
    // like Latin string. On Chinese/Japanese cards the Latin model often
    // reads just "HP 130" or the set/collector code with a high raw score;
    // previously that skipped the Chinese/Japanese OCR models completely.
    if (latin != null &&
        latin.score >= 8 &&
        isUsableLatinCardName(latin.text)) {
      return OcrScanResult(
        text: latin.text,
        rawText: latin.rawText,
        language: latin.language,
      );
    }

    final candidates = await Future.wait([
      _recognize(imageFile, TextRecognitionScript.japanese, 'ja', size),
      _recognize(imageFile, TextRecognitionScript.chinese, 'zh-cn', size),
      _recognize(imageFile, TextRecognitionScript.korean, 'ko', size),
    ]);

    final valid = <_OcrCandidate>[
      ?latin,
      ...candidates.whereType<_OcrCandidate>(),
    ];
    if (valid.isEmpty) return null;

    // If the Latin result was rejected as collector/furniture noise, prefer a
    // valid Chinese/Japanese candidate even if the Latin noise had a high raw
    // score. If Latin was a plausible name (just low score), compare all.
    final latinRejected = latin == null || !isUsableLatinCardName(latin.text);
    final cjkCandidates = valid
        .where((candidate) => candidate.language != 'en')
        .toList(growable: false);
    final pool = latinRejected && cjkCandidates.isNotEmpty
        ? cjkCandidates
        : valid;

    var best = pool.first;
    for (final candidate in pool.skip(1)) {
      if (candidate.score > best.score) best = candidate;
    }

    return OcrScanResult(
      text: best.text,
      rawText: best.rawText,
      language: best.language,
    );
  }

  /// Chinese-only OCR pass used as a rescue when the Latin model misread a
  /// Simplified Chinese card title as Latin noise and the normal flow fell
  /// back to an English/Japanese printing.
  Future<OcrScanResult?> scanImageChinese(File imageFile) async {
    final size = await _readImageSize(imageFile);
    final candidate = await _recognize(
      imageFile,
      TextRecognitionScript.chinese,
      'zh-cn',
      size,
    );
    if (candidate == null) return null;
    return OcrScanResult(
      text: candidate.text,
      rawText: candidate.rawText,
      language: 'zh-cn',
    );
  }

  /// Korean-only OCR pass used as a rescue when the Latin model misread a
  /// Hangul card title as Latin noise (or found no usable text) and the
  /// normal flow would otherwise fall back to an English printing.
  Future<OcrScanResult?> scanImageKorean(File imageFile) async {
    final size = await _readImageSize(imageFile);
    final candidate = await _recognize(
      imageFile,
      TextRecognitionScript.korean,
      'ko',
      size,
    );
    if (candidate == null) return null;
    return OcrScanResult(
      text: candidate.text,
      rawText: candidate.rawText,
      language: 'ko',
    );
  }

  /// Raw OCR text of a small image (used for the bottom strip with the
  /// collector number and set code). No card parsing is applied here.
  Future<String> scanText(File imageFile) async {
    try {
      final recognized = await _processWithRetry(
        imageFile,
        TextRecognitionScript.latin,
        timeout: const Duration(seconds: 5),
      );
      return recognized.text;
    } catch (e) {
      print('OCR text error: $e');
      return '';
    }
  }

  /// Reads the card name from a tightly cropped band around the title.
  /// Latin is tried first; Japanese/Chinese models run only when Latin finds
  /// nothing usable, so live scanning stays fast for English cards.
  Future<OcrNameResult?> scanName(
    File imageFile, {
    double imageWidth = 0,
    double imageHeight = 0,
  }) async {
    final latin = await _recognizeName(
      imageFile,
      TextRecognitionScript.latin,
      'en',
      imageWidth,
      imageHeight,
    );
    if (latin != null && isUsableLatinCardName(latin.name)) {
      return latin;
    }

    final candidates = await Future.wait([
      _recognizeName(
        imageFile,
        TextRecognitionScript.japanese,
        'ja',
        imageWidth,
        imageHeight,
      ),
      _recognizeName(
        imageFile,
        TextRecognitionScript.chinese,
        'zh-cn',
        imageWidth,
        imageHeight,
      ),
      _recognizeName(
        imageFile,
        TextRecognitionScript.korean,
        'ko',
        imageWidth,
        imageHeight,
      ),
    ]);
    OcrNameResult? best;
    for (final candidate in candidates) {
      if (candidate == null) continue;
      if (best == null || candidate.score > best.score) best = candidate;
    }
    if (best != null) return best;
    return latin != null && isUsableLatinCardName(latin.name) ? latin : null;
  }

  Future<OcrNameResult?> _recognizeName(
    File imageFile,
    TextRecognitionScript script,
    String language,
    double imageWidth,
    double imageHeight,
  ) async {
    try {
      final recognized = await _processWithRetry(
        imageFile,
        script,
        timeout: const Duration(seconds: 5),
      );
      if (recognized.text.trim().isEmpty) return null;
      final parsed = _parse(recognized, (width: imageWidth, height: imageHeight));
      if (parsed == null || parsed.trim().isEmpty) return null;
      final name = parsed
          .replaceAll(RegExp(r'\s*#?\d{1,4}\s*/\s*[A-Za-z0-9-]{1,5}\s*$'), '')
          .trim();
      if (name.isEmpty) return null;
      return OcrNameResult(
        name: name,
        language: language,
        score: _score(parsed, language, recognized.text),
      );
    } catch (_) {
      return null;
    }
  }

  Future<_OcrCandidate?> _recognize(
    File imageFile,
    TextRecognitionScript script,
    String language,
    ({double width, double height}) size,
  ) async {
    try {
      final recognizedText = await _processWithRetry(
        imageFile,
        script,
        timeout: const Duration(seconds: 6),
      );

      if (recognizedText.text.trim().isEmpty) return null;

      final parsed = _parse(recognizedText, size);
      if (parsed == null || parsed.trim().isEmpty) return null;

      return _OcrCandidate(
        parsed,
        recognizedText.text,
        language,
        _score(parsed, language, recognizedText.text),
      );
    } catch (e) {
      print('OCR $script error: $e');
      return null;
    }
  }

  String? _parse(
    RecognizedText recognizedText,
    ({double width, double height}) size,
  ) {
    final lines = <TextLine>[];
    for (final block in recognizedText.blocks) {
      lines.addAll(block.lines);
    }

    final parsed = _parser.parseLines(
      lines,
      imageWidth: size.width,
      imageHeight: size.height,
    );
    if (parsed != null && parsed.trim().isNotEmpty) return parsed;

    return _parser.parsePlainText(recognizedText.text);
  }

  /// Scores a parsed query for the script that produced it. A Latin name on
  /// an English card should beat the Japanese model's Latin noise, while a
  /// kana name on a Japanese card should beat the Latin model's HP/number.
  int _score(String parsed, String language, String fullText) {
    final text = parsed.trim();
    if (text.isEmpty) return -100;

    final hasLatin = RegExp(r'[A-Za-z]').hasMatch(text);
    final hasKana = RegExp(r'[\u3040-\u30ff]').hasMatch(text);
    final hasHan = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]')
        .hasMatch(text);
    final hasHangul = RegExp(
      r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]',
    ).hasMatch(text);
    final hasDigit = RegExp(r'\d').hasMatch(text);
    final hasSlash = RegExp(r'[/|\\]').hasMatch(text);
    final numberOnly = RegExp(
      r'^[A-Za-z]{0,4}\d{1,4}(?:\s*[/|\\]\s*[A-Z0-9-]{1,8})?$',
    ).hasMatch(text);

    var score = 0;
    if (text.length >= 3) score += 1;
    if (hasDigit) score += 2;
    if (hasSlash) score += 1;
    // A bare collector number is a weak result; a card name is far more useful
    // for the search, even when the model that found it is not the "right" one.
    if (numberOnly) score -= 6;

    switch (language) {
      case 'ja':
        if (hasKana) score += 6;
        if (hasHan) score += 2;
        if (hasLatin) score += 1;
        if (!hasKana && !hasHan) score -= 4;
        break;
      case 'zh-cn':
        if (hasHan) score += 6;
        if (hasKana) score -= 5;
        if (hasLatin) score += 1;
        if (!hasHan) score -= 4;
        break;
      case 'ko':
        if (hasHangul) score += 6;
        if (hasKana || hasHan) score -= 3;
        if (hasLatin) score += 1;
        if (!hasHangul) score -= 4;
        break;
      default:
        if (hasLatin) score += 6;
        if (hasKana || hasHan) score -= 5;
        break;
    }

    // Prefer a parsed name over a bare collector number.
    if (RegExp(r'[A-Za-z\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]')
        .hasMatch(text)) {
      score += 1;
    }

    // The full OCR text can reveal the script even when the parser picked a
    // short line. This helps a Japanese card whose name was split in two.
    if (language == 'ja' && RegExp(r'[\u3040-\u30ff]').hasMatch(fullText)) {
      score += 1;
    }
    if (language == 'zh-cn' &&
        RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff]').hasMatch(fullText) &&
        !RegExp(r'[\u3040-\u30ff]').hasMatch(fullText)) {
      score += 1;
    }
    if (language == 'ko' &&
        RegExp(r'[\uac00-\ud7a3]').hasMatch(fullText)) {
      score += 1;
    }

    return score;
  }

  Future<({double width, double height})> _readImageSize(File imageFile) async {
    try {
      final bytes = await imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width.toDouble();
      final height = frame.image.height.toDouble();
      frame.image.dispose();
      codec.dispose();
      return (width: width, height: height);
    } catch (_) {
      // If decoding fails, the parser falls back to text bounds.
      return (width: 0.0, height: 0.0);
    }
  }

  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.close();
    }
    _recognizers.clear();
  }
}
