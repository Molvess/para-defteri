import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Low-contrast waves painted behind the home screen while a refresh runs.
class OceanSyncBackground extends StatelessWidget {
  final double progress;
  final Animation<double> motion;
  const OceanSyncBackground({
    super.key,
    required this.progress,
    required this.motion,
  });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    builder: (context, _) => CustomPaint(
      painter: _OceanPainter(progress, motion.value),
      child: const SizedBox.expand(),
    ),
  );
}

class _OceanPainter extends CustomPainter {
  final double progress;
  final double phase;
  _OceanPainter(this.progress, this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    final wave = 2 * math.pi * phase;
    for (var band = 0; band < 3; band++) {
      final baseline = size.height * (0.34 + band * 0.22);
      final amplitude = 10.0 + band * 3;
      final path = Path();
      for (var x = 0.0; x <= size.width + 8; x += 8) {
        final y =
            baseline +
            math.sin(x / size.width * 2 * math.pi + wave + band * 0.9) *
                amplitude +
            progress * 6;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final fill = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(
        fill,
        Paint()..color = const Color(0xff18b7bc).withValues(alpha: 0.018),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xff37d9d2).withValues(alpha: 0.11)
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_OceanPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.phase != phase;
}
