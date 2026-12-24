import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Horizontal slider without [OverlayPortal]-backed value indicators.
///
/// Flutter 3.44.1 serializes an orphan semantics node when Material [Slider]
/// is inside a pushed route whose entrance opacity starts at zero. On Windows
/// that makes the accessibility bridge reject the update and then reject every
/// later update as well. This implementation keeps the slider interaction and
/// semantics contract without creating a portal in the route overlay.
class StableSlider extends StatelessWidget {
  const StableSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.inactiveColor,
    this.onChanged,
    this.divisions,
    this.trackHeight = 4,
    this.thumbRadius = 8,
    this.horizontalInset = 8,
    this.semanticLabel,
    this.valueFormatter,
  });

  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double>? onChanged;
  final int? divisions;
  final double trackHeight;
  final double thumbRadius;
  final double horizontalInset;
  final String? semanticLabel;
  final String Function(double value)? valueFormatter;

  double get _normalized {
    if (!max.isFinite || max <= min) return 0;
    return ((value.clamp(min, max) - min) / (max - min)).toDouble();
  }

  double _snap(double raw) {
    final count = divisions;
    if (count == null || count <= 0) return raw;
    final step = (max - min) / count;
    return (min + ((raw - min) / step).round() * step)
        .clamp(min, max)
        .toDouble();
  }

  double _stepBy(int direction) {
    final count = divisions;
    final step = count != null && count > 0
        ? (max - min) / count
        : (max - min) / 20;
    return (value + step * direction).clamp(min, max).toDouble();
  }

  String _format(double number) {
    final formatter = valueFormatter;
    if (formatter != null) return formatter(number);
    if (divisions != null) return number.round().toString();
    return number.toStringAsFixed(1);
  }

  void _updateFromX(double x, double width) {
    final callback = onChanged;
    if (callback == null) return;
    final usableWidth = math.max(1.0, width - horizontalInset * 2);
    final normalized = ((x - horizontalInset) / usableWidth).clamp(0.0, 1.0);
    callback(_snap(min + (max - min) * normalized));
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final formatter = valueFormatter ?? _format;
    final increased = _stepBy(1);
    final decreased = _stepBy(-1);
    final normalized = _normalized;

    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: semanticLabel,
      value: formatter(value.clamp(min, max).toDouble()),
      increasedValue: formatter(increased),
      decreasedValue: formatter(decreased),
      onIncrease: enabled ? () => onChanged!(increased) : null,
      onDecrease: enabled ? () => onChanged!(decreased) : null,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return FocusableActionDetector(
              enabled: enabled,
              mouseCursor: enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              shortcuts: enabled
                  ? const <ShortcutActivator, Intent>{
                      SingleActivator(LogicalKeyboardKey.arrowRight):
                          _AdjustSliderIntent(1),
                      SingleActivator(LogicalKeyboardKey.arrowUp):
                          _AdjustSliderIntent(1),
                      SingleActivator(LogicalKeyboardKey.arrowLeft):
                          _AdjustSliderIntent(-1),
                      SingleActivator(LogicalKeyboardKey.arrowDown):
                          _AdjustSliderIntent(-1),
                    }
                  : null,
              actions: enabled
                  ? <Type, Action<Intent>>{
                      _AdjustSliderIntent: CallbackAction<_AdjustSliderIntent>(
                        onInvoke: (intent) {
                          onChanged!(_stepBy(intent.direction));
                          return null;
                        },
                      ),
                    }
                  : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: enabled
                    ? (details) => _updateFromX(details.localPosition.dx, width)
                    : null,
                onHorizontalDragStart: enabled
                    ? (details) => _updateFromX(details.localPosition.dx, width)
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (details) => _updateFromX(details.localPosition.dx, width)
                    : null,
                child: SizedBox(
                  width: width,
                  height: math.max(32, thumbRadius * 2 + 8),
                  child: CustomPaint(
                    painter: _StableSliderPainter(
                      normalized: normalized,
                      activeColor: enabled
                          ? activeColor
                          : inactiveColor.withValues(alpha: 0.45),
                      inactiveColor: inactiveColor,
                      trackHeight: trackHeight,
                      thumbRadius: thumbRadius,
                      horizontalInset: horizontalInset,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AdjustSliderIntent extends Intent {
  const _AdjustSliderIntent(this.direction);

  final int direction;
}

class _StableSliderPainter extends CustomPainter {
  const _StableSliderPainter({
    required this.normalized,
    required this.activeColor,
    required this.inactiveColor,
    required this.trackHeight,
    required this.thumbRadius,
    required this.horizontalInset,
  });

  final double normalized;
  final Color activeColor;
  final Color inactiveColor;
  final double trackHeight;
  final double thumbRadius;
  final double horizontalInset;

  @override
  void paint(Canvas canvas, Size size) {
    final start = horizontalInset;
    final end = math.max(start + 1, size.width - horizontalInset);
    final centerY = size.height / 2;
    final trackRadius = Radius.circular(trackHeight / 2);
    final backgroundRect = Rect.fromLTRB(
      start,
      centerY - trackHeight / 2,
      end,
      centerY + trackHeight / 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(backgroundRect, trackRadius),
      Paint()..color = inactiveColor,
    );

    final thumbX = start + (end - start) * normalized;
    final activeRect = Rect.fromLTRB(
      start,
      backgroundRect.top,
      thumbX,
      backgroundRect.bottom,
    );
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(activeRect, trackRadius),
        Paint()..color = activeColor,
      )
      ..drawCircle(
        Offset(thumbX, centerY),
        thumbRadius,
        Paint()..color = activeColor,
      );
  }

  @override
  bool shouldRepaint(covariant _StableSliderPainter oldDelegate) {
    return normalized != oldDelegate.normalized ||
        activeColor != oldDelegate.activeColor ||
        inactiveColor != oldDelegate.inactiveColor ||
        trackHeight != oldDelegate.trackHeight ||
        thumbRadius != oldDelegate.thumbRadius ||
        horizontalInset != oldDelegate.horizontalInset;
  }
}
