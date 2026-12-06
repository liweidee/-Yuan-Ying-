import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';

class ResizableSheetDragHandle extends StatelessWidget {
  const ResizableSheetDragHandle({
    super.key,
    required this.controller,
    required this.minSize,
    required this.maxSize,
  });

  final DraggableScrollableController controller;
  final double minSize;
  final double maxSize;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) {
        if (!controller.isAttached) return;
        final height = MediaQuery.sizeOf(context).height;
        final next = (controller.size - details.delta.dy / height)
            .clamp(minSize, maxSize)
            .toDouble();
        controller.jumpTo(next);
      },
      child: const SizedBox(
        width: double.infinity,
        child: Center(child: BottomSheetDragHandle()),
      ),
    );
  }
}
