import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raritio/services/custom_card_image_service.dart';

Future<img.Image> _decodeDataUri(String? dataUri) async {
  expect(dataUri, isNotNull);
  expect(dataUri, startsWith('data:image/jpeg;base64,'));
  final bytes = base64Decode(dataUri!.split(',').last);
  final decoded = img.decodeJpg(bytes);
  expect(decoded, isNotNull);
  return decoded!;
}

void main() {
  test('crops a plain camera photo to a card-shaped JPEG data URI', () async {
    final source = img.Image(width: 1000, height: 1400);
    img.fill(source, color: img.ColorRgb8(120, 80, 200));

    final file = File(
      '${Directory.systemTemp.path}/raritio_custom_card_image_test.jpg',
    );
    await file.writeAsBytes(img.encodeJpg(source));

    final service = CustomCardImageService();
    final dataUri = await service.prepareFromFile(file.path);
    await file.delete();

    final decoded = await _decodeDataUri(dataUri);
    expect(decoded.width, 720);
    expect(decoded.height, closeTo(1008, 2));
  });

  test('detects and warps the card in a custom card photo', () async {
    final photo = img.Image(width: 600, height: 840, numChannels: 3);
    img.fill(photo, color: img.ColorRgb8(35, 70, 130));
    final card = <img.Point>[
      img.Point(150, 180),
      img.Point(455, 170),
      img.Point(460, 600),
      img.Point(145, 610),
    ];
    img.fillPolygon(photo, vertices: card, color: img.ColorRgb8(235, 230, 220));

    final file = File(
      '${Directory.systemTemp.path}/raritio_custom_card_detect_test.jpg',
    );
    await file.writeAsBytes(img.encodeJpg(photo));
    final dataUri = await CustomCardImageService().prepareFromFile(file.path);
    await file.delete();

    final decoded = await _decodeDataUri(dataUri);
    expect(decoded.width, 720);
    expect(decoded.height, closeTo(1008, 2));
    // The warped crop is filled with the card color near its edges; the old
    // centered crop kept the blue table background in the corners.
    final sample = decoded.getPixel(30, 80);
    expect(sample.r, greaterThan(180));
    expect(sample.g, greaterThan(170));
    expect(sample.b, greaterThan(160));
  });

  test(
    'falls back to the on-screen scan frame when no card is detected',
    () async {
      final photo = img.Image(width: 1000, height: 1400);
      for (var x = 0; x < photo.width; x++) {
        final t = x / (photo.width - 1);
        final color = img.ColorRgb8(
          (220 * (1 - t) + 40 * t).round(),
          40,
          (40 * (1 - t) + 220 * t).round(),
        );
        for (var y = 0; y < photo.height; y++) {
          photo.setPixel(x, y, color);
        }
      }
      final file = File(
        '${Directory.systemTemp.path}/raritio_custom_card_frame_test.jpg',
      );
      await file.writeAsBytes(img.encodeJpg(photo, quality: 92));
      const hint = CustomCardCropHint(
        screenWidth: 1000,
        screenHeight: 1400,
        left: 0,
        top: 0,
        right: 500,
        bottom: 700,
      );
      final dataUri = await CustomCardImageService().prepareFromFile(
        file.path,
        cropHint: hint,
      );
      await file.delete();

      final decoded = await _decodeDataUri(dataUri);
      var red = 0;
      var blue = 0;
      for (var y = 0; y < decoded.height; y += 8) {
        for (var x = 0; x < decoded.width; x += 8) {
          final p = decoded.getPixel(x, y);
          red += p.r.round();
          blue += p.b.round();
        }
      }
      expect(red, greaterThan(blue + 5000));
    },
  );
}
