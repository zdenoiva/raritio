import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// One prepared live-camera frame: the upright full frame (used to freeze the
/// scan) plus tight bands around the card title and the bottom strip, which
/// are the only regions ML Kit has to read while scanning.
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

/// Turns a raw camera stream frame (NV21 luminance) into upright OCR bands.
/// Runs in a background isolate so the preview stays smooth.
Future<LiveFramePrepared?> prepareLiveFrame({
  required Uint8List luminance,
  required int width,
  required int height,
  required int rotationDegrees,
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
    final frameJpeg = img.encodeJpg(upright, quality: 78);

    // The scan frame is centered at 46% of the screen height and spans about
    // 15%..77% of the height, so the title sits around 15-38% and the
    // collector number line around 62-80%.
    final nameCrop = _cropFraction(upright, 0.08, 0.14, 0.92, 0.38);
    var nameImage = nameCrop;
    final nameTarget = 1200;
    if (nameImage.width < nameTarget) {
      nameImage = img.copyResize(
        nameImage,
        width: nameTarget,
        interpolation: img.Interpolation.cubic,
      );
    }
    nameImage = _stretchContrast(nameImage);
    final nameJpeg = img.encodeJpg(nameImage, quality: 92);

    final stripCrop = _cropFraction(upright, 0.08, 0.62, 0.92, 0.80);
    var stripImage = stripCrop;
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

img.Image _cropFraction(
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
