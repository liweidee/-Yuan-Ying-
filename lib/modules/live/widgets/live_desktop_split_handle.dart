import 'package:flutter/material.dart';

class LiveDesktopSplitHandle extends StatelessWidget {
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;
  final VoidCallback? onReset;

  const LiveDesktopSplitHandle({
    super.key,
    required this.onDragDelta,
    required this.onDragEnd,
    this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '拖动调整视频和节目面板高度',
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (details) => onDragDelta(details.delta.dy),
          onVerticalDragEnd: (_) => onDragEnd(),
          onDoubleTap: onReset,
          child: SizedBox(
            height: 12,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colorScheme.outline.withValues(alpha: 0.12),
                ),
                Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: colorScheme.outline.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
