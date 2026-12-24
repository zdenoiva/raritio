import 'dart:io';

import 'package:raritio/services/card_text_parser.dart';
import 'package:raritio/services/ocr_service.dart';
import 'package:raritio/services/scan_image_service.dart';

class BridgeService {
  final OCRService _ocrService = OCRService();
  final ScanImageService _scanImageService = ScanImageService();
  final CardTextParser _parser = CardTextParser();

  /// Processes an image and returns `{text, language}` for the web UI, or
  /// `{error}` when OCR could not run at all.
  ///
  /// The collector number and the printed set code are read in a separate pass
  /// over the bottom strip of the card, where small print is hard to read on
  /// holo and reverse holo cards.
  Future<Map<String, dynamic>?> scanImagePath(
    String path, {
    bool cropToFrame = true,
    double widthFraction = 0.95,
    bool keepCrop = false,
  }) async {
    File? cropped;
    File? gray;
    File? strip;
    try {
      if (cropToFrame) {
        cropped = await _scanImageService.prepareForOcr(
          path,
          widthFraction: widthFraction,
        );
      }
      final source = cropped ?? File(path);
      OcrScanResult? result = await _ocrService.scanImage(source);
      var text = result?.text ?? '';

      // Glare or holo patterns can hide the name in the colour pass. One
      // grayscale pass recovers many of those cards.
      if (text.isEmpty && cropToFrame) {
        gray = await _scanImageService.prepareForOcr(
          path,
          widthFraction: widthFraction,
          grayscale: true,
        );
        if (gray != null) {
          final grayResult = await _ocrService.scanImage(gray);
          if (grayResult != null && grayResult.text.isNotEmpty) {
            result = grayResult;
            text = grayResult.text;
          }
        }
      }

      // Dedicated pass on the bottom strip: set code + collector number.
      var stripText = '';
      if (cropToFrame) {
        try {
          strip = await _scanImageService.prepareStrip(
            path,
            widthFraction: widthFraction,
          );
          if (strip != null) stripText = await _ocrService.scanText(strip);
        } catch (_) {
          // The strip pass is optional; the main OCR still works.
        }
      }

      final stripNumber = _parser.parseNumberFromText(stripText);
      final setCode = _parser.parseSetCodeFromText(stripText) ?? '';
      var number = stripNumber ?? _parser.parseNumberFromText(text) ?? '';
      if (stripNumber != null && stripNumber.isNotEmpty) {
        final mainNumber = _parser.parseNumberFromText(text);
        if (mainNumber == null) {
          text = text.isEmpty ? stripNumber : '$text $stripNumber';
        } else if (mainNumber != stripNumber) {
          text = text.replaceFirst(
            RegExp(
              r'([A-Z]{0,3}[0-9OoIl]{1,3}\s*[/|\\]\s*[A-Z0-9OoIl-]{1,8})',
              caseSensitive: false,
            ),
            stripNumber,
          );
        }
        number = stripNumber;
      }

      if (result == null && number.isEmpty && text.isEmpty) return null;
      return <String, dynamic>{
        'text': text,
        'rawText': result?.rawText ?? '',
        'language': result?.language ?? 'en',
        'stripText': stripText,
        'setCode': setCode,
        'number': number,
        if (keepCrop && cropped != null) 'cropPath': cropped.path,
      };
    } catch (e) {
      print("Error during OCR: $e");
      return <String, dynamic>{'error': e.toString()};
    } finally {
      for (final file in [gray, strip]) {
        if (file != null) {
          try {
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }
      }
      if (cropped != null && !keepCrop) {
        try {
          if (await cropped.exists()) await cropped.delete();
        } catch (_) {}
      }
    }
  }
}
