import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'card_detection_service.dart';

/// Optional geometry of the on-screen scan frame, used as a fallback when the
/// card boundary detector fails on a custom-card photo.
class CustomCardCropHint {
  const CustomCardCropHint({
    required this.screenWidth,
    required this.screenHeight,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double screenWidth;
  final double screenHeight;
  final double left;
  final double top;
  final double right;
  final double bottom;
}

/// Turns a camera photo into a small, card-shaped JPEG that can be stored in
/// the web state as a data URI.
///
/// It first detects the physical card and perspective-warps it upright. When
/// detection fails, it crops the card frame from the capture preview, and only
/// then falls back to a centered 2.5:3.5 crop.
class CustomCardImageService {
  static const double _cardAspect = 2.5 / 3.5;
  static const int _outputWidth = 720;
  static const int _jpegQuality = 84;

  Future<String?> prepareFromFile(
    String path, {
    CustomCardCropHint? cropHint,
  }) async {
    final jpeg = await prepareBytesFromFile(path, cropHint: cropHint);
    if (jpeg == null || jpeg.isEmpty) return null;
    return 'data:image/jpeg;base64,${base64Encode(jpeg)}';
  }

  /// Same processing as [prepareFromFile], but returns the JPEG bytes so they
  /// can be stored in the persistent card photo store instead of inlined.
  Future<Uint8List?> prepareBytesFromFile(
    String path, {
    CustomCardCropHint? cropHint,
  }) async {
    try {
      final jpeg = await Isolate.run(
        () => _prepareCustomCardTask(<String, dynamic>{
          'path': path,
          'screenWidth': cropHint?.screenWidth ?? 0.0,
          'screenHeight': cropHint?.screenHeight ?? 0.0,
          'left': cropHint?.left ?? 0.0,
          'top': cropHint?.top ?? 0.0,
          'right': cropHint?.right ?? 0.0,
          'bottom': cropHint?.bottom ?? 0.0,
        }),
      );
      if (jpeg == null || jpeg.isEmpty) return null;
      return jpeg;
    } catch (_) {
      return null;
    }
  }
}

Uint8List? _prepareCustomCardTask(Map<String, dynamic> args) {
  try {
    final path = args['path'] as String;
    final bytes = File(path).readAsBytesSync();
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width < 2 || decoded.height < 2) {
      return null;
    }
    final oriented = img.bakeOrientation(decoded);

    img.Image? cropped = _detectAndWarpCard(oriented);
    if (cropped == null) {
      final screenWidth = (args['screenWidth'] as num).toDouble();
      final screenHeight = (args['screenHeight'] as num).toDouble();
      final left = (args['left'] as num).toDouble();
      final top = (args['top'] as num).toDouble();
      final right = (args['right'] as num).toDouble();
      final bottom = (args['bottom'] as num).toDouble();
      if (screenWidth > 0 && screenHeight > 0 && right > left && bottom > top) {
        cropped = _cropToScanFrame(
          oriented,
          screenWidth: screenWidth,
          screenHeight: screenHeight,
          left: left,
          top: top,
          right: right,
          bottom: bottom,
        );
      }
    }
    cropped ??= _centeredCardCrop(oriented);

    final resized = img.copyResize(
      cropped,
      width: CustomCardImageService._outputWidth,
      interpolation: img.Interpolation.average,
    );
    return img.encodeJpg(resized, quality: CustomCardImageService._jpegQuality);
  } catch (_) {
    return null;
  }
}

img.Image? _detectAndWarpCard(img.Image oriented) {
  img.Image? tryWarp(img.Image source) {
    final quad = CardDetector.detectBest(source);
    if (quad == null) return null;
    // Keep a small safety margin around the detected outer edges so rounded
    // card corners / thin borders are not clipped in the saved custom image.
    final padded = CardDetector.padQuad(
      quad,
      top: 0.035,
      side: 0.012,
      bottom: 0.012,
    );
    return CardDetector.warpCard(
      source,
      padded,
      outWidth: CustomCardImageService._outputWidth,
    );
  }

  if (oriented.width <= oriented.height) {
    final upright = tryWarp(oriented);
    if (upright != null) return upright;
    // Sideways card in a portrait photo.
    final rotatedCw = img.copyRotate(oriented, angle: 90);
    final cw = tryWarp(rotatedCw);
    if (cw != null) return cw;
    final rotatedCcw = img.copyRotate(oriented, angle: 270);
    return tryWarp(rotatedCcw);
  }

  // Landscape photo: usually a sideways portrait card, so try rotating first.
  final rotatedCw = img.copyRotate(oriented, angle: 90);
  final cw = tryWarp(rotatedCw);
  if (cw != null) return cw;
  final rotatedCcw = img.copyRotate(oriented, angle: 270);
  final ccw = tryWarp(rotatedCcw);
  if (ccw != null) return ccw;
  return tryWarp(oriented);
}

img.Image _cropToScanFrame(
  img.Image source, {
  required double screenWidth,
  required double screenHeight,
  required double left,
  required double top,
  required double right,
  required double bottom,
}) {
  final width = source.width;
  final height = source.height;
  // The camera preview uses BoxFit.cover: map screen coordinates through the
  // centered cover-cropped preview into the upright photo's pixel space.
  final scale = math.max(screenWidth / width, screenHeight / height);
  final displayedWidth = width * scale;
  final displayedHeight = height * scale;
  final offsetX = (displayedWidth - screenWidth) / 2;
  final offsetY = (displayedHeight - screenHeight) / 2;
  var l = ((left + offsetX) / displayedWidth).clamp(0.0, 1.0);
  var t = ((top + offsetY) / displayedHeight).clamp(0.0, 1.0);
  var r = ((right + offsetX) / displayedWidth).clamp(0.0, 1.0);
  var b = ((bottom + offsetY) / displayedHeight).clamp(0.0, 1.0);
  // Tiny safety margin so a card aligned exactly with the frame keeps its
  // rounded outer corners.
  final frameW = r - l;
  final frameH = b - t;
  l = (l - frameW * 0.015).clamp(0.0, 1.0);
  t = (t - frameH * 0.015).clamp(0.0, 1.0);
  r = (r + frameW * 0.015).clamp(0.0, 1.0);
  b = (b + frameH * 0.015).clamp(0.0, 1.0);

  var cropWidth = ((r - l) * width).round();
  var cropHeight = ((b - t) * height).round();
  final x = (l * width).round().clamp(0, width - 1);
  final y = (t * height).round().clamp(0, height - 1);
  cropWidth = cropWidth.clamp(1, width - x);
  cropHeight = cropHeight.clamp(1, height - y);
  return img.copyCrop(source, x: x, y: y, width: cropWidth, height: cropHeight);
}

img.Image _centeredCardCrop(img.Image oriented) {
  var cropWidth = (oriented.width * 0.84).round();
  var cropHeight = (cropWidth / CustomCardImageService._cardAspect).round();
  final maxHeight = (oriented.height * 0.94).round();

  if (cropHeight > maxHeight) {
    cropHeight = maxHeight;
    cropWidth = (cropHeight * CustomCardImageService._cardAspect).round();
  }

  cropWidth = cropWidth.clamp(1, oriented.width);
  cropHeight = cropHeight.clamp(1, oriented.height);

  final x = ((oriented.width - cropWidth) / 2).round();
  final desiredY =
      ((oriented.height - cropHeight) / 2).round() +
      (oriented.height * 0.015).round();
  final y = desiredY.clamp(0, oriented.height - cropHeight).toInt();

  return img.copyCrop(
    oriented,
    x: x,
    y: y,
    width: cropWidth,
    height: cropHeight,
  );
}
