import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raritio/services/live_frame_service.dart';
import 'package:raritio/services/scan_image_service.dart';

void main() {
  test('live frame isolate rotates NV21 luminance and builds OCR bands', () async {
    const width = 320;
    const height = 180;
    final luminance = Uint8List(width * height * 3 ~/ 2);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        luminance[y * width + x] = ((x + y) % 256);
      }
    }
    final prepared = await prepareLiveFrame(
      nv21: luminance,
      width: width,
      height: height,
      rotationDegrees: 90,
      cardLeft: 0.18,
      cardTop: 0.22,
      cardRight: 0.82,
      cardBottom: 0.70,
    );
    expect(prepared, isNotNull);
    expect(prepared!.nameWidth, 1400);
    expect(prepared.stripWidth, 1600);
    final frame = img.decodeImage(prepared.frameJpeg);
    expect(frame, isNotNull);
    // The live frame is now a tight card crop (portrait, taller than wide).
    expect(frame!.width, 700);
    expect(frame.height, greaterThan(frame.width));
    expect(frame.getPixel(frame.width ~/ 2, frame.height ~/ 2).r, greaterThan(10));
    expect(img.decodeImage(prepared.nameJpeg), isNotNull);
    expect(img.decodeImage(prepared.stripJpeg), isNotNull);
  });

  test('scan preparation decodes a photo once and crops card + strip', () async {
    final dir = await Directory.systemTemp.createTemp('raritio_scan_test');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
    final photo = img.Image(width: 900, height: 1400);
    img.fill(photo, color: img.ColorRgb8(40, 90, 160));
    final path = '${dir.path}/photo.jpg';
    await File(path).writeAsBytes(img.encodeJpg(photo, quality: 85));

    final service = ScanImageService();
    final prepared = await service.prepareImages(path, widthFraction: 0.95);
    expect(prepared, isNotNull);
    final crop = img.decodeImage(prepared!.cropJpeg);
    expect(crop, isNotNull);
    expect(crop!.width, (900 * 0.95).round());
    expect(crop.height, lessThanOrEqualTo((1400 * 0.99).round()));
    final strip = img.decodeImage(prepared.stripJpeg);
    expect(strip, isNotNull);
    expect(strip!.width, 1600);

    final gray = await service.grayscaleJpeg(prepared.cropJpeg);
    expect(gray, isNotNull);
    expect(img.decodeImage(gray!), isNotNull);
  });

  test('bottom strip lands on the card bottom for 16:9 and 4:3 photos', () async {
    final dir = await Directory.systemTemp.createTemp('raritio_strip_test');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
    final service = ScanImageService();

    Future<bool> stripSeesCardBottom(int width, int height) async {
      final photo = img.Image(width: width, height: height);
      img.fill(photo, color: img.ColorRgb8(20, 40, 80)); // table
      // Card frame on a typical 20:9 phone (screen aspect 0.45).
      final cardWidth = (0.82 * 0.45 * height).round();
      final cardHeight = (cardWidth / (2.5 / 3.5)).round();
      final left = ((width - cardWidth) / 2).round();
      final top = (0.46 * height - cardHeight / 2).round();
      img.fillRect(
        photo,
        x1: left,
        y1: top,
        x2: left + cardWidth,
        y2: top + cardHeight,
        color: img.ColorRgb8(235, 235, 235),
      );
      // Collector number line near the bottom edge of the card (with a small
      // white border below, like real cards have).
      final bandTop = top + cardHeight - (cardHeight * 0.10).round();
      final bandBottom = top + cardHeight - (cardHeight * 0.03).round();
      img.fillRect(
        photo,
        x1: left,
        y1: bandTop,
        x2: left + cardWidth,
        y2: bandBottom,
        color: img.ColorRgb8(200, 0, 0),
      );
      final path = '${dir.path}/photo_${width}x$height.jpg';
      await File(path).writeAsBytes(img.encodeJpg(photo, quality: 92));
      final prepared = await service.prepareImages(path);
      if (prepared == null) return false;
      final strip = img.decodeImage(prepared.stripJpeg);
      if (strip == null) return false;
      var dark = 0;
      var total = 0;
      for (var y = 0; y < strip.height; y += 4) {
        for (var x = 0; x < strip.width; x += 8) {
          final pixel = strip.getPixel(x, y);
          total++;
          // The strip is grayscale: the dark marker on the white card is
          // darker than the grey table background.
          if (pixel.r < 110) dark++;
        }
      }
      return total > 0 && dark / total > 0.03;
    }

    expect(await stripSeesCardBottom(720, 1280), isTrue, reason: '16:9 camera frame');
    expect(await stripSeesCardBottom(900, 1200), isTrue, reason: '4:3 photo');
  });
}
