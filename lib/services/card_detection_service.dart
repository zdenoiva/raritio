import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class CardPoint {
  const CardPoint(this.x, this.y);

  final double x;
  final double y;
}

class CardQuad {
  const CardQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
    required this.confidence,
  });

  final CardPoint topLeft;
  final CardPoint topRight;
  final CardPoint bottomRight;
  final CardPoint bottomLeft;
  final double confidence;
}

class _EdgePoint {
  const _EdgePoint(this.t, this.pos, this.strength);

  /// Position along the edge (y for vertical edges, x for horizontal ones).
  final double t;
  final double pos;
  final double strength;
}

class _EdgeLine {
  const _EdgeLine(this.m, this.b, this.inlierRatio, this.meanStrength);

  /// pos = m * t + b (x = m*y + b for vertical lines, y = m*x + b for
  /// horizontal ones).
  final double m;
  final double b;
  final double inlierRatio;
  final double meanStrength;
}

class _GradientData {
  const _GradientData(this.gw, this.gh, this.gx, this.gy, this.sx, this.sy);

  final int gw;
  final int gh;
  final Float32List gx;
  final Float32List gy;
  final double sx;
  final double sy;
}

/// Finds the card quadrilateral around the scan frame and warps it to a
/// straight 2.5 : 3.5 card image, so both OCR bands and DINOv2 see the same
/// canonical card regardless of tilt, perspective or how much table is around.
class CardDetector {
  static const double cardAspect = 2.5 / 3.5;

  static CardQuad? detect(
    img.Image source, {
    required double expectedLeft,
    required double expectedTop,
    required double expectedRight,
    required double expectedBottom,
    bool multiChannel = true,
  }) {
    try {
      final prep = _prepareGradients(source, multiChannel: multiChannel);
      if (prep == null) return null;
      final quad = _detectQuadSmall(
        prep.gx,
        prep.gy,
        prep.gw,
        prep.gh,
        expectedLeft,
        expectedTop,
        expectedRight,
        expectedBottom,
      );
      if (quad == null) return null;
      return _scaleQuad(quad, prep.sx, prep.sy);
    } catch (_) {
      return null;
    }
  }

  /// Detects the card using several expected frames (the normal gallery
  /// prior, the on-screen scan frame and a large-card prior). This matters
  /// when a card fills more of the photo than usual: the narrow prior can
  /// latch onto the printed inner frame and cut off the collector-number
  /// strip, while the large prior finds the true outer card boundary.
  static CardQuad? detectBest(img.Image source) {
    try {
      final prep = _prepareGradients(source);
      if (prep == null) return null;
      final priors =
          <({double left, double top, double right, double bottom})>[];
      void addPrior(
        ({double left, double top, double right, double bottom}) candidate,
      ) {
        for (final existing in priors) {
          if ((existing.left - candidate.left).abs() < 0.01 &&
              (existing.top - candidate.top).abs() < 0.01 &&
              (existing.right - candidate.right).abs() < 0.01 &&
              (existing.bottom - candidate.bottom).abs() < 0.01) {
            return;
          }
        }
        priors.add(candidate);
      }

      addPrior(expectedFrameForPhoto(source.width, source.height));
      if (source.height >= source.width) {
        addPrior(largeCardFrameForPhoto(source.width, source.height));
      }

      CardQuad? best;
      var bestScore = -1.0;
      CardQuad? fallback;
      void evaluatePrior(
        ({double left, double top, double right, double bottom}) prior,
      ) {
        final quad = _detectQuadSmall(
          prep.gx,
          prep.gy,
          prep.gw,
          prep.gh,
          prior.left,
          prior.top,
          prior.right,
          prior.bottom,
        );
        if (quad == null) return;
        fallback ??= quad;
        final quality = _quadQuality(quad, prep.gx, prep.gy, prep.gw, prep.gh);
        if (!quality.valid) return;
        if (quality.score > bestScore) {
          bestScore = quality.score;
          best = quad;
        }
      }

      for (final prior in priors) {
        evaluatePrior(prior);
      }
      // The on-screen scan frame is only a fallback: trying it on every photo
      // adds another RANSAC pass without improving the usual gallery shots.
      if (best == null) {
        final standard = standardFrameForPhoto(source.width, source.height);
        final duplicate = priors.any(
          (p) =>
              (p.left - standard.left).abs() < 0.01 &&
              (p.top - standard.top).abs() < 0.01 &&
              (p.right - standard.right).abs() < 0.01 &&
              (p.bottom - standard.bottom).abs() < 0.01,
        );
        if (!duplicate) evaluatePrior(standard);
      }
      final chosen = best ?? fallback;
      if (chosen == null) return null;
      return _scaleQuad(chosen, prep.sx, prep.sy);
    } catch (_) {
      return null;
    }
  }

  static _GradientData? _prepareGradients(
    img.Image source, {
    bool multiChannel = true,
  }) {
    final ow = source.width;
    final oh = source.height;
    if (ow < 40 || oh < 40) return null;
    const maxSide = 720.0;
    final scale = math.min(1.0, maxSide / math.max(ow, oh));
    final gw = math.max(32, (ow * scale).round());
    final gh = math.max(32, (oh * scale).round());
    final small = (gw == ow && gh == oh)
        ? source
        : img.copyResize(
            source,
            width: gw,
            height: gh,
            interpolation: img.Interpolation.average,
          );

    final color = _blurredColor(small, gw, gh);
    final gx = Float32List(gw * gh);
    final gy = Float32List(gw * gh);
    if (multiChannel) {
      // Still-photo detector: RGB gradient + opponent chroma (R-G, B-Y)
      // helps silver/gray borders on light tables.
      for (var y = 1; y < gh - 1; y++) {
        final row = y * gw;
        for (var x = 1; x < gw - 1; x++) {
          final idx = row + x;
          final i = idx * 3;
          final dxr = color[i + 3] - color[i - 3];
          final dxg = color[i + 4] - color[i - 2];
          final dxb = color[i + 5] - color[i - 1];
          final dxRgb = math.max(dxr.abs(), math.max(dxg.abs(), dxb.abs()));
          final dxChroma = math.max(
            (dxr - dxg).abs(),
            (dxb - 0.5 * (dxr + dxg)).abs(),
          );
          gx[idx] = math.max(dxRgb, 0.85 * dxChroma);

          final j = (idx + gw) * 3;
          final k = (idx - gw) * 3;
          final dyr = color[j] - color[k];
          final dyg = color[j + 1] - color[k + 1];
          final dyb = color[j + 2] - color[k + 2];
          final dyRgb = math.max(dyr.abs(), math.max(dyg.abs(), dyb.abs()));
          final dyChroma = math.max(
            (dyr - dyg).abs(),
            (dyb - 0.5 * (dyr + dyg)).abs(),
          );
          gy[idx] = math.max(dyRgb, 0.85 * dyChroma);
        }
      }
    } else {
      // Live preview frames run the cheaper RGB-only gradient; the still
      // capture that follows uses the enhanced detector. This keeps live
      // detection snappy while OCR still gets the padded outer card.
      for (var y = 1; y < gh - 1; y++) {
        final row = y * gw;
        for (var x = 1; x < gw - 1; x++) {
          final idx = row + x;
          final i = idx * 3;
          final dxr = color[i + 3] - color[i - 3];
          final dxg = color[i + 4] - color[i - 2];
          final dxb = color[i + 5] - color[i - 1];
          gx[idx] = math.max(dxr.abs(), math.max(dxg.abs(), dxb.abs()));
          final j = (idx + gw) * 3;
          final k = (idx - gw) * 3;
          final dyr = color[j] - color[k];
          final dyg = color[j + 1] - color[k + 1];
          final dyb = color[j + 2] - color[k + 2];
          gy[idx] = math.max(dyr.abs(), math.max(dyg.abs(), dyb.abs()));
        }
      }
    }
    return _GradientData(gw, gh, gx, gy, ow / gw, oh / gh);
  }

  static CardQuad? _detectQuadSmall(
    Float32List gx,
    Float32List gy,
    int gw,
    int gh,
    double expectedLeft,
    double expectedTop,
    double expectedRight,
    double expectedBottom,
  ) {
    final ex0 = expectedLeft.clamp(0.0, 1.0) * gw;
    final ey0 = expectedTop.clamp(0.0, 1.0) * gh;
    final ex1 = expectedRight.clamp(0.0, 1.0) * gw;
    final ey1 = expectedBottom.clamp(0.0, 1.0) * gh;
    final rectW = ex1 - ex0;
    final rectH = ey1 - ey0;
    if (rectW < 16 || rectH < 16) return null;

    final xHalf = math.max(0.055 * gw, 0.13 * rectW);
    final yHalf = math.max(0.045 * gh, 0.11 * rectH);
    final tol = math.max(1.7, gw * 0.0048);

    final yStart = ey0 + 0.14 * rectH;
    final yEnd = ey1 - 0.14 * rectH;
    final xStart = ex0 + 0.14 * rectW;
    final xEnd = ex1 - 0.14 * rectW;

    final leftPts = _verticalEdgePoints(gx, gw, gh, ex0, xHalf, yStart, yEnd);
    final rightPts = _verticalEdgePoints(gx, gw, gh, ex1, xHalf, yStart, yEnd);
    final topPts = _horizontalEdgePoints(gy, gw, gh, ey0, yHalf, xStart, xEnd);
    final bottomPts = _horizontalEdgePoints(
      gy,
      gw,
      gh,
      ey1,
      yHalf,
      xStart,
      xEnd,
    );

    final left = _fitLine(
      leftPts,
      yStart,
      yEnd,
      ex0,
      xHalf,
      tol,
      0.42,
      outerSign: -1,
    );
    final right = _fitLine(
      rightPts,
      yStart,
      yEnd,
      ex1,
      xHalf,
      tol,
      0.42,
      outerSign: 1,
    );
    final top = _fitLine(
      topPts,
      xStart,
      xEnd,
      ey0,
      yHalf,
      tol,
      0.42,
      outerSign: -1,
    );
    final bottom = _fitLine(
      bottomPts,
      xStart,
      xEnd,
      ey1,
      yHalf,
      tol,
      0.42,
      outerSign: 1,
    );
    if (left == null || right == null || top == null || bottom == null) {
      return null;
    }

    final tl = _intersect(left, top);
    final tr = _intersect(right, top);
    final br = _intersect(right, bottom);
    final bl = _intersect(left, bottom);
    if (tl == null || tr == null || br == null || bl == null) return null;

    final quad = CardQuad(
      topLeft: CardPoint(tl.$1, tl.$2),
      topRight: CardPoint(tr.$1, tr.$2),
      bottomRight: CardPoint(br.$1, br.$2),
      bottomLeft: CardPoint(bl.$1, bl.$2),
      confidence: math.min(
        math.min(left.inlierRatio, right.inlierRatio),
        math.min(top.inlierRatio, bottom.inlierRatio),
      ),
    );
    if (!_validQuad(quad, gw, gh, ex0, ey0, ex1, ey1, rectW, rectH)) {
      return null;
    }
    return quad;
  }

  static CardQuad _scaleQuad(CardQuad quad, double sx, double sy) {
    return CardQuad(
      topLeft: CardPoint(quad.topLeft.x * sx, quad.topLeft.y * sy),
      topRight: CardPoint(quad.topRight.x * sx, quad.topRight.y * sy),
      bottomRight: CardPoint(quad.bottomRight.x * sx, quad.bottomRight.y * sy),
      bottomLeft: CardPoint(quad.bottomLeft.x * sx, quad.bottomLeft.y * sy),
      confidence: quad.confidence,
    );
  }

  static ({bool valid, double score}) _quadQuality(
    CardQuad quad,
    Float32List gx,
    Float32List gy,
    int gw,
    int gh,
  ) {
    ({double mean, double support}) sideScore(
      CardPoint a,
      CardPoint b,
      bool vertical,
    ) {
      const samples = 32;
      var sum = 0.0;
      var strong = 0;
      for (var i = 0; i < samples; i++) {
        final t = 0.15 + 0.7 * i / (samples - 1);
        final px = (a.x + (b.x - a.x) * t).round().clamp(2, gw - 3);
        final py = (a.y + (b.y - a.y) * t).round().clamp(2, gh - 3);
        final idx = py * gw + px;
        final value = vertical
            ? gx[idx] + 0.35 * (gx[idx - gw].abs() + gx[idx + gw].abs())
            : gy[idx] + 0.35 * (gy[idx - 1].abs() + gy[idx + 1].abs());
        sum += value;
        if (value > 12) strong++;
      }
      return (mean: sum / samples, support: strong / samples);
    }

    final tl = quad.topLeft;
    final tr = quad.topRight;
    final br = quad.bottomRight;
    final bl = quad.bottomLeft;
    final sides = [
      sideScore(tl, tr, false),
      sideScore(bl, br, false),
      sideScore(tl, bl, true),
      sideScore(tr, br, true),
    ];
    final minSupport = sides.map((s) => s.support).reduce(math.min);
    final minMean = sides.map((s) => s.mean).reduce(math.min);
    final avgMean =
        sides.map((s) => s.mean).reduce((a, b) => a + b) / sides.length;
    final avgW = ((tl.x - tr.x).abs() + (bl.x - br.x).abs()) / 2;
    final avgH = ((tl.y - bl.y).abs() + (tr.y - br.y).abs()) / 2;
    if (avgH <= 0) return (valid: false, score: 0);
    final aspect = avgW / avgH;
    final aspectOk = aspect >= 0.58 && aspect <= 0.84;
    final valid = minSupport >= 0.85 && minMean >= 34 && aspectOk;
    final area = (avgW * avgH) / (gw * gh);
    final score = area * (0.5 + 0.5 * (avgMean / 120).clamp(0.0, 1.0));
    return (valid: valid, score: score);
  }

  /// A large-card prior for photos where the card fills most of the frame
  /// (close-up gallery shots). The normal wide prior assumes about 78 % of
  /// the photo width; a close-up card is closer to 90-93 %.
  static ({double left, double top, double right, double bottom})
  largeCardFrameForPhoto(int width, int height) {
    final aspect = width / height;
    const widthFraction = 0.93;
    const centerY = 0.50;
    final heightFraction = (widthFraction * aspect / cardAspect).clamp(
      0.42,
      0.92,
    );
    final left = (0.5 - widthFraction / 2).clamp(0.0, 0.9);
    final right = (0.5 + widthFraction / 2).clamp(0.1, 1.0);
    final top = (centerY - heightFraction / 2).clamp(0.0, 0.9);
    final bottom = (centerY + heightFraction / 2).clamp(0.1, 1.0);
    return (left: left, top: top, right: right, bottom: bottom);
  }

  /// Expands the detected card quad slightly outward before OCR.
  ///
  /// On silver-border cards lying on a light table the outer top border has
  /// almost no gradient, so the detector often locks onto the inner artwork
  /// frame and cuts off the whole title/HP row. Padding the quad by ~13 % of
  /// its height above and a little on the sides keeps the full card in the
  /// warped image. Extra table margin is harmless for OCR and for the bottom
  /// collector strip.
  static CardQuad padQuad(
    CardQuad quad, {
    double top = 0.13,
    double side = 0.025,
    double bottom = 0.03,
  }) {
    CardPoint add(CardPoint p, CardPoint dx, CardPoint dy) =>
        CardPoint(p.x + dx.x + dy.x, p.y + dx.y + dy.y);
    CardPoint mul(CardPoint v, double k) => CardPoint(v.x * k, v.y * k);
    CardPoint sub(CardPoint a, CardPoint b) => CardPoint(a.x - b.x, a.y - b.y);

    final tl = quad.topLeft;
    final tr = quad.topRight;
    final br = quad.bottomRight;
    final bl = quad.bottomLeft;
    final topEdge = sub(tr, tl);
    final bottomEdge = sub(br, bl);
    final leftEdge = sub(bl, tl);
    final rightEdge = sub(br, tr);
    final newTl = add(tl, mul(leftEdge, -top), mul(topEdge, -side));
    final newTr = add(tr, mul(rightEdge, -top), mul(topEdge, side));
    final newBr = add(br, mul(rightEdge, bottom), mul(bottomEdge, side));
    final newBl = add(bl, mul(leftEdge, bottom), mul(bottomEdge, -side));
    return CardQuad(
      topLeft: newTl,
      topRight: newTr,
      bottomRight: newBr,
      bottomLeft: newBl,
      confidence: quad.confidence,
    );
  }

  /// [warpCard] with OCR-safe outer padding (see [padQuad]).
  static img.Image? warpCardPadded(
    img.Image source,
    CardQuad quad, {
    int outWidth = 840,
    double top = 0.13,
    double side = 0.025,
    double bottom = 0.03,
  }) {
    return warpCard(
      source,
      padQuad(quad, top: top, side: side, bottom: bottom),
      outWidth: outWidth,
    );
  }

  /// Warps the quadrilateral to a canonical upright card image.
  static img.Image? warpCard(
    img.Image source,
    CardQuad quad, {
    int outWidth = 520,
  }) {
    try {
      final outHeight = (outWidth / cardAspect).round();
      final dstCorners = <CardPoint>[
        const CardPoint(0, 0),
        CardPoint(outWidth - 1.0, 0),
        CardPoint(outWidth - 1.0, outHeight - 1.0),
        CardPoint(0, outHeight - 1.0),
      ];
      final srcCorners = <CardPoint>[
        quad.topLeft,
        quad.topRight,
        quad.bottomRight,
        quad.bottomLeft,
      ];
      final h = _homography(dstCorners, srcCorners);
      if (h == null) return null;

      final sw = source.width;
      final sh = source.height;
      final rgba = source.getBytes(order: img.ChannelOrder.rgba);
      final out = Uint8List(outWidth * outHeight * 3);
      final h0 = h[0], h1 = h[1], h2 = h[2];
      final h3 = h[3], h4 = h[4], h5 = h[5];
      final h6 = h[6], h7 = h[7];
      const maxX = 0.0;
      const maxY = 0.0;
      final maxU = sw - 1.0;
      final maxV = sh - 1.0;
      var o = 0;
      for (var y = 0; y < outHeight; y++) {
        final hy0 = h1 * y + h2;
        final hy3 = h4 * y + h5;
        final hy6 = h7 * y + 1.0;
        for (var x = 0; x < outWidth; x++) {
          final den = h6 * x + hy6;
          if (den.abs() >= 1e-9) {
            final inv = 1.0 / den;
            final u = (h0 * x + hy0) * inv;
            final v = (h3 * x + hy3) * inv;
            final cu = u < maxX ? maxX : (u > maxU ? maxU : u);
            final cv = v < maxY ? maxY : (v > maxV ? maxV : v);
            final x0 = cu.floor();
            final y0 = cv.floor();
            final x1 = x0 + 1 < sw ? x0 + 1 : sw - 1;
            final y1 = y0 + 1 < sh ? y0 + 1 : sh - 1;
            final fx = cu - x0;
            final fy = cv - y0;
            final i00 = (y0 * sw + x0) * 4;
            final i10 = (y0 * sw + x1) * 4;
            final i01 = (y1 * sw + x0) * 4;
            final i11 = (y1 * sw + x1) * 4;
            final w00 = (1 - fx) * (1 - fy);
            final w10 = fx * (1 - fy);
            final w01 = (1 - fx) * fy;
            final w11 = fx * fy;
            final r =
                rgba[i00] * w00 +
                rgba[i10] * w10 +
                rgba[i01] * w01 +
                rgba[i11] * w11;
            final g =
                rgba[i00 + 1] * w00 +
                rgba[i10 + 1] * w10 +
                rgba[i01 + 1] * w01 +
                rgba[i11 + 1] * w11;
            final b =
                rgba[i00 + 2] * w00 +
                rgba[i10 + 2] * w10 +
                rgba[i01 + 2] * w01 +
                rgba[i11 + 2] * w11;
            out[o] = r.round().clamp(0, 255);
            out[o + 1] = g.round().clamp(0, 255);
            out[o + 2] = b.round().clamp(0, 255);
          }
          o += 3;
        }
      }
      return img.Image.fromBytes(
        width: outWidth,
        height: outHeight,
        bytes: out.buffer,
        order: img.ChannelOrder.rgb,
        numChannels: 3,
      );
    } catch (_) {
      return null;
    }
  }

  /// Expected card region inside a camera photo.
  ///
  /// For 16:9-ish photos (the usual camera mode and screenshots) cards in the
  /// gallery/camera usually fill about 78 % of the photo width. Other aspects
  /// (4:3 etc.) use the on-screen scan frame mapped to the photo.
  static ({double left, double top, double right, double bottom})
  expectedFrameForPhoto(int width, int height) {
    final aspect = width / height;
    if (aspect <= 0.62) {
      const widthFraction = 0.78;
      const centerY = 0.47;
      final heightFraction = (widthFraction * aspect / cardAspect).clamp(
        0.42,
        0.82,
      );
      final left = (0.5 - widthFraction / 2).clamp(0.0, 0.9);
      final right = (0.5 + widthFraction / 2).clamp(0.1, 1.0);
      final top = (centerY - heightFraction / 2).clamp(0.0, 0.9);
      final bottom = (centerY + heightFraction / 2).clamp(0.1, 1.0);
      return (left: left, top: top, right: right, bottom: bottom);
    }
    return standardFrameForPhoto(width, height);
  }

  /// The scan frame of the app's own camera mapped to the photo.
  static ({double left, double top, double right, double bottom})
  standardFrameForPhoto(int width, int height) {
    final aspect = width / height;
    final heightFraction = (1.1454 * 0.46).clamp(0.48, 0.62);
    var widthFraction = heightFraction * cardAspect / aspect;
    widthFraction = widthFraction.clamp(0.28, 0.92);
    final left = (0.5 - widthFraction / 2).clamp(0.0, 0.9);
    final right = (0.5 + widthFraction / 2).clamp(0.1, 1.0);
    final top = (0.46 - heightFraction / 2).clamp(0.0, 0.9);
    final bottom = (0.46 + heightFraction / 2).clamp(0.1, 1.0);
    return (left: left, top: top, right: right, bottom: bottom);
  }

  static Float32List _blurredColor(img.Image image, int w, int h) {
    final rgba = image.getBytes(order: img.ChannelOrder.rgba);
    final rgb = Float32List(w * h * 3);
    for (var i = 0, p = 0, q = 0; i < w * h; i++, p += 4, q += 3) {
      rgb[q] = rgba[p].toDouble();
      rgb[q + 1] = rgba[p + 1].toDouble();
      rgb[q + 2] = rgba[p + 2].toDouble();
    }
    final blur = Float32List(w * h * 3);
    for (var y = 1; y < h - 1; y++) {
      final row = y * w;
      for (var x = 1; x < w - 1; x++) {
        final idx = row + x;
        var sr = 0.0;
        var sg = 0.0;
        var sb = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          final base = (idx + dy * w) * 3;
          for (var dx = -1; dx <= 1; dx++) {
            final j = base + dx * 3;
            sr += rgb[j];
            sg += rgb[j + 1];
            sb += rgb[j + 2];
          }
        }
        final out = idx * 3;
        blur[out] = sr / 9.0;
        blur[out + 1] = sg / 9.0;
        blur[out + 2] = sb / 9.0;
      }
    }
    return blur;
  }

  static List<_EdgePoint> _verticalEdgePoints(
    Float32List gx,
    int gw,
    int gh,
    double xCenter,
    double half,
    double yStart,
    double yEnd,
  ) {
    final xMin = (xCenter - half).floor().clamp(2, gw - 3);
    final xMax = (xCenter + half).ceil().clamp(2, gw - 3);
    final yFrom = yStart.round().clamp(2, gh - 3);
    final yTo = yEnd.round().clamp(2, gh - 3);
    final points = <_EdgePoint>[];
    final width = xMax - xMin + 1;
    final vals = Float32List(width);
    for (var y = yFrom; y <= yTo; y++) {
      final row = y * gw;
      for (var x = xMin; x <= xMax; x++) {
        final idx = row + x;
        vals[x - xMin] =
            gx[idx].abs() + 0.35 * (gx[idx - gw].abs() + gx[idx + gw].abs());
      }
      // Keep the strongest few peaks per scanline: a printed border or art
      // edge must not hide the real card edge.
      for (var k = 0; k < 6; k++) {
        var best = -1.0;
        var bestI = -1;
        for (var i = 0; i < width; i++) {
          if (vals[i] > best) {
            best = vals[i];
            bestI = i;
          }
        }
        if (bestI < 0 || best < 4.0) break;
        points.add(_EdgePoint(y.toDouble(), (xMin + bestI).toDouble(), best));
        final from = math.max(0, bestI - 3);
        final to = math.min(width - 1, bestI + 3);
        for (var i = from; i <= to; i++) {
          vals[i] = -1;
        }
      }
    }
    return points;
  }

  static List<_EdgePoint> _horizontalEdgePoints(
    Float32List gy,
    int gw,
    int gh,
    double yCenter,
    double half,
    double xStart,
    double xEnd,
  ) {
    final yMin = (yCenter - half).floor().clamp(2, gh - 3);
    final yMax = (yCenter + half).ceil().clamp(2, gh - 3);
    final xFrom = xStart.round().clamp(2, gw - 3);
    final xTo = xEnd.round().clamp(2, gw - 3);
    final points = <_EdgePoint>[];
    final height = yMax - yMin + 1;
    final vals = Float32List(height);
    for (var x = xFrom; x <= xTo; x++) {
      for (var y = yMin; y <= yMax; y++) {
        final idx = y * gw + x;
        vals[y - yMin] =
            gy[idx].abs() + 0.35 * (gy[idx - 1].abs() + gy[idx + 1].abs());
      }
      for (var k = 0; k < 6; k++) {
        var best = -1.0;
        var bestI = -1;
        for (var i = 0; i < height; i++) {
          if (vals[i] > best) {
            best = vals[i];
            bestI = i;
          }
        }
        if (bestI < 0 || best < 4.0) break;
        points.add(_EdgePoint(x.toDouble(), (yMin + bestI).toDouble(), best));
        final from = math.max(0, bestI - 3);
        final to = math.min(height - 1, bestI + 3);
        for (var i = from; i <= to; i++) {
          vals[i] = -1;
        }
      }
    }
    return points;
  }

  static _EdgeLine? _fitLine(
    List<_EdgePoint> points,
    double tMin,
    double tMax,
    double centerPos,
    double halfSearch,
    double tolerance,
    double maxSlope, {
    double outerSign = 0,
  }) {
    if (points.length < 8) return null;
    final random = math.Random(1337);
    final minDt = math.max(2.0, 0.12 * (tMax - tMin));
    final midT = (tMin + tMax) / 2;
    var bestScore = 0.0;
    var bestCount = 0;
    var bestM = 0.0;
    var bestB = 0.0;
    final near = points
        .where((p) => (p.pos - centerPos).abs() <= halfSearch * 0.7)
        .toList();
    void samplePairs(List<_EdgePoint> pool, int rounds) {
      if (pool.length < 4) return;
      for (var iter = 0; iter < rounds; iter++) {
        final a = pool[random.nextInt(pool.length)];
        final b = pool[random.nextInt(pool.length)];
        final dt = b.t - a.t;
        if (dt.abs() < minDt) continue;
        final m = (b.pos - a.pos) / dt;
        if (m.abs() > maxSlope) continue;
        final bb = a.pos - m * a.t;
        var count = 0;
        for (final p in points) {
          if ((p.pos - (m * p.t + bb)).abs() <= tolerance) count++;
        }
        if (count == 0) continue;
        // Prefer the line near the expected frame edge when two edges (for
        // example a card border and a printed stripe) get similar support.
        final distance =
            (m * midT + bb - centerPos).abs() / math.max(halfSearch, 1.0);
        final midPos = m * midT + bb;
        final outOffset = (midPos - centerPos) * outerSign;
        final outerBonus = outerSign != 0 && outOffset > 0
            ? 0.07 * math.min(1.0, outOffset / math.max(halfSearch, 1.0))
            : 0.0;
        final score =
            count * (1.0 - 0.35 * math.min(1.0, distance) + outerBonus);
        if (score > bestScore) {
          bestScore = score;
          bestCount = count;
          bestM = m;
          bestB = bb;
        }
      }
    }

    // Most card edges lie close to the expected frame, so try pairs from the
    // near band first, then a wider pass for cards shifted/held smaller.
    samplePairs(near, 120);
    samplePairs(points, 180);
    if (bestCount < math.max(8, (points.length * 0.08).ceil())) {
      return null;
    }

    var n = 0;
    var sumT = 0.0;
    var sumTT = 0.0;
    var sumP = 0.0;
    var sumTP = 0.0;
    var sumStrength = 0.0;
    var minT = double.infinity;
    var maxT = -double.infinity;
    for (final p in points) {
      if ((p.pos - (bestM * p.t + bestB)).abs() <= tolerance) {
        n++;
        sumT += p.t;
        sumTT += p.t * p.t;
        sumP += p.pos;
        sumTP += p.t * p.pos;
        sumStrength += p.strength;
        if (p.t < minT) minT = p.t;
        if (p.t > maxT) maxT = p.t;
      }
    }
    if (n < 8) return null;
    final denom = n * sumTT - sumT * sumT;
    if (denom.abs() < 1e-6) return null;
    final m = (n * sumTP - sumT * sumP) / denom;
    final b = (sumP - m * sumT) / n;
    if (m.abs() > maxSlope) return null;
    if (maxT - minT < 0.32 * (tMax - tMin)) return null;
    final mid = (tMin + tMax) / 2;
    if ((m * mid + b - centerPos).abs() > halfSearch * 1.15) return null;
    return _EdgeLine(m, b, n / points.length, sumStrength / n);
  }

  static (double, double)? _intersect(
    _EdgeLine vertical,
    _EdgeLine horizontal,
  ) {
    final den = 1.0 - vertical.m * horizontal.m;
    if (den.abs() < 0.15) return null;
    final x = (vertical.m * horizontal.b + vertical.b) / den;
    final y = horizontal.m * x + horizontal.b;
    return (x, y);
  }

  static bool _validQuad(
    CardQuad q,
    int gw,
    int gh,
    double ex0,
    double ey0,
    double ex1,
    double ey1,
    double rectW,
    double rectH,
  ) {
    final tl = q.topLeft;
    final tr = q.topRight;
    final br = q.bottomRight;
    final bl = q.bottomLeft;
    const margin = 0.05;
    for (final p in [tl, tr, br, bl]) {
      if (p.x < -margin * gw || p.x > (1 + margin) * gw) return false;
      if (p.y < -margin * gh || p.y > (1 + margin) * gh) return false;
    }
    final xt = 0.16 * gw;
    final yt = 0.15 * gh;
    if ((tl.x - ex0).abs() > xt || (tl.y - ey0).abs() > yt) return false;
    if ((tr.x - ex1).abs() > xt || (tr.y - ey0).abs() > yt) return false;
    if ((br.x - ex1).abs() > xt || (br.y - ey1).abs() > yt) return false;
    if ((bl.x - ex0).abs() > xt || (bl.y - ey1).abs() > yt) return false;

    double cross(CardPoint a, CardPoint b, CardPoint c) =>
        (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
    final c1 = cross(tl, tr, br);
    final c2 = cross(tr, br, bl);
    final c3 = cross(br, bl, tl);
    final c4 = cross(bl, tl, tr);
    if (!(c1 > 20 && c2 > 20 && c3 > 20 && c4 > 20)) return false;

    double dist(CardPoint a, CardPoint b) {
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      return math.sqrt(dx * dx + dy * dy);
    }

    final avgW = (dist(tl, tr) + dist(bl, br)) / 2;
    final avgH = (dist(tl, bl) + dist(tr, br)) / 2;
    if (avgW < rectW * 0.45 || avgW > rectW * 1.55) return false;
    if (avgH < rectH * 0.45 || avgH > rectH * 1.55) return false;
    final aspect = avgW / avgH;
    if (aspect < 0.5 || aspect > 0.95) return false;
    return true;
  }

  static List<double>? _homography(List<CardPoint> dst, List<CardPoint> src) {
    final a = List<List<double>>.generate(
      8,
      (_) => List<double>.filled(9, 0.0),
    );
    for (var i = 0; i < 4; i++) {
      final x = dst[i].x;
      final y = dst[i].y;
      final u = src[i].x;
      final v = src[i].y;
      final r0 = a[2 * i];
      final r1 = a[2 * i + 1];
      r0[0] = x;
      r0[1] = y;
      r0[2] = 1;
      r0[6] = -x * u;
      r0[7] = -y * u;
      r0[8] = u;
      r1[3] = x;
      r1[4] = y;
      r1[5] = 1;
      r1[6] = -x * v;
      r1[7] = -y * v;
      r1[8] = v;
    }
    for (var col = 0; col < 8; col++) {
      var pivot = col;
      var best = a[col][col].abs();
      for (var row = col + 1; row < 8; row++) {
        final v = a[row][col].abs();
        if (v > best) {
          best = v;
          pivot = row;
        }
      }
      if (best < 1e-10) return null;
      if (pivot != col) {
        final tmp = a[col];
        a[col] = a[pivot];
        a[pivot] = tmp;
      }
      final div = a[col][col];
      for (var k = col; k < 9; k++) {
        a[col][k] /= div;
      }
      for (var row = 0; row < 8; row++) {
        if (row == col) continue;
        final factor = a[row][col];
        if (factor == 0) continue;
        for (var k = col; k < 9; k++) {
          a[row][k] -= factor * a[col][k];
        }
      }
    }
    final h = List<double>.generate(8, (i) => a[i][8]);
    return h;
  }
}
