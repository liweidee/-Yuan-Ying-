import 'package:flutter/material.dart';

abstract final class BottomSheetLayout {
  static const double sheetInitialHeightFactor = 0.65;
  static const double draggableInitialFactor = sheetInitialHeightFactor;
  static const double draggableMinFactor = 0.4;
  static const double maxHeightFactor = 0.85;
  static const double contentGap = 12;
  static const ValueKey<String> contentGapKey = ValueKey(
    'hiker-sheet-content-gap',
  );
}

/// 与首页一致的底部弹窗顶部拖拽条。
class BottomSheetDragHandle extends StatelessWidget {
  const BottomSheetDragHandle({
    super.key,
    this.margin = const EdgeInsets.only(top: 12),
  });

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: margin,
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: colorScheme.outline.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
