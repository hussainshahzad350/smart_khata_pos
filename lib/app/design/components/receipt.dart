import 'package:flutter/material.dart';

import '../tokens.dart';

class ReceiptRule extends StatelessWidget {
  const ReceiptRule({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: VisualTokens.receiptRule,
    child: CustomPaint(painter: _ReceiptRulePainter(context.khata.divider)),
  );
}

class _ReceiptRulePainter extends CustomPainter {
  const _ReceiptRulePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (
      var x = 0.0;
      x < size.width;
      x += VisualTokens.receiptDash + VisualTokens.receiptDashGap
    ) {
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          0,
          (size.width - x).clamp(0, VisualTokens.receiptDash),
          size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ReceiptRulePainter oldDelegate) =>
      oldDelegate.color != color;
}
