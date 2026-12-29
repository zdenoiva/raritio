import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'card_detection_service.dart';

/// One prepared live-camera frame: a tight card image (used to freeze the
/// scan and for visual matching) plus zoomed bands for the card title and the
/// bottom edge (collector number + set code).
class LiveFramePrepared {
  const LiveFramePrepared({
    required this.frameJpeg,
    required this.nameJpeg,
    required this.stripJpeg,
    required this.nameWidth,
    required this.nameHeight,
    required this.stripWidth,
    required this.stripHeight,
    this.cardDetected = false,
  });

  final Uint8List frameJpeg;
  final Uint8List nameJpeg;
  final Uint8List stripJpeg;
  final int nameWidth;
  final int nameHeight;
  final int stripWidth;
  final int stripHeight;
  final bool cardDetected;

  factory LiveFramePrepared.fromMap(Map<String, dynamic> map) {
    return LiveFramePrepared(
      frameJpeg: map['frame'] as Uint8List,
      nameJpeg: map['name'] as Uint8List,
      stripJpeg: map['strip'] as Uint8List,
      nameWidth: map['nameWidth'] as int,
      nameHeight: map['nameHeight'] as int,
      stripWidth: map['stripWidth'] as int,
      stripHeight: map['stripHeight'] as int,
      cardDetected: map['cardDetected'] == true,
    );
  }
}

/// Turns a raw camera stream frame (NV21 luminance) into an upright card crop
/// and zoomed title / bottom OCR bands.
///
/// [cardLeft], [cardTop], [cardRight], [cardBottom] are normalized (0..1)
/// coordinates of the scan frame inside the upright camera image, computed by
/// the scanner from the on-screen frame rect. Without them a central frame
/// estimate is used.
///
/// Runs in a background isolate so the preview stays smooth.
Future<LiveFramePrepared?> prepareLiveFrame({
  required Uint8List nv21,
  required int width,
  required int height,
  required int rotationDegrees,
  double? cardLeft,
  double? cardTop,
  double? cardRight,
  double? cardBottom,
}) async {
  if (width <= 0 || height <= 0 || nv21.length < width * height) {
    return null;
  }
  try {
    final map = await Isolate.run(
      () => _prepareLiveTask(<String, dynamic>{
        'nv21': nv21,
        'width': width,
        'height': height,
        'rotation': rotationDegrees,
        'left': cardLeft,
        'top': cardTop,
        'right': cardRight,
        'bottom': cardBottom,
      }),
    );
    if (map == null) return null;
    return LiveFramePrepared.fromMap(map);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? _prepareLiveTask(Map<String, dynamic> args) {
  try {
    final nv21 = args['nv21'] as Uint8List;
    final width = args['width'] as int;
    final height = args['height'] as int;
    final rotation = ((args['rotation'] as int) % 360 + 360) % 360;

    // Stream frames are only used for live hints. Converting the full
    // 720x1280 buffer to RGB, rotating and detecting on it every frame was the
    // main reason live scanning felt slow. Work on a compact copy instead.
    final color = _nv21ToRgbScaled(nv21, width, height, maxSide: 720);
    final upright = rotation == 0
        ? color
        : img.copyRotate(color, angle: rotation.toDouble());

    // Card region in the upright frame. The scanner passes the exact frame
    // position; the fallback matches a typical 20:9 portrait screen.
    var left = _doubleArg(args['left'], 0.17);
    var top = _doubleArg(args['top'], 0.20);
    var right = _doubleArg(args['right'], 0.83);
    var bottom = _doubleArg(args['bottom'], 0.72);
    if (right - left < 0.1 || bottom - top < 0.1) {
      left = 0.17;
      top = 0.20;
      right = 0.83;
      bottom = 0.72;
    }

    img.Image card;
    final quad = CardDetector.detect(
      upright,
      expectedLeft: left,
      expectedTop: top,
      expectedRight: right,
      expectedBottom: bottom,
      multiChannel: false,
    );
    final warped = quad == null
        ? null
        : CardDetector.warpCardPadded(upright, quad, outWidth: 520);
    if (warped != null) {
      card = warped;
    } else {
      card = _cropNormalized(upright, left, top, right, bottom);
    }
    var frameImage = card;
    final frameTarget = 600;
    if (frameImage.width < frameTarget) {
      frameImage = img.copyResize(
        frameImage,
        width: frameTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    final frameJpeg = img.encodeJpg(frameImage, quality: 82);

    // Title sits in the top third of the card. 1100 px is still ~2x the
    // compact card crop and plenty for ML Kit, without huge JPEGs per frame.
    final nameBand = _cropNormalized(frameImage, 0.02, 0.03, 0.98, 0.32);
    var nameImage = nameBand;
    final nameTarget = 1100;
    if (nameImage.width < nameTarget) {
      nameImage = img.copyResize(
        nameImage,
        width: nameTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    nameImage = _stretchContrast(nameImage);
    final nameJpeg = img.encodeJpg(nameImage, quality: 86);

    // Collector number, set code and illustrator live in the bottom edge.
    final stripBand = _cropNormalized(frameImage, 0.02, 0.86, 0.98, 0.995);
    var stripImage = stripBand;
    final stripTarget = 1200;
    if (stripImage.width < stripTarget) {
      stripImage = img.copyResize(
        stripImage,
        width: stripTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    stripImage = img.grayscale(
      img.adjustColor(stripImage, contrast: 1.4, brightness: 1.05),
    );
    final stripJpeg = img.encodeJpg(stripImage, quality: 84);

    return <String, dynamic>{
      'frame': frameJpeg,
      'name': nameJpeg,
      'strip': stripJpeg,
      'nameWidth': nameImage.width,
      'nameHeight': nameImage.height,
      'stripWidth': stripImage.width,
      'stripHeight': stripImage.height,
      'cardDetected': quad != null,
    };
  } catch (_) {
    return null;
  }
}

/// Converts an NV21 buffer (Y plane + interleaved VU chroma) to RGB while
/// downscaling the longer side to [maxSide] pixels. Nearest-neighbour sampling
/// is intentional: it is many times cheaper than converting the full frame and
/// still keeps more than enough detail for the title and collector line.
img.Image _nv21ToRgbScaled(
  Uint8List nv21,
  int width,
  int height, {
  int maxSide = 720,
}) {
  final scale = width > height
      ? (width > maxSide ? maxSide / width : 1.0)
      : (height > maxSide ? maxSide / height : 1.0);
  final outWidth = (width * scale).round().clamp(1, width);
  final outHeight = (height * scale).round().clamp(1, height);
  final image = img.Image(width: outWidth, height: outHeight, numChannels: 3);
  final out = image.getBytes();
  final wh = width * height;
  if (nv21.length < wh + (wh >> 1)) {
    // Only luminance was supplied: build a grayscale RGB image.
    for (var y = 0; y < outHeight; y++) {
      final srcY = (y / scale).floor().clamp(0, height - 1);
      for (var x = 0; x < outWidth; x++) {
        final srcX = (x / scale).floor().clamp(0, width - 1);
        final value = nv21[srcY * width + srcX];
        final o = (y * outWidth + x) * 3;
        out[o] = value;
        out[o + 1] = value;
        out[o + 2] = value;
      }
    }
    return image;
  }
  final rAdd = Int16List(256);
  final gAddU = Int16List(256);
  final gAddV = Int16List(256);
  final bAdd = Int16List(256);
  for (var i = 0; i < 256; i++) {
    final d = i - 128;
    rAdd[i] = (1436 * d) >> 10;
    gAddU[i] = (352 * d) >> 10;
    gAddV[i] = (731 * d) >> 10;
    bAdd[i] = (1815 * d) >> 10;
  }
  final invScale = 1.0 / scale;
  for (var y = 0; y < outHeight; y++) {
    final srcY = (y * invScale).floor().clamp(0, height - 1);
    final row = srcY * width;
    final uvRow = wh + (srcY >> 1) * width;
    final outRow = y * outWidth;
    for (var x = 0; x < outWidth; x++) {
      final srcX = (x * invScale).floor().clamp(0, width - 1);
      final yv = nv21[row + srcX];
      final uvIdx = uvRow + (srcX & ~1);
      final v = nv21[uvIdx];
      final u = nv21[uvIdx + 1];
      var r = yv + rAdd[v];
      var g = yv - gAddU[u] - gAddV[v];
      var b = yv + bAdd[u];
      if (r < 0) r = 0;
      if (r > 255) r = 255;
      if (g < 0) g = 0;
      if (g > 255) g = 255;
      if (b < 0) b = 0;
      if (b > 255) b = 255;
      final o = (outRow + x) * 3;
      out[o] = r;
      out[o + 1] = g;
      out[o + 2] = b;
    }
  }
  return image;
}

double _doubleArg(dynamic value, double fallback) {
  if (value is num) return value.toDouble();
  return fallback;
}

img.Image _cropNormalized(
  img.Image source,
  double left,
  double top,
  double right,
  double bottom,
) {
  final x = (source.width * left).round().clamp(0, source.width - 1);
  final y = (source.height * top).round().clamp(0, source.height - 1);
  var w = (source.width * (right - left)).round();
  var h = (source.height * (bottom - top)).round();
  w = w.clamp(1, source.width - x);
  h = h.clamp(1, source.height - y);
  return img.copyCrop(source, x: x, y: y, width: w, height: h);
}

img.Image _stretchContrast(img.Image image) {
  return img.adjustColor(image, contrast: 1.25, brightness: 1.03);
}
