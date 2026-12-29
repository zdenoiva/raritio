import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'card_detection_service.dart';

/// Result of one decode of a card photo: the card crop (for OCR + visual
/// matching) and an upscaled grayscale strip of the bottom edge (collector
/// number + set code).
class ScanPreparation {
  const ScanPreparation({
    required this.cropJpeg,
    required this.stripJpeg,
    required this.cropWidth,
    required this.cropHeight,
    required this.tight,
  });

  final Uint8List cropJpeg;
  final Uint8List stripJpeg;
  final int cropWidth;
  final int cropHeight;

  /// True when the crop is a canonical tight card (warped to 2.5 : 3.5 or
  /// already cropped by the live scanner), so the visual matcher can feed it
  /// to DINOv2 as-is.
  final bool tight;

  factory ScanPreparation.fromMap(Map<String, dynamic> map) {
    return ScanPreparation(
      cropJpeg: map['crop'] as Uint8List,
      stripJpeg: map['strip'] as Uint8List,
      cropWidth: map['width'] as int,
      cropHeight: map['height'] as int,
      tight: map['tight'] == true,
    );
  }
}

/// Crops a camera photo to the area covered by the scan frame and prepares
/// the OCR inputs.
///
/// Everything CPU-heavy runs in a background isolate, and the photo is decoded
/// exactly once per scan. The card crop is reused for the bottom strip and as
/// the visual-matching input.
class ScanImageService {
  Future<ScanPreparation?> prepareImages(
    String path, {
    double widthFraction = 0.95,
    bool tightCard = false,
  }) async {
    try {
      final map = await Isolate.run(
        () => _prepareImagesTask(<String, dynamic>{
          'path': path,
          'widthFraction': widthFraction,
          'tightCard': tightCard,
        }),
      );
      if (map == null) return null;
      return ScanPreparation.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  /// Grayscale + contrast pass over an already cropped JPEG (glare fallback).
  Future<Uint8List?> grayscaleJpeg(Uint8List cropJpeg) async {
    try {
      return await Isolate.run(() => _grayscaleTask(cropJpeg));
    } catch (_) {
      return null;
    }
  }

  /// Rotates an already cropped card JPEG clockwise by [degrees] and rebuilds
  /// its bottom strip. Used when the first OCR pass sees a sideways or
  /// upside-down card (manual gallery photos).
  Future<ScanPreparation?> rotateImages(Uint8List cropJpeg, int degrees) async {
    try {
      final map = await Isolate.run(
        () => _rotateImagesTask(<String, dynamic>{
          'crop': cropJpeg,
          'degrees': degrees,
        }),
      );
      if (map == null) return null;
      return ScanPreparation.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  /// Enlarged, contrast-boosted crop of the card's title band. Used only as
  /// a fallback when the full-card OCR pass found the collector number but
  /// missed the title (glare, washed-out white/silver borders, low contrast).
  Future<Uint8List?> titleBandJpeg(Uint8List cropJpeg) async {
    try {
      return await Isolate.run(() => _titleBandTask(cropJpeg));
    } catch (_) {
      return null;
    }
  }

  /// High-resolution crop of just the bottom collector line. Used as an OCR
  /// fallback when the normal strip pass did not find the set code/number
  /// (tiny print on basic energies and foils).
  Future<Uint8List?> bottomLineJpeg(Uint8List cropJpeg) async {
    try {
      return await Isolate.run(() => _bottomLineTask(cropJpeg));
    } catch (_) {
      return null;
    }
  }
}

Uint8List? _titleBandTask(Uint8List cropJpeg) {
  try {
    final decoded = img.decodeImage(cropJpeg);
    if (decoded == null) return null;
    final top = (decoded.height * 0.02).round().clamp(0, decoded.height - 1);
    final bottom = (decoded.height * 0.32).round().clamp(
      top + 1,
      decoded.height,
    );
    var band = img.copyCrop(
      decoded,
      x: 0,
      y: top,
      width: decoded.width,
      height: bottom - top,
    );
    const target = 1800;
    if (band.width < target) {
      band = img.copyResize(
        band,
        width: target,
        interpolation: img.Interpolation.cubic,
      );
    }
    band = img.adjustColor(
      img.grayscale(band),
      contrast: 1.55,
      brightness: 1.06,
    );
    return img.encodeJpg(band, quality: 95);
  } catch (_) {
    return null;
  }
}

Uint8List? _bottomLineTask(Uint8List cropJpeg) {
  try {
    final decoded = img.decodeImage(cropJpeg);
    if (decoded == null) return null;
    final top = (decoded.height * 0.86).round().clamp(0, decoded.height - 1);
    var strip = img.copyCrop(
      decoded,
      x: 0,
      y: top,
      width: decoded.width,
      height: decoded.height - top,
    );
    const target = 2200;
    if (strip.width < target) {
      strip = img.copyResize(
        strip,
        width: target,
        interpolation: img.Interpolation.cubic,
      );
    }
    strip = img.adjustColor(
      img.grayscale(strip),
      contrast: 1.55,
      brightness: 1.05,
    );
    return img.encodeJpg(strip, quality: 95);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? _rotateImagesTask(Map<String, dynamic> args) {
  try {
    final decoded = img.decodeImage(args['crop'] as Uint8List);
    if (decoded == null) return null;
    final degrees = (args['degrees'] as num).toInt();
    final rotated = img.copyRotate(decoded, angle: degrees);
    final width = rotated.width;
    final height = rotated.height;
    final stripTop = (height * 0.84).round().clamp(0, height - 1);
    var strip = img.copyCrop(
      rotated,
      x: 0,
      y: stripTop,
      width: width,
      height: height - stripTop,
    );
    if (strip.width < 1600) {
      strip = img.copyResize(
        strip,
        width: 1600,
        interpolation: img.Interpolation.cubic,
      );
    }
    strip = img.adjustColor(
      img.grayscale(strip),
      contrast: 1.4,
      brightness: 1.05,
    );
    return <String, dynamic>{
      'crop': img.encodeJpg(rotated, quality: 90),
      'strip': img.encodeJpg(strip, quality: 92),
      'width': width,
      'height': height,
      'tight': true,
    };
  } catch (_) {
    return null;
  }
}

img.Image? _detectAndWarpCard(img.Image source, {bool largeCard = false}) {
  CardQuad? quad;
  if (largeCard) {
    final expected = _largeCardFrame(source.width, source.height);
    quad = CardDetector.detect(
      source,
      expectedLeft: expected.left,
      expectedTop: expected.top,
      expectedRight: expected.right,
      expectedBottom: expected.bottom,
    );
  } else {
    // Try the normal gallery prior, the on-screen scan frame and a large-card
    // prior, then keep the best-supported outer card boundary. Close-up
    // photos (common for MTG sagas and foil cards) otherwise lock onto the
    // printed inner frame and lose the bottom collector-number line.
    quad = CardDetector.detectBest(source);
  }
  if (quad == null) return null;
  return CardDetector.warpCardPadded(source, quad, outWidth: 840);
}

/// A large portrait-card prior for photos where the card fills most of the
/// frame (e.g. a sideways card in a portrait photo after rotating the photo).
({double left, double top, double right, double bottom}) _largeCardFrame(
  int width,
  int height,
) {
  final aspect = width / height;
  const heightFraction = 0.80;
  const centerY = 0.48;
  final widthFraction = (heightFraction * _cardAspect / aspect).clamp(
    0.22,
    0.92,
  );
  final left = (0.5 - widthFraction / 2).clamp(0.0, 0.9);
  final right = (0.5 + widthFraction / 2).clamp(0.1, 1.0);
  final top = (centerY - heightFraction / 2).clamp(0.0, 0.9);
  final bottom = (centerY + heightFraction / 2).clamp(0.1, 1.0);
  return (left: left, top: top, right: right, bottom: bottom);
}

Map<String, dynamic>? _prepareImagesTask(Map<String, dynamic> args) {
  try {
    final path = args['path'] as String;
    final widthFraction = (args['widthFraction'] as num).toDouble();
    final tightCard = args['tightCard'] == true;

    final bytes = File(path).readAsBytesSync();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);

    var ocrCrop = oriented;
    var tight = tightCard;
    late int stripTop;
    late int stripBottom;

    if (tightCard) {
      // The live scanner already cropped/warped the card; use the whole image
      // for OCR and read the bottom edge for number + set code.
      if (ocrCrop.width > 1600) {
        ocrCrop = img.copyResize(
          ocrCrop,
          width: 1600,
          interpolation: img.Interpolation.average,
        );
      }
      stripTop = (ocrCrop.height * 0.84).round().clamp(0, ocrCrop.height - 1);
      stripBottom = ocrCrop.height;
    } else {
      // Detect the card quadrilateral around the expected scan frame and
      // warp it to an upright 2.5 : 3.5 card. This removes table background,
      // tilt and perspective before OCR and DINOv2.
      //
      // Photos taken with the system camera can be landscape with the card
      // lying sideways (and manual gallery photos can be rotated at any
      // angle). Try a portrait conversion first when the photo is landscape,
      // and fall back to the other orientation if no card is found.
      img.Image working = oriented;
      img.Image? warped;
      if (oriented.width > oriented.height) {
        final rotatedCw = img.copyRotate(oriented, angle: 90);
        warped = _detectAndWarpCard(rotatedCw);
        working = rotatedCw;
        if (warped == null) {
          final originalWarp = _detectAndWarpCard(oriented, largeCard: true);
          if (originalWarp != null) {
            warped = originalWarp;
            working = oriented;
          }
        }
        if (warped == null) {
          final rotatedCcw = img.copyRotate(oriented, angle: 270);
          final ccwWarp = _detectAndWarpCard(rotatedCcw);
          if (ccwWarp != null) {
            warped = ccwWarp;
            working = rotatedCcw;
          }
        }
      } else {
        warped = _detectAndWarpCard(oriented);
        if (warped == null) {
          // Sideways card in a portrait photo: rotate the whole photo and
          // use the large-card prior on the resulting landscape image.
          final rotatedCw = img.copyRotate(oriented, angle: 90);
          final rotatedWarp = _detectAndWarpCard(rotatedCw, largeCard: true);
          if (rotatedWarp != null) {
            warped = rotatedWarp;
            working = rotatedCw;
          }
        }
      }
      if (warped != null) {
        tight = true;
        ocrCrop = warped;
        stripTop = (ocrCrop.height * 0.84).round().clamp(0, ocrCrop.height - 1);
        stripBottom = ocrCrop.height;
      } else {
        final rect = _cardRect(working.width, working.height, widthFraction);
        final card = img.copyCrop(
          working,
          x: rect.x,
          y: rect.y,
          width: rect.width,
          height: rect.height,
        );
        ocrCrop = card;
        if (ocrCrop.width > 1600) {
          ocrCrop = img.copyResize(
            ocrCrop,
            width: 1600,
            interpolation: img.Interpolation.average,
          );
        }

        // The crop is 95 % of the photo width. The card inside the scan frame
        // is centered at 46 % of the screen height, which lands at different
        // relative heights inside this crop depending on the photo aspect:
        //  * 16:9 camera frames -> the crop is shorter than the photo, the card
        //    bottom sits around 72-90 % of the crop height,
        //  * 4:3 photos -> the crop spans the full photo height, card bottom
        //    sits around 60-84 % of the crop height.
        // Sampling the wrong band used to read the table below the card.
        final cropHeightFraction = rect.height / working.height;
        final bandStart = cropHeightFraction >= 0.9 ? 0.60 : 0.70;
        final bandEnd = cropHeightFraction >= 0.9 ? 0.84 : 0.92;
        stripTop = (ocrCrop.height * bandStart).round().clamp(
          0,
          ocrCrop.height - 1,
        );
        stripBottom = (ocrCrop.height * bandEnd).round().clamp(
          stripTop + 1,
          ocrCrop.height,
        );
      }
    }
    final cropJpeg = img.encodeJpg(ocrCrop, quality: 90);

    // Bottom strip with the collector number and printed set code, read from
    // the already cropped card (no second decode of the full photo).
    var strip = img.copyCrop(
      ocrCrop,
      x: 0,
      y: stripTop,
      width: ocrCrop.width,
      height: stripBottom - stripTop,
    );
    if (strip.width < 1600) {
      strip = img.copyResize(
        strip,
        width: 1600,
        interpolation: img.Interpolation.cubic,
      );
    }
    strip = img.adjustColor(
      img.grayscale(strip),
      contrast: 1.4,
      brightness: 1.05,
    );
    final stripJpeg = img.encodeJpg(strip, quality: 92);

    return <String, dynamic>{
      'crop': cropJpeg,
      'strip': stripJpeg,
      'width': ocrCrop.width,
      'height': ocrCrop.height,
      'tight': tight,
    };
  } catch (_) {
    return null;
  }
}

Uint8List? _grayscaleTask(Uint8List cropJpeg) {
  try {
    final decoded = img.decodeImage(cropJpeg);
    if (decoded == null) return null;
    final gray = img.adjustColor(
      img.grayscale(decoded),
      contrast: 1.3,
      brightness: 1.05,
    );
    return img.encodeJpg(gray, quality: 90);
  } catch (_) {
    return null;
  }
}

const double _cardAspect = 2.5 / 3.5;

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
  final y = ((height - cropHeight) / 2).clamp(0, height - cropHeight).toInt();
  return (x: x, y: y, width: cropWidth, height: cropHeight);
}
