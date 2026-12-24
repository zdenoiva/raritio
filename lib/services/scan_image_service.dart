import 'dart:io';

import 'package:image/image.dart' as img;

/// Crops a camera photo to the area covered by the scan frame before OCR.
/// This removes most of the table/background and gives ML Kit a larger,
/// cleaner card view.
class ScanImageService {
  static const double _cardAspect = 2.5 / 3.5;

  /// Crops the central card area (aspect 2.5:3.5) from the photo. The default
  /// width fraction of 0.95 keeps the collector number at the bottom edge.
  Future<File?> prepareForOcr(
    String path, {
    double widthFraction = 0.95,
    bool grayscale = false,
  }) async {
    try {
      final oriented = await _decodeOriented(path);
      if (oriented == null) return null;
      final rect = _cardRect(oriented.width, oriented.height, widthFraction);
      var cropped = img.copyCrop(
        oriented,
        x: rect.x,
        y: rect.y,
        width: rect.width,
        height: rect.height,
      );
      if (cropped.width > 1600) {
        cropped = img.copyResize(
          cropped,
          width: 1600,
          interpolation: img.Interpolation.average,
        );
      }
      if (grayscale) {
        cropped = img.adjustColor(
          img.grayscale(cropped),
          contrast: 1.3,
          brightness: 1.05,
        );
      }
      final jpeg = img.encodeJpg(cropped, quality: 92);
      final file = File('$path.crop${grayscale ? '.gray' : ''}.jpg');
      await file.writeAsBytes(jpeg, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Crops the bottom strip of the card (set code + collector number) and
  /// upscales it, so small print becomes readable even on holo cards.
  Future<File?> prepareStrip(
    String path, {
    double widthFraction = 0.95,
    double bottomFraction = 0.16,
  }) async {
    try {
      final oriented = await _decodeOriented(path);
      if (oriented == null) return null;
      final rect = _cardRect(oriented.width, oriented.height, widthFraction);
      final fraction = bottomFraction.clamp(0.06, 0.4);
      final stripHeight = (rect.height * fraction).round().clamp(
        1,
        rect.height,
      );
      final stripY = rect.y + rect.height - stripHeight;
      var strip = img.copyCrop(
        oriented,
        x: rect.x,
        y: stripY,
        width: rect.width,
        height: stripHeight,
      );
      // Upscale small strips to 1600 px wide so ML Kit can read the digits.
      final targetWidth = strip.width < 1600 ? 1600 : strip.width;
      if (targetWidth != strip.width) {
        strip = img.copyResize(
          strip,
          width: targetWidth,
          interpolation: img.Interpolation.cubic,
        );
      }
      strip = img.adjustColor(
        img.grayscale(strip),
        contrast: 1.4,
        brightness: 1.05,
      );
      final jpeg = img.encodeJpg(strip, quality: 93);
      final file = File('$path.strip.jpg');
      await file.writeAsBytes(jpeg, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<img.Image?> _decodeOriented(String path) async {
    final bytes = await File(path).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    return img.bakeOrientation(decoded);
  }

  ({int x, int y, int width, int height}) _cardRect(
    int width,
    int height,
    double widthFraction,
  ) {
    var cropWidth = (width * widthFraction.clamp(0.35, 1.0)).round();
    var cropHeight = (cropWidth / _cardAspect).round();
    final maxHeight = (height * 0.99).round();
    if (cropHeight > maxHeight) {
      cropHeight = maxHeight;
      cropWidth = (cropHeight * _cardAspect).round();
    }
    cropWidth = cropWidth.clamp(1, width);
    cropHeight = cropHeight.clamp(1, height);
    final x = ((width - cropWidth) / 2).round();
    final y = ((height - cropHeight) / 2)
        .clamp(0, height - cropHeight)
        .toInt();
    return (x: x, y: y, width: cropWidth, height: cropHeight);
  }
}
