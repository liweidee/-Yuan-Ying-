import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/resizable_sheet_drag_handle.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';

/// 小程序短内容弹窗：默认最高为屏幕 65%，内容不足时按实际高度收缩。
Future<T?> showHikerAdaptiveBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (context) => HikerInteractionTheme(
      child: HikerAdaptiveSheet(
        showHandle: showDragHandle,
        child: builder(context),
      ),
    ),
  );
}

class HikerAdaptiveSheet extends StatelessWidget {
  const HikerAdaptiveSheet({
    super.key,
    required this.child,
    this.showHandle = true,
  });

  final Widget child;
  final bool showHandle;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: AdaptiveBottomSheetSize(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showHandle) ...[
              const BottomSheetDragHandle(),
              const SizedBox(
                key: BottomSheetLayout.contentGapKey,
                height: BottomSheetLayout.contentGap,
              ),
            ],
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// 小程序长列表弹窗：初始 65%，可在 40%–85% 之间拖拽。
Future<T?> showHikerDraggableBottomSheet<T>({
  required BuildContext context,
  required Widget Function(
    BuildContext context,
    ScrollController scrollController,
  )
  builder,
  bool showHandle = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (context) => HikerInteractionTheme(
      child: HikerDraggableSheet(
        showHandle: showHandle,
        builder: builder,
      ),
    ),
  );
}

class HikerDraggableSheet extends StatefulWidget {
  const HikerDraggableSheet({
    super.key,
    required this.builder,
    this.showHandle = true,
  });

  static const double initialSize = BottomSheetLayout.draggableInitialFactor;
  static const double minSize = BottomSheetLayout.draggableMinFactor;
  static const double maxSize = BottomSheetLayout.maxHeightFactor;

  final Widget Function(
    BuildContext context,
    ScrollController scrollController,
  )
  builder;
  final bool showHandle;

  @override
  State<HikerDraggableSheet> createState() => _HikerDraggableSheetState();
}

class HikerChoiceEntry<T> {
  const HikerChoiceEntry({
    required this.value,
    required this.label,
    required this.selected,
    this.textColor,
    this.builder,
  });

  final T value;
  final String label;
  final bool selected;
  final Color? textColor;
  final WidgetBuilder? builder;
}

/// 小程序“全部分类/全部剧集”等短选项的统一选择面板。
///
/// 24 项以内使用安全边距充足的中央三列弹窗；超过 24 项时切换为可拖拽
/// 底部面板，获得更大的纵向空间，同时保持相同的三列视觉效果。
Future<T?> showHikerChoiceGridDialog<T>({
  required BuildContext context,
  required List<HikerChoiceEntry<T>> entries,
  String title = '请选择',
}) {
  if (entries.length > 24) {
    return showHikerDraggableBottomSheet<T>(
      context: context,
      builder: (context, scrollController) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: GridView.builder(
              key: const ValueKey('hiker-choice-grid'),
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              gridDelegate: _choiceGridDelegate,
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                return _HikerChoiceTile(
                  entry: entry,
                  onTap: () => Navigator.pop(context, entry.value),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
  final colors = Theme.of(context).colorScheme;
  final maxHeight = MediaQuery.sizeOf(context).height * 0.78;
  return showDialog<T>(
    context: context,
    builder: (dialogContext) => HikerInteractionTheme(
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: GridView.builder(
                    key: const ValueKey('hiker-choice-grid'),
                    shrinkWrap: true,
                    gridDelegate: _choiceGridDelegate,
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return _HikerChoiceTile(
                        entry: entry,
                        onTap: () => Navigator.pop(dialogContext, entry.value),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

const _choiceGridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 3,
  mainAxisExtent: 48,
  crossAxisSpacing: 10,
  mainAxisSpacing: 10,
);

class _HikerChoiceTile<T> extends StatelessWidget {
  const _HikerChoiceTile({required this.entry, required this.onTap});

  final HikerChoiceEntry<T> entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fill = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF2D2D2D)
        : const Color(0xFFF5F5F5);
    final textColor =
        entry.textColor ?? (entry.selected ? colors.primary : colors.onSurface);
    final label =
        entry.builder?.call(context) ??
        HikerStyledText(
          entry.label,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: textColor,
            fontWeight: entry.selected ? FontWeight.w600 : null,
          ),
        );
    return Material(
      color: entry.selected
          ? colors.primaryContainer.withValues(alpha: 0.68)
          : fill,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(child: label),
        ),
      ),
    );
  }
}

class _HikerDraggableSheetState extends State<HikerDraggableSheet> {
  final _controller = DraggableScrollableController();

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      controller: _controller,
      initialChildSize: HikerDraggableSheet.initialSize,
      minChildSize: HikerDraggableSheet.minSize,
      maxChildSize: HikerDraggableSheet.maxSize,
      expand: false,
      builder: (context, scrollController) => SafeArea(
        top: false,
        child: Column(
          children: [
            if (widget.showHandle) ...[
              ResizableSheetDragHandle(
                controller: _controller,
                minSize: HikerDraggableSheet.minSize,
                maxSize: HikerDraggableSheet.maxSize,
              ),
              const SizedBox(
                key: BottomSheetLayout.contentGapKey,
                height: BottomSheetLayout.contentGap,
              ),
            ],
            Expanded(child: widget.builder(context, scrollController)),
          ],
        ),
      ),
    );
  }
}
