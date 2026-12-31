import 'dart:math' as math;

import 'package:flutter/material.dart';

const Color _splashBg = Color(0xFF080D16);

/// The opening "Glass Aurora" screen. It sits above the app while the WebView
/// hydrates, then fades away. The RARITIO wordmark has a gentle travelling wave
/// and the three cards echo the prism card stack used in the app icon.
class GlassSplashScreen extends StatefulWidget {
  const GlassSplashScreen({super.key});

  @override
  State<GlassSplashScreen> createState() => _GlassSplashScreenState();
}

class _GlassSplashScreenState extends State<GlassSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _splashBg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = math
              .min(
                math.min(constraints.maxWidth / 360, constraints.maxHeight / 720),
                1.3,
              )
              .clamp(0.72, 1.3)
              .toDouble();

          return Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF080D16),
                      Color(0xFF0C1424),
                      Color(0xFF0A0F1B),
                    ],
                    stops: [0.0, 0.52, 1.0],
                  ),
                ),
              ),
              const Positioned.fill(
                child: CustomPaint(painter: _AuroraPainter()),
              ),
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20 * scale),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SplashCardStack(scale: scale),
                          SizedBox(height: 8 * scale),
                          _WaveWordmark(animation: _controller, scale: scale),
                          SizedBox(height: 14 * scale),
                          _SplashRule(scale: scale),
                          SizedBox(height: 14 * scale),
                          Text(
                            'Tvoja zbierka. Tvoje ceny. Tvoje karty.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: const Color(0xFFAEBDD2),
                              fontSize: 14.5 * scale,
                              height: 1.5,
                              letterSpacing: 0.2,
                            ),
                          ),
                          SizedBox(height: 50 * scale),
                          _LoadingDots(animation: _controller, scale: scale),
                          SizedBox(height: 9 * scale),
                          Text(
                            'Načítavam zbierku…',
                            style: TextStyle(
                              color: const Color(0xFF8698B0),
                              fontSize: 11.5 * scale,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SplashCardStack extends StatelessWidget {
  const _SplashCardStack({required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    final stackWidth = 220 * scale;
    final cardWidth = 136 * scale;
    final cardHeight = 190 * scale;
    final sideTop = 25 * scale;

    return SizedBox(
      width: stackWidth,
      height: 250 * scale,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: (stackWidth - cardWidth) / 2 - 33 * scale,
            top: sideTop,
            child: Transform.rotate(
              angle: -13 * math.pi / 180,
              child: _SideCard(
                width: cardWidth,
                height: cardHeight,
                borderRadius: 16 * scale,
                colors: const [
                  Color(0x3D7DD3FC),
                  Color(0x0C7DD3FC),
                ],
                borderColor: const Color(0x6B7DD3FC),
              ),
            ),
          ),
          Positioned(
            left: (stackWidth - cardWidth) / 2 + 33 * scale,
            top: sideTop,
            child: Transform.rotate(
              angle: 13 * math.pi / 180,
              child: _SideCard(
                width: cardWidth,
                height: cardHeight,
                borderRadius: 16 * scale,
                colors: const [
                  Color(0x38C084FC),
                  Color(0x0CF0ABFC),
                ],
                borderColor: const Color(0x66F0ABFC),
              ),
            ),
          ),
          Positioned(
            left: (stackWidth - cardWidth) / 2,
            top: 0,
            child: _CenterCard(
              width: cardWidth,
              height: cardHeight,
              scale: scale,
            ),
          ),
        ],
      ),
    );
  }
}

class _SideCard extends StatelessWidget {
  const _SideCard({
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.colors,
    required this.borderColor,
  });

  final double width;
  final double height;
  final double borderRadius;
  final List<Color> colors;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(color: borderColor, width: 1.2),
      ),
    );
  }
}

class _CenterCard extends StatelessWidget {
  const _CenterCard({
    required this.width,
    required this.height,
    required this.scale,
  });

  final double width;
  final double height;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final border = 2.2 * scale;
    return Container(
      width: width,
      height: height,
      padding: EdgeInsets.all(border),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18 * scale),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7DD3FC), Color(0xFFC084FC), Color(0xFFF0ABFC)],
          stops: [0.0, 0.55, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xB3070B12),
            blurRadius: 30 * scale,
            offset: Offset(0, 14 * scale),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15 * scale),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0D192B), Color(0xFF101A2B)],
          ),
        ),
        child: Container(
          margin: EdgeInsets.all(6 * scale),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10 * scale),
            border: Border.all(color: const Color(0x24FFFFFF)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFF0FAFF),
                    Color(0xFF7DD3FC),
                    Color(0xFFC084FC),
                    Color(0xFFF0ABFC),
                  ],
                  stops: [0.0, 0.38, 0.72, 1.0],
                ).createShader(bounds),
                child: Text(
                  'R',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 72 * scale,
                    fontWeight: FontWeight.w900,
                    height: 1,
                    letterSpacing: -1.5 * scale,
                  ),
                ),
              ),
              SizedBox(height: 8 * scale),
              Container(
                width: 50 * scale,
                height: 3 * scale,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF7DD3FC), Color(0xFFF0ABFC)],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "RARITIO" with each letter bobbing like a wave. The gradient is static so
/// the animation stays calm and cheap; only transforms are repainted.
class _WaveWordmark extends StatelessWidget {
  const _WaveWordmark({required this.animation, required this.scale});

  final Animation<double> animation;
  final double scale;

  @override
  Widget build(BuildContext context) {
    const letters = 'RARITIO';
    return Semantics(
      label: 'RARITIO',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final phase = animation.value * math.pi * 2;
            return SizedBox(
              height: 48 * scale,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < letters.length; i++)
                    Transform.translate(
                      offset: Offset(
                        0,
                        math.sin(phase - i * 0.62) * 3.2 * scale,
                      ),
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: i < letters.length - 1 ? 11 * scale : 0,
                        ),
                        child: Text(
                          letters[i],
                          style: TextStyle(
                            color: const Color(0xFFF4F9FF),
                            fontSize: 34 * scale,
                            fontWeight: FontWeight.w900,
                            height: 1,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SplashRule extends StatelessWidget {
  const _SplashRule({required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250 * scale,
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.transparent, Color(0x9E7DD3FC)],
                ),
              ),
            ),
          ),
          SizedBox(width: 12 * scale),
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 9 * scale,
              height: 9 * scale,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF7DD3FC), Color(0xFFF0ABFC)],
                ),
                border: Border.all(color: const Color(0xA6FFFFFF)),
              ),
            ),
          ),
          SizedBox(width: 12 * scale),
          Expanded(
            child: Container(
              height: 1,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x9E7DD3FC), Colors.transparent],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingDots extends StatelessWidget {
  const _LoadingDots({required this.animation, required this.scale});

  final Animation<double> animation;
  final double scale;

  @override
  Widget build(BuildContext context) {
    const colors = [Color(0xFF7DD3FC), Color(0xFFC084FC), Color(0xFFF0ABFC)];
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final phase = animation.value * math.pi * 2;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4 * scale),
                child: Transform.translate(
                  offset: Offset(
                    0,
                    math.sin(phase - i * 0.85) * 2.2 * scale,
                  ),
                  child: Opacity(
                    opacity: 0.32 +
                        0.68 *
                            ((math.sin(phase - i * 0.85) + 1) / 2),
                    child: Container(
                      width: 6.5 * scale,
                      height: 6.5 * scale,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors[i],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter();

  void _diamond(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - radius, center.dy)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Top-left glass facet.
    final topLeft = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.82, 0)
      ..lineTo(w * 0.60, h * 0.27)
      ..lineTo(w * 0.16, h * 0.19)
      ..close();
    canvas.drawPath(
      topLeft,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x3D7DD3FC), Color(0x057DD3FC)],
        ).createShader(Rect.fromLTWH(0, 0, w * 0.82, h * 0.27)),
    );

    // Bottom-right violet facet.
    final bottomRight = Path()
      ..moveTo(w * 0.72, h * 0.82)
      ..lineTo(w, h * 0.72)
      ..lineTo(w, h)
      ..lineTo(w * 0.22, h * 0.98)
      ..close();
    canvas.drawPath(
      bottomRight,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0x38F0ABFC), Color(0x05C084FC)],
        ).createShader(Rect.fromLTWH(w * 0.22, h * 0.72, w * 0.78, h * 0.28)),
    );

    // Fine prism outlines.
    final lightStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0x3D7DD3FC);
    final pinkStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0x4AF0ABFC);
    _diamond(canvas, Offset(w * 0.88, h * 0.16), w * 0.10, lightStroke);
    _diamond(canvas, Offset(w * 0.16, h * 0.76), w * 0.065, pinkStroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
