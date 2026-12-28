import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';

const hikerSheetTitleStyle = TextStyle(
  fontSize: 20,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.2,
);

/// 小程序底部弹窗统一关闭按钮：30dp 视觉圆底，外层保留 44dp 触控区域。
class HikerSheetCloseButton extends StatelessWidget {
  const HikerSheetCloseButton({super.key, required this.onPressed});

  static const double hitSize = 44;
  static const double visualSize = 30;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '关闭',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: colors.onSurfaceVariant,
        backgroundColor: Colors.transparent,
        fixedSize: const Size.square(hitSize),
        minimumSize: const Size.square(hitSize),
        maximumSize: const Size.square(hitSize),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      icon: DecoratedBox(
        key: const ValueKey('hiker-sheet-close-visual'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: const SizedBox.square(
          dimension: visualSize,
          child: Center(
            child: Icon(Icons.close_rounded, size: 18),
          ),
        ),
      ),
    );
  }
}

/// 小程序短内容弹窗：内容未满时按实际高度展示，充足时封顶为屏幕 65%。
Future<T?> showHikerAdaptiveBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = true,
  double? fixedHeightFactor,
  BorderRadius borderRadius = Style.bottomSheetRadius,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(borderRadius: borderRadius),
    clipBehavior: Clip.antiAlias,
    builder: (context) => HikerInteractionTheme(
      child: HikerAdaptiveSheet(
        showHandle: showDragHandle,
        heightOverride: fixedHeightFactor == null
            ? null
            : math.max(
                0,
                MediaQuery.sizeOf(context).height * fixedHeightFactor -
                    MediaQuery.paddingOf(context).bottom,
              ),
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
    this.heightOverride,
  });

  final Widget child;
  final bool showHandle;
  final double? heightOverride;

  @override
  Widget build(BuildContext context) {
    final header = <Widget>[
      if (showHandle) const BottomSheetDragHandle(),
      if (showHandle)
        const SizedBox(
          key: BottomSheetLayout.contentGapKey,
          height: BottomSheetLayout.contentGap,
        ),
    ];
    if (heightOverride != null) {
      return SafeArea(
        top: false,
        child: SizedBox(
          height: heightOverride,
          child: Column(
            children: [
              ...header,
              Expanded(child: child),
            ],
          ),
        ),
      );
    }
    // AdaptiveBottomSheetSize 在首帧测量内容高度，因此这里用可收缩的
    // Flexible 承载内容：短菜单不会撑出多余空白，长菜单则在 65% 内滚动。
    return AdaptiveBottomSheetSize(
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...header,
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// 小程序长列表弹窗：未指定尺寸时短内容自适应、最多 65%；传入高度范围时
/// 启用手柄拖拽。
Future<T?> showHikerDraggableBottomSheet<T>({
  required BuildContext context,
  required Widget Function(
    BuildContext context,
    ScrollController scrollController,
  )
  builder,
  bool showHandle = true,
  double? handleContentGap,
  double? initialSize,
  double? minSize,
  double? maxSize,
  BorderRadius borderRadius = Style.bottomSheetRadius,
}) {
  final resizable =
      (initialSize != null || minSize != null || maxSize != null) &&
      ((minSize ?? initialSize ?? HikerDraggableSheet.minSize) !=
          (maxSize ?? initialSize ?? HikerDraggableSheet.maxSize));
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(borderRadius: borderRadius),
    clipBehavior: Clip.antiAlias,
    // 可调整高度的面板由手柄自己处理拖拽，避免拖动高度时误触发关闭。
    enableDrag: !resizable,
    builder: (context) {
      final sheet = HikerInteractionTheme(
        child: HikerDraggableSheet(
          showHandle: showHandle,
          handleContentGap: handleContentGap,
          initialFactor: initialSize,
          minFactor: minSize,
          maxFactor: maxSize,
          builder: builder,
        ),
      );
      if (!resizable) return sheet;
      // 可拖拽面板默认会聚焦输入框，跟随键盘收缩并把操作区留在键盘上方。
      // 外层已经用 AnimatedPadding 避让键盘，必须同时移除子树里的
      // viewInsets，否则嵌入的 HikerPage Scaffold 会再次按键盘高度收缩，
      // iOS 上会出现整个面板被压成空白。
      return AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: sheet,
        ),
      );
    },
  );
}

class HikerDraggableSheet extends StatefulWidget {
  const HikerDraggableSheet({
    super.key,
    required this.builder,
    this.showHandle = true,
    this.handleContentGap,
    this.initialFactor,
    this.minFactor,
    this.maxFactor,
  });

  static const double initialSize = BottomSheetLayout.draggableInitialFactor;
  static const double minSize = initialSize;
  static const double maxSize = initialSize;

  final Widget Function(
    BuildContext context,
    ScrollController scrollController,
  )
  builder;
  final bool showHandle;
  final double? handleContentGap;
  final double? initialFactor;
  final double? minFactor;
  final double? maxFactor;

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

class HikerGroupChoice {
  const HikerGroupChoice._(this.group);

  final String? group;

  bool get isAll => group == null;
}

/// 小程序“全部分类/全部剧集”等短选项的统一选择面板。
///
/// 24 项以内使用安全边距充足的中央三列弹窗；超过 24 项时切换为可拖拽
/// 底部面板，获得更大的纵向空间，同时保持相同的三列视觉效果。
/// 当调用方本身已经位于底部弹窗中时，可传 [preferCenteredDialog] 强制继续
/// 使用中央弹窗，避免两个底部面板叠在一起。
Future<T?> showHikerChoiceGridDialog<T>({
  required BuildContext context,
  required List<HikerChoiceEntry<T>> entries,
  String title = '请选择',
  bool preferCenteredDialog = false,
  String? searchHint,
  String initialQuery = '',
  int columns = 3,
}) {
  final columnCount = columns.clamp(1, 6).toInt();
  if (entries.length > 24 && !preferCenteredDialog) {
    return showHikerDraggableBottomSheet<T>(
      context: context,
      builder: (context, scrollController) => _HikerChoiceGridPanel<T>(
        title: title,
        entries: entries,
        searchHint: searchHint,
        initialQuery: initialQuery,
        columns: columnCount,
        scrollController: scrollController,
        fillHeight: true,
        onSelected: (value) => Navigator.pop(context, value),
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
        shape: const RoundedRectangleBorder(borderRadius: Style.lgRadius),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: _HikerChoiceGridPanel<T>(
              title: title,
              entries: entries,
              searchHint: searchHint,
              initialQuery: initialQuery,
              columns: columnCount,
              fillHeight: false,
              onSelected: (value) => Navigator.pop(dialogContext, value),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 搜索与管理弹窗共用的全部分组选择入口。
Future<HikerGroupChoice?> showHikerGroupChoiceDialog({
  required BuildContext context,
  required List<String> groups,
  String? selectedGroup,
}) async {
  final uniqueGroups = <String>[];
  for (final value in groups) {
    final group = value.trim();
    if (!uniqueGroups.contains(group)) uniqueGroups.add(group);
  }
  final index = await showHikerChoiceGridDialog<int>(
    context: context,
    title: '全部分组',
    preferCenteredDialog: true,
    searchHint: '搜索分组',
    entries: [
      HikerChoiceEntry<int>(
        value: 0,
        label: '全部',
        selected: selectedGroup == null,
      ),
      for (var index = 0; index < uniqueGroups.length; index++)
        HikerChoiceEntry<int>(
          value: index + 1,
          label: uniqueGroups[index].isEmpty ? '未分组' : uniqueGroups[index],
          selected: selectedGroup == uniqueGroups[index],
        ),
    ],
  );
  if (index == null) return null;
  return HikerGroupChoice._(index == 0 ? null : uniqueGroups[index - 1]);
}

class _HikerChoiceGridPanel<T> extends StatefulWidget {
  const _HikerChoiceGridPanel({
    required this.title,
    required this.entries,
    required this.onSelected,
    required this.fillHeight,
    required this.columns,
    this.searchHint,
    this.initialQuery = '',
    this.scrollController,
  });

  final String title;
  final List<HikerChoiceEntry<T>> entries;
  final ValueChanged<T> onSelected;
  final bool fillHeight;
  final int columns;
  final String? searchHint;
  final String initialQuery;
  final ScrollController? scrollController;

  @override
  State<_HikerChoiceGridPanel<T>> createState() =>
      _HikerChoiceGridPanelState<T>();
}

class _HikerChoiceGridPanelState<T> extends State<_HikerChoiceGridPanel<T>> {
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );
  late String _query = widget.initialQuery;

  List<HikerChoiceEntry<T>> get _visibleEntries {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.entries;
    return widget.entries
        .where((entry) => entry.label.toLowerCase().contains(query))
        .toList(growable: false);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSearchField(ColorScheme colors) {
    return ClearableTextField(
      key: const ValueKey('hiker-choice-search'),
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: widget.searchHint,
        prefixIcon: const Icon(Icons.search_rounded, size: 19),
        filled: true,
        fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: const OutlineInputBorder(
          borderRadius: Style.mdRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: Style.mdRadius,
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildGrid(List<HikerChoiceEntry<T>> visible, ColorScheme colors) {
    if (visible.isEmpty) {
      return Center(
        child: Text(
          '没有匹配选项',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
      );
    }
    return GridView.builder(
      key: const ValueKey('hiker-choice-grid'),
      controller: widget.scrollController,
      shrinkWrap: !widget.fillHeight,
      padding: widget.fillHeight
          ? const EdgeInsets.fromLTRB(20, 0, 20, 20)
          : EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: widget.columns,
        mainAxisExtent: 40,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final entry = visible[index];
        return _HikerChoiceTile(
          entry: entry,
          onTap: () => widget.onSelected(entry.value),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = _visibleEntries;
    final searchField = widget.searchHint == null
        ? null
        : _buildSearchField(colors);
    if (widget.fillHeight) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(widget.title, style: hikerSheetTitleStyle),
          ),
          if (searchField != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: searchField,
            ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      '没有匹配选项',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  )
                : _buildGrid(visible, colors),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: hikerSheetTitleStyle),
        const SizedBox(height: 16),
        if (searchField != null) ...[
          searchField,
          const SizedBox(height: 14),
        ],
        Flexible(
          child: visible.isEmpty
              ? SizedBox(
                  height: 72,
                  child: Center(
                    child: Text(
                      '没有匹配选项',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              : _buildGrid(visible, colors),
        ),
      ],
    );
  }
}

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
            height: 1.2,
          ),
        );
    return Material(
      key: ValueKey('hiker-choice-tile-${entry.value}'),
      color: entry.selected
          ? colors.primaryContainer.withValues(alpha: 0.68)
          : fill,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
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
  final ScrollController _scrollController = ScrollController();
  late double _heightFactor;

  double get _initialFactor =>
      widget.initialFactor ?? HikerDraggableSheet.initialSize;

  double get _minFactor => widget.minFactor ?? _initialFactor;

  double get _maxFactor => widget.maxFactor ?? _initialFactor;

  bool get _resizable =>
      (widget.initialFactor != null ||
          widget.minFactor != null ||
          widget.maxFactor != null) &&
      _minFactor != _maxFactor;

  @override
  void initState() {
    super.initState();
    _heightFactor = _clampFactor(_initialFactor);
  }

  @override
  void didUpdateWidget(covariant HikerDraggableSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFactor != widget.initialFactor ||
        oldWidget.minFactor != widget.minFactor ||
        oldWidget.maxFactor != widget.maxFactor) {
      _heightFactor = _clampFactor(
        widget.initialFactor ?? HikerDraggableSheet.initialSize,
      );
    }
  }

  double _clampFactor(double value) {
    final min = widget.minFactor ?? _initialFactor;
    final max = widget.maxFactor ?? _initialFactor;
    final lower = min <= max ? min : max;
    final upper = min <= max ? max : min;
    return value.clamp(lower, upper).toDouble();
  }

  void _dragResize(DragUpdateDetails details, double screenHeight) {
    if (!_resizable || screenHeight <= 0) return;
    final next = _clampFactor(
      _heightFactor - (details.primaryDelta ?? 0) / screenHeight,
    );
    if ((next - _heightFactor).abs() < 0.0001) return;
    setState(() => _heightFactor = next);
  }

  @override
  Widget build(BuildContext context) {
    if (!_resizable) {
      return HikerAdaptiveSheet(
        showHandle: widget.showHandle,
        child: Builder(
          builder: (context) => widget.builder(context, _scrollController),
        ),
      );
    }
    final screenHeight = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final targetHeight = screenHeight * _heightFactor;
        final sheetHeight = constraints.hasBoundedHeight
            ? math.min(targetHeight, constraints.maxHeight)
            : targetHeight;
        return HikerAdaptiveSheet(
          showHandle: false,
          // HikerAdaptiveSheet 会在外层补上底部安全区；从内容高度中扣除，
          // 保证 40%–85% 指的是整个弹窗的屏幕占比。
          heightOverride: math.max(
            0,
            sheetHeight - MediaQuery.paddingOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                if (widget.showHandle)
                  GestureDetector(
                    key: const ValueKey('hiker-sheet-resize-handle'),
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (details) =>
                        _dragResize(details, screenHeight),
                    child: const SizedBox(
                      width: double.infinity,
                      child: Center(
                        child: BottomSheetDragHandle(),
                      ),
                    ),
                  ),
                if (widget.showHandle)
                  SizedBox(
                    key: BottomSheetLayout.contentGapKey,
                    height:
                        widget.handleContentGap ?? BottomSheetLayout.contentGap,
                  ),
                Expanded(
                  child: Builder(
                    builder: (context) =>
                        widget.builder(context, _scrollController),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }
}
