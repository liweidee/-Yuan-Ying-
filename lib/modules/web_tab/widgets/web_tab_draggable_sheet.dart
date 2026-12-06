import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';

/// Web Tab 内容型弹窗的统一可拖拽高度策略。
class WebTabDraggableSheet extends StatelessWidget {
  const WebTabDraggableSheet({
    super.key,
    this.controller,
    required this.builder,
  });

  static const double initialSize = BottomSheetLayout.draggableInitialFactor;
  static const double minSize = BottomSheetLayout.draggableMinFactor;
  static const double maxSize = BottomSheetLayout.maxHeightFactor;

  final DraggableScrollableController? controller;
  final Widget Function(BuildContext context, ScrollController scrollController)
  builder;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      controller: controller,
      initialChildSize: initialSize,
      minChildSize: minSize,
      maxChildSize: maxSize,
      expand: false,
      builder: builder,
    );
  }
}
