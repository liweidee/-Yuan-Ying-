import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_dot_painter.dart';

class PatternLockView extends StatefulWidget {
  const PatternLockView({
    super.key,
    required this.onComplete,
    this.isError = false,
    this.maxDimension = 300,
  });

  final ValueChanged<List<int>> onComplete;
  final bool isError;
  final double maxDimension;

  @override
  State<PatternLockView> createState() => _PatternLockViewState();
}

class _PatternLockViewState extends State<PatternLockView> {
  static const Map<String, int> _intermediateDots = <String, int>{
    '0-2': 1,
    '2-0': 1,
    '3-5': 4,
    '5-3': 4,
    '6-8': 7,
    '8-6': 7,
    '0-6': 3,
    '6-0': 3,
    '1-7': 4,
    '7-1': 4,
    '2-8': 5,
    '8-2': 5,
    '0-8': 4,
    '8-0': 4,
    '2-6': 4,
    '6-2': 4,
  };

  final List<int> _selectedDots = <int>[];
  Offset? _currentTouchPoint;

  @override
  void didUpdateWidget(covariant PatternLockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isError && !widget.isError) {
      _selectedDots.clear();
      _currentTouchPoint = null;
    }
  }

  Map<int, Offset> _calculateDotCenters(Size size) {
    final centers = <int, Offset>{};
    final cellWidth = size.width / 3;
    final cellHeight = size.height / 3;
    for (var row = 0; row < 3; row++) {
      for (var column = 0; column < 3; column++) {
        centers[row * 3 + column] = Offset(
          cellWidth * column + cellWidth / 2,
          cellHeight * row + cellHeight / 2,
        );
      }
    }
    return centers;
  }

  int? _findHitDot(
    Offset point,
    Map<int, Offset> centers,
    double hitRadius,
  ) {
    for (final entry in centers.entries) {
      if ((entry.value - point).distance <= hitRadius) return entry.key;
    }
    return null;
  }

  void _addDot(int dotIndex) {
    if (_selectedDots.contains(dotIndex)) return;
    if (_selectedDots.isNotEmpty) {
      final intermediate = _intermediateDots['${_selectedDots.last}-$dotIndex'];
      if (intermediate != null && !_selectedDots.contains(intermediate)) {
        _selectedDots.add(intermediate);
      }
    }
    _selectedDots.add(dotIndex);
    HapticFeedback.lightImpact();
  }

  void _handlePanStart(
    DragStartDetails details,
    Map<int, Offset> centers,
    Size size,
  ) {
    if (widget.isError) return;
    _selectedDots.clear();
    final hit = _findHitDot(
      details.localPosition,
      centers,
      _hitRadius(size.width),
    );
    if (hit != null) _addDot(hit);
    _currentTouchPoint = details.localPosition;
    setState(() {});
  }

  void _handlePanUpdate(
    DragUpdateDetails details,
    Map<int, Offset> centers,
    Size size,
  ) {
    if (widget.isError) return;
    final hit = _findHitDot(
      details.localPosition,
      centers,
      _hitRadius(size.width),
    );
    if (hit != null) _addDot(hit);
    setState(() => _currentTouchPoint = details.localPosition);
  }

  void _handlePanEnd() {
    if (widget.isError) return;
    setState(() => _currentTouchPoint = null);
    if (_selectedDots.isNotEmpty) {
      widget.onComplete(List<int>.unmodifiable(_selectedDots));
    }
  }

  void _handlePanCancel() {
    if (widget.isError) return;
    setState(() => _currentTouchPoint = null);
  }

  static double _hitRadius(double dimension) => dimension * 0.12;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : widget.maxDimension;
        final side = math.min(widget.maxDimension, availableWidth);
        final size = Size.square(side);
        final centers = _calculateDotCenters(size);
        final colorScheme = Theme.of(context).colorScheme;

        return Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (details) => _handlePanStart(details, centers, size),
            onPanUpdate: (details) => _handlePanUpdate(details, centers, size),
            onPanEnd: (_) => _handlePanEnd(),
            onPanCancel: _handlePanCancel,
            child: CustomPaint(
              size: size,
              painter: PatternDotPainter(
                selectedDots: _selectedDots,
                dotCenters: centers,
                currentTouchPoint: _currentTouchPoint,
                isError: widget.isError,
                colorScheme: colorScheme,
              ),
            ),
          ),
        );
      },
    );
  }
}
