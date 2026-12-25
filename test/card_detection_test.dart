import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raritio/services/card_detection_service.dart';

void main() {
  test('detects a slightly rotated/perspective card and warps it upright', () {
    final image = img.Image(width: 600, height: 840, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(40, 70, 120));

    final card = <img.Point>[
      img.Point(150, 180),
      img.Point(455, 165),
      img.Point(465, 600),
      img.Point(140, 614),
    ];
    img.fillPolygon(image, vertices: card, color: img.ColorRgb8(225, 225, 225));

    // Coloured markers near the top-left and bottom-right of the card prove
    // the warp keeps the card orientation.
    img.fillPolygon(
      image,
      vertices: [
        img.Point(170, 205),
        img.Point(250, 200),
        img.Point(250, 226),
        img.Point(170, 231),
      ],
      color: img.ColorRgb8(210, 30, 30),
    );
    img.fillPolygon(
      image,
      vertices: [
        img.Point(355, 548),
        img.Point(442, 543),
        img.Point(442, 569),
        img.Point(355, 574),
      ],
      color: img.ColorRgb8(30, 190, 50),
    );

    final expected = CardDetector.expectedFrameForPhoto(600, 840);
    final quad = CardDetector.detect(
      image,
      expectedLeft: expected.left,
      expectedTop: expected.top,
      expectedRight: expected.right,
      expectedBottom: expected.bottom,
    );
    expect(quad, isNotNull, reason: 'card edges should be found');

    double dist(CardPoint a, img.Point b) {
      final dx = a.x - b.x;
      final dy = a.y - b.y;
      return math.sqrt(dx * dx + dy * dy);
    }

    expect(dist(quad!.topLeft, card[0]), lessThan(8));
    expect(dist(quad.topRight, card[1]), lessThan(8));
    expect(dist(quad.bottomRight, card[2]), lessThan(8));
    expect(dist(quad.bottomLeft, card[3]), lessThan(8));

    final warped = CardDetector.warpCard(image, quad, outWidth: 520);
    expect(warped, isNotNull);
    expect(warped!.width, 520);
    expect(warped.height, 728);

    var redTop = 0;
    var greenBottom = 0;
    for (var y = 0; y < warped.height; y += 2) {
      for (var x = 0; x < warped.width; x += 2) {
        final p = warped.getPixel(x, y);
        if (y < warped.height * 0.35 && p.r > 160 && p.g < 110) redTop++;
        if (y > warped.height * 0.65 && p.g > 140 && p.r < 110) greenBottom++;
      }
    }
    expect(redTop, greaterThan(150), reason: 'red marker should be in top area');
    expect(greenBottom, greaterThan(150), reason: 'green marker should be in bottom area');

    // Table background must not survive in the corners of the warped card.
    final corner = warped.getPixel(2, 2);
    expect(corner.r, greaterThan(170));
    expect(corner.g, greaterThan(170));
  });

  test('returns null when no card edges are visible', () {
    final image = img.Image(width: 400, height: 560, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(80, 80, 80));
    final quad = CardDetector.detect(
      image,
      expectedLeft: 0.2,
      expectedTop: 0.2,
      expectedRight: 0.8,
      expectedBottom: 0.75,
    );
    expect(quad, isNull);
  });
}
