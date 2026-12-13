import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class HikerStaggeredEntry {
  const HikerStaggeredEntry({
    required this.span,
    required this.child,
    this.horizontalInset = 0,
    this.edgeInset = 0,
  });

  final int span;
  final Widget child;
  final int horizontalInset;
  final double edgeInset;
}

/// 海阔 60 单位栅格布局。
class HikerStaggeredLayout extends StatelessWidget {
  const HikerStaggeredLayout({
    super.key,
    required this.entries,
  });

  final List<HikerStaggeredEntry> entries;

  @override
  Widget build(BuildContext context) {
    return _HikerStaggeredBox(
      children: [
        for (final entry in entries)
          _HikerStaggeredChild(
            span: entry.span,
            horizontalInset: entry.horizontalInset,
            edgeInset: entry.edgeInset,
            child: entry.child,
          ),
      ],
    );
  }
}

class _HikerStaggeredParentData extends ContainerBoxParentData<RenderBox> {
  int span = 60;
  int horizontalInset = 0;
  double edgeInset = 0;
}

class _HikerStaggeredChild extends ParentDataWidget<_HikerStaggeredParentData> {
  const _HikerStaggeredChild({
    required this.span,
    required this.horizontalInset,
    required this.edgeInset,
    required super.child,
  });

  final int span;
  final int horizontalInset;
  final double edgeInset;

  @override
  void applyParentData(RenderObject renderObject) {
    final parentData = renderObject.parentData as _HikerStaggeredParentData;
    if (parentData.span == span &&
        parentData.horizontalInset == horizontalInset &&
        parentData.edgeInset == edgeInset) {
      return;
    }
    parentData
      ..span = span
      ..horizontalInset = horizontalInset
      ..edgeInset = edgeInset;
    final parent = renderObject.parent;
    if (parent is RenderObject) parent.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => HikerStaggeredLayout;
}

class _HikerStaggeredBox extends MultiChildRenderObjectWidget {
  const _HikerStaggeredBox({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHikerStaggered();
}

class _RenderHikerStaggered extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HikerStaggeredParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HikerStaggeredParentData> {
  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _HikerStaggeredParentData) {
      child.parentData = _HikerStaggeredParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (firstChild == null || !width.isFinite || width <= 0) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    var unit = 60;
    var child = firstChild;
    while (child != null) {
      unit = _gcd(unit, _parentDataOf(child).span.clamp(1, 60));
      child = childAfter(child);
    }
    final columns = math.max(1, 60 ~/ unit);
    final heights = List<double>.filled(columns, 0);
    child = firstChild;
    while (child != null) {
      final data = _parentDataOf(child);
      final cells = (data.span.clamp(1, 60) ~/ unit).clamp(1, columns);
      final start = _bestStart(heights, cells);
      final top = heights.skip(start).take(cells).fold<double>(0, math.max);
      final cellLeft = width * start / columns;
      final cellRight = width * (start + cells) / columns;
      final inset = data.horizontalInset.toDouble();
      final edge = data.edgeInset;
      final baseLeft = ((columns - start) / columns * inset).truncateToDouble();
      final baseRight = ((inset * (columns + 1) / columns) - baseLeft)
          .truncateToDouble();
      final leftInset = cells == columns
          ? math.max(edge, inset)
          : start == 0
          ? math.max(edge, baseLeft)
          : baseLeft;
      final rightInset = cells == columns
          ? math.max(edge, inset)
          : start + cells == columns
          ? math.max(edge, baseRight)
          : baseRight;
      final childWidth = math.max(
        0.0,
        cellRight - cellLeft - leftInset - rightInset,
      );
      child.layout(
        BoxConstraints.tightFor(width: childWidth),
        parentUsesSize: true,
      );
      data.offset = Offset(cellLeft + leftInset, top);
      for (var column = start; column < start + cells; column++) {
        heights[column] = top + child.size.height;
      }
      child = childAfter(child);
    }
    size = constraints.constrain(
      Size(width, heights.fold<double>(0, math.max)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    return constraints.constrain(Size(constraints.maxWidth, 0));
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var result = 0.0;
    var child = firstChild;
    while (child != null) {
      result = math.max(result, child.getMinIntrinsicWidth(height));
      child = childAfter(child);
    }
    return result;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var result = 0.0;
    var child = firstChild;
    while (child != null) {
      result = math.max(result, child.getMaxIntrinsicWidth(height));
      child = childAfter(child);
    }
    return result;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    var result = 0.0;
    var child = firstChild;
    while (child != null) {
      result = math.max(result, child.getMinIntrinsicHeight(width));
      child = childAfter(child);
    }
    return result;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    var result = 0.0;
    var child = firstChild;
    while (child != null) {
      result = math.max(result, child.getMaxIntrinsicHeight(width));
      child = childAfter(child);
    }
    return result;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  _HikerStaggeredParentData _parentDataOf(RenderBox child) =>
      child.parentData as _HikerStaggeredParentData;

  int _bestStart(List<double> heights, int cells) {
    var bestStart = 0;
    var bestHeight = double.infinity;
    for (var start = 0; start + cells <= heights.length; start++) {
      final value = heights.skip(start).take(cells).fold<double>(0, math.max);
      if (value < bestHeight - 0.01) {
        bestHeight = value;
        bestStart = start;
      }
    }
    return bestStart;
  }

  static int _gcd(int left, int right) {
    var a = left.abs();
    var b = right.abs();
    while (b != 0) {
      final next = a % b;
      a = b;
      b = next;
    }
    return a == 0 ? 1 : a;
  }
}
