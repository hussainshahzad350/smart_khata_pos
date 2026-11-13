import 'package:flutter/material.dart';

import '../tokens.dart';

class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BrandMark(size: 32),
      const SizedBox(width: 10),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              text: 'Smart ',
              children: [
                TextSpan(
                  text: 'Khata',
                  style: TextStyle(color: context.khata.violet),
                ),
              ],
            ),
            style: VisualTokens.wordmark.copyWith(color: context.khata.ink),
          ),
        ),
      ),
    ],
  );
}

/// The Ledger K tile, with a matching vector for the splash lockup.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, this.splash = false});
  final double size;
  final bool splash;

  @override
  Widget build(BuildContext context) => splash
      ? CustomPaint(size: Size.square(size), painter: const _SplashK())
      : ClipRRect(
          borderRadius: BorderRadius.circular(
            size * VisualTokens.splashTileRadiusFraction,
          ),
          child: Image.asset(
            'assets/branding/ledger-mark.png',
            width: size,
            height: size,
            excludeFromSemantics: true,
          ),
        );
}

class _SplashK extends CustomPainter {
  const _SplashK();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / VisualTokens.brandArtboard;
    canvas.scale(unit);
    final paint = Paint()
      ..color = VisualTokens.splashFill
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      VisualTokens.brandStrokeStart,
      VisualTokens.brandStrokeEnd,
      paint,
    );
    canvas.drawLine(VisualTokens.brandJoint, VisualTokens.brandUpper, paint);
    canvas.drawLine(VisualTokens.brandJoint, VisualTokens.brandLower, paint);
  }

  @override
  bool shouldRepaint(_SplashK oldDelegate) => false;
}
