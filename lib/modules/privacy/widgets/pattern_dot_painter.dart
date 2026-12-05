import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class PatternDotPainter extends CustomPainter {
  PatternDotPainter({
    required this.selectedDots,
    required this.dotCenters,
    required this.currentTouchPoint,
    required this.isError,
    required this.colorScheme,
  });

  final List<int> selectedDots;
  final Map<int, Offset> dotCenters;
  final Offset? currentTouchPoint;
  final bool isError;
  final ColorScheme colorScheme;

  @override
  void paint(Canvas canvas, Size size) {
    final activeColor = isError ? colorScheme.error : colorScheme.primary;
    final idleColor = colorScheme.outlineVariant;
    final radius = size.shortestSide * 0.032;

    final linePaint = Paint()
      ..color = activeColor.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.012
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (var index = 1; index < selectedDots.length; index++) {
      canvas.drawLine(
        dotCenters[selectedDots[index - 1]]!,
        dotCenters[selectedDots[index]]!,
        linePaint,
      );
    }

    final currentPoint = currentTouchPoint;
    if (currentPoint != null && selectedDots.isNotEmpty) {
      canvas.drawLine(
        dotCenters[selectedDots.last]!,
        currentPoint,
        linePaint,
      );
    }

    for (final entry in dotCenters.entries) {
      final selected = selectedDots.contains(entry.key);
      final dotPaint = Paint()
        ..color = selected ? activeColor : colorScheme.surfaceContainerHighest
        ..style = PaintingStyle.fill;
      final borderPaint = Paint()
        ..color = selected ? activeColor : idleColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.006;

      if (selected) {
        canvas.drawCircle(
          entry.value,
          radius * 2.2,
          Paint()..color = activeColor.withValues(alpha: 0.12),
        );
      }
      canvas
        ..drawCircle(entry.value, radius, dotPaint)
        ..drawCircle(entry.value, radius, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant PatternDotPainter oldDelegate) {
    return !listEquals(oldDelegate.selectedDots, selectedDots) ||
        oldDelegate.currentTouchPoint != currentTouchPoint ||
        oldDelegate.isError != isError ||
        oldDelegate.dotCenters != dotCenters ||
        oldDelegate.colorScheme != colorScheme;
  }
}
