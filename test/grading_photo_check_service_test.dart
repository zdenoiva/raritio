import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raritio/services/grading_photo_check_service.dart';

Future<File> _patternPhoto(int width, int height) async {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final value = ((x ~/ 12) + (y ~/ 12)).isEven ? 90 : 190;
      image.setPixelRgb(x, y, value, value, value);
    }
  }
  final dir = await Directory.systemTemp.createTemp('raritio_grading_test_');
  final file = File('${dir.path}/photo.jpg');
  await file.writeAsBytes(img.encodeJpg(image, quality: 92));
  return file;
}

void main() {
  final service = GradingPhotoCheckService();

  test('accepts a normal 720x1280 portrait camera photo', () async {
    final file = await _patternPhoto(720, 1280);
    try {
      final check = await service.check(file.path);
      expect(check.width, 720);
      expect(check.height, 1280);
      expect(check.issues.where((issue) => issue.contains('malá')), isEmpty);
      expect(check.ok, isTrue, reason: check.issues.join(' | '));
    } finally {
      await file.parent.delete(recursive: true);
    }
  });

  test('still rejects a genuinely tiny photo', () async {
    final file = await _patternPhoto(420, 600);
    try {
      final check = await service.check(file.path);
      expect(check.ok, isFalse);
      expect(check.issues.any((issue) => issue.contains('malá')), isTrue);
    } finally {
      await file.parent.delete(recursive: true);
    }
  });
}
