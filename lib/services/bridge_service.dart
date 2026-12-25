import 'dart:io';
import 'dart:typed_data';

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
  /// The photo is decoded once in a background isolate. The collector number
  /// and the printed set code are read in a separate pass over the bottom
  /// strip of the card, where small print is hard to read on holo and reverse
  /// holo cards.
  Future<Map<String, dynamic>?> scanImagePath(
    String path, {
    bool cropToFrame = true,
    double widthFraction = 0.95,
    bool keepCrop = false,
    bool tightCard = false,
  }) async {
    File? cropFile;
    File? grayFile;
    File? stripFile;
    try {
      Uint8List? cropJpeg;
      var cropTight = false;
      if (cropToFrame) {
        final prepared = await _scanImageService.prepareImages(
          path,
          widthFraction: widthFraction,
          tightCard: tightCard,
        );
        if (prepared != null) {
          cropJpeg = prepared.cropJpeg;
          cropTight = prepared.tight;
          cropFile = File('$path.crop.jpg');
          await cropFile.writeAsBytes(prepared.cropJpeg, flush: true);
          stripFile = File('$path.strip.jpg');
          await stripFile.writeAsBytes(prepared.stripJpeg, flush: true);
        }
      }
      final source = cropFile ?? File(path);
      final sourcePath = source.path;

      OcrScanResult? result;
      try {
        result = await _ocrService.scanImage(File(sourcePath));
      } catch (e) {
        print('OCR main pass failed: $e');
      }
      var text = result?.text ?? '';

      // Glare or holo patterns can hide the name in the colour pass. One
      // grayscale pass over the already cropped card recovers many of those.
      if (text.isEmpty && cropToFrame && cropJpeg != null) {
        final grayBytes = await _scanImageService.grayscaleJpeg(cropJpeg);
        if (grayBytes != null) {
          grayFile = File('$path.gray.jpg');
          await grayFile.writeAsBytes(grayBytes, flush: true);
          try {
            final grayResult = await _ocrService.scanImage(grayFile);
            if (grayResult != null && grayResult.text.isNotEmpty) {
              result = grayResult;
              text = grayResult.text;
            }
          } catch (_) {}
        }
      }

      // Dedicated pass on the bottom strip: set code + collector number.
      var stripText = '';
      if (stripFile != null) {
        try {
          stripText = await _ocrService.scanText(stripFile);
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
        'cropTight': cropTight,
        if (keepCrop && cropFile != null) 'cropPath': cropFile.path,
      };
    } catch (e) {
      print("Error during OCR: $e");
      return <String, dynamic>{'error': e.toString()};
    } finally {
      for (final file in [grayFile, stripFile]) {
        if (file != null) {
          try {
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }
      }
      if (cropFile != null && !keepCrop) {
        try {
          if (await cropFile.exists()) await cropFile.delete();
        } catch (_) {}
      }
    }
  }
}
