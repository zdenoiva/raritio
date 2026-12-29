import 'dart:io';
import 'dart:typed_data';

import 'package:raritio/services/card_text_parser.dart';
import 'package:raritio/services/ocr_service.dart';
import 'package:raritio/services/scan_image_service.dart';

class _ScanOutcome {
  const _ScanOutcome({
    required this.result,
    required this.text,
    required this.stripText,
    required this.setCode,
    required this.number,
    required this.cropBytes,
  });

  final OcrScanResult? result;
  final String text;
  final String stripText;
  final String setCode;
  final String number;
  final Uint8List? cropBytes;
}

class BridgeService {
  final OCRService _ocrService = OCRService();
  // Separate Latin recognizer for the collector strip so the title and strip
  // OCR can run in parallel without sharing one ML Kit recognizer instance.
  final OCRService _stripOcrService = OCRService();
  final ScanImageService _scanImageService = ScanImageService();
  final CardTextParser _parser = CardTextParser();

  /// Processes an image and returns `{text, language}` for the web UI, or
  /// `{error}` when OCR could not run at all.
  ///
  /// The photo is decoded once in a background isolate. The collector number
  /// and the printed set code are read in a separate pass over the bottom
  /// strip of the card, where small print is hard to read on holo and reverse
  /// holo cards. If the first pass sees a sideways/upside-down card, rotated
  /// variants of the same crop are retried before giving up.
  Future<Map<String, dynamic>?> scanImagePath(
    String path, {
    bool cropToFrame = true,
    double widthFraction = 0.95,
    bool keepCrop = false,
    bool tightCard = false,
    bool chineseOnly = false,
    bool koreanOnly = false,
  }) async {
    File? cropFile;
    File? stripFile;
    try {
      ScanPreparation? prepared;
      var cropTight = false;
      if (cropToFrame) {
        prepared = await _scanImageService.prepareImages(
          path,
          widthFraction: widthFraction,
          tightCard: tightCard,
        );
        if (prepared != null) {
          cropTight = prepared.tight;
          cropFile = File('$path.crop.jpg');
          stripFile = File('$path.strip.jpg');
        }
      }

      late _ScanOutcome best;
      if (prepared != null) {
        best = await _runPreparedPass(
          prepared.cropJpeg,
          prepared.stripJpeg,
          cropFile!.path,
          stripFile!.path,
          '${path}.gray.jpg',
          chineseOnly: chineseOnly,
          koreanOnly: koreanOnly,
        );
        if (_needsRotationRetry(best)) {
          // A sideways or upside-down card produces little or no usable text
          // in the first pass. Retry the already-cropped card rotated; the
          // first good orientation wins. If the title was read and only the
          // tiny bottom number was missed, rotating cannot help and would
          // waste several OCR passes.
          for (final degrees in const [180, 90, 270]) {
            final rotated = await _scanImageService.rotateImages(
              prepared.cropJpeg,
              degrees,
            );
            if (rotated == null) continue;
            final outcome = await _runPreparedPass(
              rotated.cropJpeg,
              rotated.stripJpeg,
              cropFile.path,
              stripFile.path,
              '${path}.gray.jpg',
              chineseOnly: chineseOnly,
              koreanOnly: koreanOnly,
            );
            if (_qualityOf(outcome) > _qualityOf(best)) {
              best = outcome;
            }
            if (!_needsRotationRetry(best)) break;
          }
          // Restore the chosen crop for visual matching (the last retry may
          // have overwritten cropFile with a rejected orientation).
          if (best.cropBytes != null) {
            await cropFile.writeAsBytes(best.cropBytes!, flush: true);
          }
        }
      } else {
        // No crop available (frame crop disabled or decode failed): OCR the
        // original image directly.
        OcrScanResult? result;
        try {
          result = koreanOnly
              ? await _ocrService.scanImageKorean(File(path))
              : chineseOnly
              ? await _ocrService.scanImageChinese(File(path))
              : await _ocrService.scanImage(File(path));
        } catch (e) {
          print('OCR main pass failed: $e');
        }
        best = _buildOutcome(result, result?.text ?? '', '');
      }

      if (best.result == null && best.number.isEmpty && best.text.isEmpty) {
        return null;
      }
      return <String, dynamic>{
        'text': best.text,
        'rawText': best.result?.rawText ?? '',
        'language': best.result?.language ?? 'en',
        'stripText': best.stripText,
        'setCode': best.setCode,
        'number': best.number,
        'cropTight': cropTight,
        if (keepCrop && cropFile != null && await cropFile.exists())
          'cropPath': cropFile.path,
      };
    } catch (e) {
      print("Error during OCR: $e");
      return <String, dynamic>{'error': e.toString()};
    } finally {
      if (stripFile != null) {
        try {
          if (await stripFile.exists()) await stripFile.delete();
        } catch (_) {}
      }
      if (cropFile != null && !keepCrop) {
        try {
          if (await cropFile.exists()) await cropFile.delete();
        } catch (_) {}
      }
    }
  }

  Future<_ScanOutcome> _runPreparedPass(
    Uint8List cropBytes,
    Uint8List stripBytes,
    String cropPath,
    String stripPath,
    String grayPath, {
    bool chineseOnly = false,
    bool koreanOnly = false,
  }) async {
    await Future.wait([
      File(cropPath).writeAsBytes(cropBytes),
      File(stripPath).writeAsBytes(stripBytes),
    ]);

    Future<OcrScanResult?> recognize(File file) => koreanOnly
        ? _ocrService.scanImageKorean(file)
        : chineseOnly
        ? _ocrService.scanImageChinese(file)
        : _ocrService.scanImage(file);

    // Run the title OCR and the collector strip OCR concurrently instead of
    // waiting for the title pass to finish first.
    final mainFuture = recognize(File(cropPath));
    final stripFuture = _stripOcrService.scanText(File(stripPath));
    OcrScanResult? result;
    try {
      result = await mainFuture;
    } catch (e) {
      print('OCR main pass failed: $e');
    }
    var text = result?.text ?? '';

    // Glare or holo patterns can hide the name in the colour pass. One
    // grayscale pass over the already cropped card recovers many of those.
    if (text.isEmpty) {
      final grayBytes = await _scanImageService.grayscaleJpeg(cropBytes);
      if (grayBytes != null) {
        final grayFile = File(grayPath);
        try {
          await grayFile.writeAsBytes(grayBytes);
          final grayResult = await recognize(grayFile);
          if (grayResult != null && grayResult.text.isNotEmpty) {
            result = grayResult;
            text = grayResult.text;
          }
        } catch (_) {
        } finally {
          try {
            if (await grayFile.exists()) await grayFile.delete();
          } catch (_) {}
        }
      }
    }

    // Dedicated pass on the bottom strip: set code + collector number.
    var stripText = '';
    try {
      stripText = await stripFuture;
    } catch (_) {
      // The strip pass is optional; the main OCR still works.
    }
    var outcome = _buildOutcome(result, text, stripText);
    if (outcome.number.isEmpty) {
      // Tiny collector lines on basic energies / foils are sometimes missed
      // by the normal strip pass. Try a larger, tighter bottom-line crop once
      // before giving up on the number.
      final bottomBytes = await _scanImageService.bottomLineJpeg(cropBytes);
      if (bottomBytes != null) {
        final bottomFile = File('$cropPath.bottom.jpg');
        try {
          await bottomFile.writeAsBytes(bottomBytes);
          final bottomText = await _stripOcrService.scanText(bottomFile);
          if (bottomText.trim().isNotEmpty) {
            final merged = _buildOutcome(
              result,
              text,
              '$stripText\n$bottomText',
            );
            if (merged.number.isNotEmpty || merged.setCode.isNotEmpty) {
              outcome = merged;
            }
          }
        } catch (_) {
        } finally {
          try {
            if (await bottomFile.exists()) await bottomFile.delete();
          } catch (_) {}
        }
      }
    }
    // Title-band fallback only when the main pass found a number but no
    // usable card name (glare, washed-out title, silver border on a light
    // table). Normal scans never pay for this extra OCR pass.
    if (_nameFromText(outcome.text) == null &&
        (outcome.result?.language ?? 'en') == 'en') {
      final titleBytes = await _scanImageService.titleBandJpeg(cropBytes);
      if (titleBytes != null) {
        final titleFile = File('$cropPath.title.jpg');
        try {
          await titleFile.writeAsBytes(titleBytes, flush: true);
          final titleText = await _stripOcrService.scanText(titleFile);
          final titleName = _parser.parsePlainText(titleText)?.trim() ?? '';
          if (titleName.isNotEmpty) {
            final number = outcome.number.trim();
            outcome = _ScanOutcome(
              result: outcome.result,
              text: number.isEmpty ? titleName : '$titleName $number',
              stripText: outcome.stripText,
              setCode: outcome.setCode,
              number: outcome.number,
              cropBytes: outcome.cropBytes,
            );
          }
        } catch (_) {
        } finally {
          try {
            if (await titleFile.exists()) await titleFile.delete();
          } catch (_) {}
        }
      }
    }
    return _ScanOutcome(
      result: outcome.result,
      text: outcome.text,
      stripText: outcome.stripText,
      setCode: outcome.setCode,
      number: outcome.number,
      cropBytes: cropBytes,
    );
  }

  String? _nameFromText(String text) {
    var value = text.trim();
    if (value.isEmpty) return null;
    value = value
        .replaceAll(
          RegExp(r'\s*#?[A-Za-z]{0,4}\d{1,4}(?:\s*/\s*[A-Za-z0-9-]+)?\s*$'),
          '',
        )
        .trim();
    if (value.isEmpty) return null;
    final name = _parser.parsePlainText(value)?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  _ScanOutcome _buildOutcome(
    OcrScanResult? result,
    String mainText,
    String stripText,
  ) {
    final rawMain = mainText.trim();
    final rawOcr = result?.rawText ?? '';
    final slashNumber =
        _parser.parseNumberFromText(stripText) ??
        _parser.parseNumberFromText(rawMain);
    // Cards without a "/total" number (basic energies, special sets and
    // most MTG cards) print a standalone collector number on the bottom
    // line. Read it together with the set code so the exact printing can be
    // looked up even when the printed title differs from the catalogue name.
    // If the dedicated strip pass missed it, try the full crop OCR text too.
    final standalone = slashNumber == null
        ? _parser.parseSetAndStandaloneNumber(stripText) ??
              _parser.parseSetAndStandaloneNumber(rawOcr)
        : null;
    final mtgInfo = slashNumber == null && standalone == null
        ? _parser.parseMtgCollectorInfo(stripText) ??
              _parser.parseMtgCollectorInfo(rawOcr)
        : null;
    var number =
        slashNumber ??
        standalone?.number ??
        mtgInfo?.number ??
        _parser.parseSetAndStandaloneNumber(rawMain)?.number ??
        '';
    if (number.isEmpty) {
      number =
          _parser.parseStandaloneNumber(stripText) ??
          _parser.parseStandaloneNumber(rawOcr) ??
          '';
    }
    final setCode =
        _parser.parseSetCodeFromText(stripText) ??
        standalone?.setCode ??
        mtgInfo?.setCode ??
        _parser.parseSetCodeFromText(rawMain) ??
        _parser.parseSetAndStandaloneNumber(rawMain)?.setCode ??
        '';

    var text = rawMain;
    if (number.isNotEmpty) {
      final mainNumber = _parser.parseNumberFromText(rawMain);
      if (mainNumber == null) {
        final alreadyHasNumber = RegExp(
          '(?:^|\\s)${RegExp.escape(number)}(?:\\s|\$)',
        ).hasMatch(text);
        if (!alreadyHasNumber) {
          text = text.isEmpty ? number : '$text $number';
        }
      } else if (mainNumber != number) {
        text = text.replaceFirst(
          RegExp(
            r'([A-Z]{0,3}[0-9OoIl]{1,3}\s*[/|\\]\s*[A-Z0-9OoIl-]{1,8})',
            caseSensitive: false,
          ),
          number,
        );
      }
    }

    return _ScanOutcome(
      result: result,
      text: text,
      stripText: stripText,
      setCode: setCode,
      number: number,
      cropBytes: null,
    );
  }

  static final RegExp _letters = RegExp(
    r'[A-Za-z\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]',
  );
  static final RegExp _boilerplate = RegExp(
    r'\b(?:pokemon|pokémon|nintendo|creatures|game\s*freak|wizards|coast|copyright|illust(?:rator)?)\b',
    caseSensitive: false,
  );

  static int _meaningfulLetters(String text) {
    final cleaned = text
        .replaceAll(_boilerplate, ' ')
        .replaceAll(RegExp(r'\d{4}'), ' ');
    return _letters.allMatches(cleaned).length;
  }

  static bool _needsRotationRetry(_ScanOutcome outcome) {
    return _meaningfulLetters(outcome.text) < 3;
  }

  static int _qualityOf(_ScanOutcome outcome) {
    var score = 0;
    if (outcome.number.isNotEmpty) score += 100;
    if (outcome.setCode.isNotEmpty) score += 20;
    final letters = _letters.allMatches(outcome.text).length;
    if (letters >= 3) score += 40;
    score += letters.clamp(0, 40);
    return score;
  }
}
