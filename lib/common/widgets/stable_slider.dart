import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum StableSliderStyle {
  /// Flutter 3.44.1 Material 3 (year2023) visual geometry and interaction.
  material3,

  /// Existing compact custom slider used by music progress and other thin bars.
  compact,
}

/// Horizontal slider without Material [Slider]'s [OverlayPortal].
///
/// Flutter 3.44.1 can serialize an orphan semantics node when Material [Slider]
/// is present during a pushed route entrance or inside an excluded semantics
/// subtree. This implementation keeps the Material 3 visual language, pointer,
/// keyboard and semantics behavior while painting everything locally.
class StableSlider extends StatefulWidget {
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
    this.thumbRadius = 10,
    this.overlayRadius = 24,
    this.horizontalInset,
    this.activeTickMarkColor,
    this.inactiveTickMarkColor,
    this.semanticLabel,
    this.valueFormatter,
    this.style = StableSliderStyle.material3,
  });

  /// Thin custom slider retained for layouts that intentionally use a smaller
  /// progress track instead of the Material 3 default geometry.
  const StableSlider.compact({
    Key? key,
    required double value,
    required double min,
    required double max,
    required Color activeColor,
    required Color inactiveColor,
    ValueChanged<double>? onChanged,
    int? divisions,
    double trackHeight = 4,
    double thumbRadius = 8,
    double horizontalInset = 8,
    String? semanticLabel,
    String Function(double value)? valueFormatter,
  }) : this(
         key: key,
         value: value,
         min: min,
         max: max,
         activeColor: activeColor,
         inactiveColor: inactiveColor,
         onChanged: onChanged,
         divisions: divisions,
         trackHeight: trackHeight,
         thumbRadius: thumbRadius,
         overlayRadius: 0,
         horizontalInset: horizontalInset,
         semanticLabel: semanticLabel,
         valueFormatter: valueFormatter,
         style: StableSliderStyle.compact,
       );

  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double>? onChanged;
  final int? divisions;
  final double trackHeight;
  final double thumbRadius;
  final double overlayRadius;
  final double? horizontalInset;
  final Color? activeTickMarkColor;
  final Color? inactiveTickMarkColor;
  final String? semanticLabel;
  final String Function(double value)? valueFormatter;
  final StableSliderStyle style;

  bool get _material => style == StableSliderStyle.material3;

  double get _resolvedInset =>
      horizontalInset ?? (_material ? math.max(overlayRadius, thumbRadius) : 8);

  double get _resolvedHeight => _material
      ? math.max(48, overlayRadius * 2)
      : math.max(32, thumbRadius * 2 + 8);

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

  @override
  State<StableSlider> createState() => _StableSliderState();
}

class _StableSliderState extends State<StableSlider>
    with TickerProviderStateMixin {
  late final AnimationController _overlayController = AnimationController(
    duration: const Duration(milliseconds: 200),
    vsync: this,
  );
  bool _active = false;
  bool _hoveringThumb = false;
  bool _focused = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void didUpdateWidget(covariant StableSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) {
      _active = false;
      _hoveringThumb = false;
      _focused = false;
      _overlayController.reverse();
    }
  }

  @override
  void dispose() {
    _overlayController.dispose();
    super.dispose();
  }

  double _thumbCenterX(double width) {
    final inset = widget._resolvedInset;
    final usableWidth = math.max(1.0, width - inset * 2);
    return inset + widget._normalized * usableWidth;
  }

  void _updateFromX(double x, double width) {
    final callback = widget.onChanged;
    if (callback == null) return;
    final inset = widget._resolvedInset;
    final usableWidth = math.max(1.0, width - inset * 2);
    final normalized = ((x - inset) / usableWidth).clamp(0.0, 1.0);
    callback(widget._snap(widget.min + (widget.max - widget.min) * normalized));
  }

  void _syncOverlay() {
    if (_enabled && (_active || _hoveringThumb || _focused)) {
      _overlayController.forward();
    } else {
      _overlayController.reverse();
    }
  }

  void _setActive(bool active) {
    if (!_enabled || _active == active) return;
    _active = active;
    _syncOverlay();
  }

  void _setHoveringThumb(bool hovering) {
    if (_hoveringThumb == hovering) return;
    _hoveringThumb = hovering;
    _syncOverlay();
  }

  void _setFocusHighlight(bool focused) {
    if (_focused == focused) return;
    _focused = focused;
    _syncOverlay();
  }

  bool _isOnThumb(Offset localPosition, double width) {
    if (!_enabled || widget.overlayRadius <= 0) return false;
    final center = Offset(
      _thumbCenterX(width),
      widget._resolvedHeight / 2,
    );
    return (localPosition - center).distance <= widget.overlayRadius;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final enabled = _enabled;
    final material = widget._material;
    final height = widget._resolvedHeight;
    final inset = widget._resolvedInset;
    final normalized = widget._normalized;
    final formatter = widget.valueFormatter ?? widget._format;
    final increased = widget._stepBy(1);
    final decreased = widget._stepBy(-1);

    final activeTrackColor = enabled
        ? widget.activeColor
        : (material
              ? colorScheme.onSurface.withValues(alpha: 0.38)
              : widget.inactiveColor.withValues(alpha: 0.45));
    final inactiveTrackColor = enabled
        ? widget.inactiveColor
        : (material
              ? colorScheme.onSurface.withValues(alpha: 0.12)
              : widget.inactiveColor);
    final thumbColor = enabled
        ? widget.activeColor
        : (material
              ? Color.alphaBlend(
                  colorScheme.onSurface.withValues(alpha: 0.38),
                  colorScheme.surface,
                )
              : widget.inactiveColor.withValues(alpha: 0.45));
    final activeTickColor = enabled
        ? (widget.activeTickMarkColor ??
              colorScheme.onPrimary.withValues(alpha: 0.38))
        : colorScheme.onSurface.withValues(alpha: 0.38);
    final inactiveTickColor = enabled
        ? (widget.inactiveTickMarkColor ??
              colorScheme.onSurfaceVariant.withValues(alpha: 0.38))
        : colorScheme.onSurface.withValues(alpha: 0.38);
    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: widget.semanticLabel,
      value: formatter(widget.value.clamp(widget.min, widget.max).toDouble()),
      increasedValue: formatter(increased),
      decreasedValue: formatter(decreased),
      onIncrease: enabled ? () => widget.onChanged!(increased) : null,
      onDecrease: enabled ? () => widget.onChanged!(decreased) : null,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return FocusableActionDetector(
              enabled: enabled,
              mouseCursor: enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onShowFocusHighlight: _setFocusHighlight,
              includeFocusSemantics: false,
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
                          widget.onChanged!(widget._stepBy(intent.direction));
                          return null;
                        },
                      ),
                    }
                  : null,
              child: MouseRegion(
                onHover: (event) =>
                    _setHoveringThumb(_isOnThumb(event.localPosition, width)),
                onExit: (_) => _setHoveringThumb(false),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _setActive(true),
                  onPointerUp: (_) => _setActive(false),
                  onPointerCancel: (_) => _setActive(false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: enabled
                        ? (details) => _updateFromX(
                            details.localPosition.dx,
                            width,
                          )
                        : null,
                    onHorizontalDragStart: enabled
                        ? (details) => _updateFromX(
                            details.localPosition.dx,
                            width,
                          )
                        : null,
                    onHorizontalDragUpdate: enabled
                        ? (details) => _updateFromX(
                            details.localPosition.dx,
                            width,
                          )
                        : null,
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: AnimatedBuilder(
                        animation: _overlayController,
                        builder: (context, _) => CustomPaint(
                          painter: _StableSliderPainter(
                            normalized: normalized,
                            enabled: enabled,
                            material: material,
                            activeTrackColor: activeTrackColor,
                            inactiveTrackColor: inactiveTrackColor,
                            thumbColor: thumbColor,
                            activeTickMarkColor: activeTickColor,
                            inactiveTickMarkColor: inactiveTickColor,
                            trackHeight: widget.trackHeight,
                            thumbRadius: widget.thumbRadius,
                            overlayRadius: widget.overlayRadius,
                            horizontalInset: inset,
                            divisions: widget.divisions,
                            overlayAnimation: _overlayController.value,
                            overlayColor: widget.activeColor,
                            overlayOpacity: _active || _focused ? 0.10 : 0.08,
                          ),
                        ),
                      ),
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
    required this.enabled,
    required this.material,
    required this.activeTrackColor,
    required this.inactiveTrackColor,
    required this.thumbColor,
    required this.activeTickMarkColor,
    required this.inactiveTickMarkColor,
    required this.trackHeight,
    required this.thumbRadius,
    required this.overlayRadius,
    required this.horizontalInset,
    required this.divisions,
    required this.overlayAnimation,
    required this.overlayColor,
    required this.overlayOpacity,
  });

  final double normalized;
  final bool enabled;
  final bool material;
  final Color activeTrackColor;
  final Color inactiveTrackColor;
  final Color thumbColor;
  final Color activeTickMarkColor;
  final Color inactiveTickMarkColor;
  final double trackHeight;
  final double thumbRadius;
  final double overlayRadius;
  final double horizontalInset;
  final int? divisions;
  final double overlayAnimation;
  final Color overlayColor;
  final double overlayOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final left = horizontalInset;
    final right = math.max(left, size.width - horizontalInset);
    final trackRect = Rect.fromLTRB(
      left,
      centerY - trackHeight / 2,
      right,
      centerY + trackHeight / 2,
    );
    final thumbX = left + (right - left) * normalized;
    final thumbCenter = Offset(thumbX, centerY);

    if (material) {
      _paintMaterialTrack(canvas, trackRect, thumbX);
    } else {
      _paintCompactTrack(canvas, trackRect, thumbX);
    }

    if (overlayRadius > 0 && overlayAnimation > 0 && enabled) {
      canvas.drawCircle(
        thumbCenter,
        overlayRadius * overlayAnimation,
        Paint()..color = overlayColor.withValues(alpha: overlayOpacity),
      );
    }

    if (material && divisions != null && divisions! > 0) {
      _paintTickMarks(canvas, trackRect, thumbX, centerY);
    }

    _paintThumb(canvas, thumbCenter);
  }

  void _paintMaterialTrack(Canvas canvas, Rect trackRect, double thumbX) {
    if (trackHeight <= 0) return;
    const additionalActiveHeight = 2.0;
    final trackRadius = Radius.circular(trackRect.height / 2);
    final activeRadius = Radius.circular(
      (trackRect.height + additionalActiveHeight) / 2,
    );

    final drawInactive = thumbX < trackRect.right - trackHeight / 2;
    if (drawInactive) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          thumbX - trackHeight / 2,
          trackRect.top,
          trackRect.right,
          trackRect.bottom,
          trackRadius,
        ),
        Paint()..color = inactiveTrackColor,
      );
    }

    final drawActive = thumbX > trackRect.left + trackHeight / 2;
    if (drawActive) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          trackRect.left,
          trackRect.top - additionalActiveHeight / 2,
          thumbX + trackHeight / 2,
          trackRect.bottom + additionalActiveHeight / 2,
          activeRadius,
        ),
        Paint()..color = activeTrackColor,
      );
    }
  }

  void _paintCompactTrack(Canvas canvas, Rect trackRect, double thumbX) {
    if (trackHeight <= 0) return;
    final radius = Radius.circular(trackHeight / 2);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(trackRect, radius),
        Paint()..color = inactiveTrackColor,
      )
      ..drawRRect(
        RRect.fromLTRBR(
          trackRect.left,
          trackRect.top,
          thumbX,
          trackRect.bottom,
          radius,
        ),
        Paint()..color = activeTrackColor,
      );
  }

  void _paintTickMarks(
    Canvas canvas,
    Rect trackRect,
    double thumbX,
    double centerY,
  ) {
    final count = divisions!;
    final tickRadius = trackHeight / 4;
    final tickWidth = tickRadius * 2;
    final adjustedTrackWidth = trackRect.width - trackRect.height;
    if (adjustedTrackWidth / count < 3 * tickWidth) return;
    for (var i = 0; i <= count; i++) {
      final x =
          trackRect.left +
          (i / count) * adjustedTrackWidth +
          trackRect.height / 2;
      canvas.drawCircle(
        Offset(x, centerY),
        tickRadius,
        Paint()
          ..color = x > thumbX ? inactiveTickMarkColor : activeTickMarkColor,
      );
    }
  }

  void _paintThumb(Canvas canvas, Offset center) {
    final circle = Path()
      ..addOval(Rect.fromCircle(center: center, radius: thumbRadius));
    if (material) {
      final elevation = 1 + (6 - 1) * overlayAnimation;
      canvas.drawShadow(circle, Colors.black, elevation, true);
    }
    canvas.drawCircle(center, thumbRadius, Paint()..color = thumbColor);
  }

  @override
  bool shouldRepaint(covariant _StableSliderPainter oldDelegate) {
    return normalized != oldDelegate.normalized ||
        enabled != oldDelegate.enabled ||
        material != oldDelegate.material ||
        activeTrackColor != oldDelegate.activeTrackColor ||
        inactiveTrackColor != oldDelegate.inactiveTrackColor ||
        thumbColor != oldDelegate.thumbColor ||
        activeTickMarkColor != oldDelegate.activeTickMarkColor ||
        inactiveTickMarkColor != oldDelegate.inactiveTickMarkColor ||
        trackHeight != oldDelegate.trackHeight ||
        thumbRadius != oldDelegate.thumbRadius ||
        overlayRadius != oldDelegate.overlayRadius ||
        horizontalInset != oldDelegate.horizontalInset ||
        divisions != oldDelegate.divisions ||
        overlayAnimation != oldDelegate.overlayAnimation ||
        overlayColor != oldDelegate.overlayColor ||
        overlayOpacity != oldDelegate.overlayOpacity;
  }
}
