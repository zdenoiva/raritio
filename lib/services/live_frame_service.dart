import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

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
  });

  final Uint8List frameJpeg;
  final Uint8List nameJpeg;
  final Uint8List stripJpeg;
  final int nameWidth;
  final int nameHeight;
  final int stripWidth;
  final int stripHeight;

  factory LiveFramePrepared.fromMap(Map<String, dynamic> map) {
    return LiveFramePrepared(
      frameJpeg: map['frame'] as Uint8List,
      nameJpeg: map['name'] as Uint8List,
      stripJpeg: map['strip'] as Uint8List,
      nameWidth: map['nameWidth'] as int,
      nameHeight: map['nameHeight'] as int,
      stripWidth: map['stripWidth'] as int,
      stripHeight: map['stripHeight'] as int,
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
  required Uint8List luminance,
  required int width,
  required int height,
  required int rotationDegrees,
  double? cardLeft,
  double? cardTop,
  double? cardRight,
  double? cardBottom,
}) async {
  if (width <= 0 || height <= 0 || luminance.length < width * height) {
    return null;
  }
  try {
    final map = await Isolate.run(
      () => _prepareLiveTask(<String, dynamic>{
        'luminance': luminance,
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
    final luminance = args['luminance'] as Uint8List;
    final width = args['width'] as int;
    final height = args['height'] as int;
    final rotation = ((args['rotation'] as int) % 360 + 360) % 360;

    final gray = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: luminance.buffer,
      bytesOffset: luminance.offsetInBytes,
      numChannels: 1,
    );
    final upright = rotation == 0
        ? gray
        : img.copyRotate(gray, angle: rotation.toDouble());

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

    final card = _cropNormalized(upright, left, top, right, bottom);
    var frameImage = card;
    final frameTarget = 1100;
    if (frameImage.width < frameTarget) {
      frameImage = img.copyResize(
        frameImage,
        width: frameTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    final frameJpeg = img.encodeJpg(frameImage, quality: 88);

    // Title sits in the top third of the card. Read only that band, upscaled
    // generously so ML Kit gets large, clean letters (no table background).
    final nameBand = _cropNormalized(frameImage, 0.02, 0.03, 0.98, 0.32);
    var nameImage = nameBand;
    final nameTarget = 1400;
    if (nameImage.width < nameTarget) {
      nameImage = img.copyResize(
        nameImage,
        width: nameTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    nameImage = _stretchContrast(nameImage);
    final nameJpeg = img.encodeJpg(nameImage, quality: 92);

    // Collector number, set code and illustrator live in the bottom ~22 %.
    final stripBand = _cropNormalized(frameImage, 0.02, 0.76, 0.98, 0.99);
    var stripImage = stripBand;
    final stripTarget = 1600;
    if (stripImage.width < stripTarget) {
      stripImage = img.copyResize(
        stripImage,
        width: stripTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    stripImage = img.adjustColor(stripImage, contrast: 1.4, brightness: 1.05);
    final stripJpeg = img.encodeJpg(stripImage, quality: 92);

    return <String, dynamic>{
      'frame': frameJpeg,
      'name': nameJpeg,
      'strip': stripJpeg,
      'nameWidth': nameImage.width,
      'nameHeight': nameImage.height,
      'stripWidth': stripImage.width,
      'stripHeight': stripImage.height,
    };
  } catch (_) {
    return null;
  }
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
