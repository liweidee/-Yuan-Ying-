import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/modules/floating_log/panels/network_log_panel.dart';
import 'package:yuanying/modules/floating_log/panels/runtime_log_panel.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/services/runtime_log/floating_log_exporter.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';

class FloatingLogWindow extends StatefulWidget {
  const FloatingLogWindow({
    super.key,
    required this.controller,
    required this.screen,
    required this.padding,
    required this.onClose,
    required this.onShowMore,
    required this.onShutdown,
  });

  final FloatingLogWindowController controller;
  final Size screen;
  final EdgeInsets padding;
  final VoidCallback onClose;
  final VoidCallback onShowMore;
  final VoidCallback onShutdown;

  @override
  State<FloatingLogWindow> createState() => _FloatingLogWindowState();
}

class _FloatingLogWindowState extends State<FloatingLogWindow> {
  final TextEditingController _search = TextEditingController();
  Timer? _searchDebounce;
  bool _interacting = false;

  late final OverlayEntry _overlayEntry = OverlayEntry(
    builder: (_) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _windowBody(context),
    ),
  );

  FloatingLogWindowController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onControllerChanged);
    _search.text = controller.query;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.ensureLoaded(widget.screen, widget.padding);
  }

  @override
  void didUpdateWidget(covariant FloatingLogWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.screen != widget.screen ||
            oldWidget.padding != widget.padding) &&
        controller.loaded &&
        (controller.lastScreen != widget.screen ||
            oldWidget.padding != widget.padding)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.remap(widget.screen, widget.padding);
      });
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_search.text != controller.query) {
      if (controller.query.isEmpty) _searchDebounce?.cancel();
      _search.value = TextEditingValue(
        text: controller.query,
        selection: TextSelection.collapsed(offset: controller.query.length),
      );
    }
    setState(() {});
  }

  void _onSearch(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) controller.setQuery(value);
    });
  }

  void _onDrag(Offset delta) {
    if (!_interacting) {
      _interacting = true;
      setState(() {});
    }
    controller.dragBy(delta, widget.screen, widget.padding);
  }

  void _onDragEnd() {
    _interacting = false;
    controller.dragEnd(widget.screen, widget.padding);
    setState(() {});
  }

  void _onResize(Offset delta, {bool fromLeft = false}) {
    if (!_interacting) {
      _interacting = true;
      setState(() {});
    }
    controller.resizeBy(
      delta,
      widget.screen,
      widget.padding,
      fromLeft: fromLeft,
    );
  }

  void _onResizeEnd() {
    _interacting = false;
    controller.resizeEnd(widget.screen);
    setState(() {});
  }

  void _onTitleTap() {
    if (controller.preset != FloatingLogPreset.mini) return;
    controller
      ..restoreFromMini(widget.screen, widget.padding)
      ..persist(widget.screen);
  }

  void _onTitleLongPress() {
    if (controller.preset == FloatingLogPreset.mini) {
      controller.applyPreset(
        FloatingLogPreset.half,
        widget.screen,
        widget.padding,
      );
    } else {
      controller.applyPreset(
        FloatingLogPreset.mini,
        widget.screen,
        widget.padding,
      );
    }
    controller.persist(widget.screen);
  }

  Rect _currentRect(BuildContext context) {
    return FloatingLogWindowController.clampRect(
      controller.rect,
      widget.screen,
      widget.padding,
      extraBottom: MediaQuery.viewInsetsOf(context).bottom,
      fullBleed: controller.mode == FloatingLogMode.simple,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rect = _currentRect(context);
    final duration = _interacting
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final opacity =
        FloatingLogWindowController.opacityTiers[controller.opacityIdx];
    return AnimatedPositioned(
      key: const ValueKey('floating.log.window'),
      duration: duration,
      curve: Curves.easeOutCubic,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: opacity),
          borderRadius: BorderRadius.circular(
            controller.mode == FloatingLogMode.simple ? 0 : 10,
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Overlay(initialEntries: [_overlayEntry]),
        ),
      ),
    );
  }

  Widget _windowBody(BuildContext context) {
    final rect = _currentRect(context);
    final safeTop = widget.screen.height - widget.padding.bottom;
    final statusBarBottomInset = (rect.bottom - safeTop)
        .clamp(0.0, widget.padding.bottom)
        .toDouble();
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            _TitleBar(
              controller: controller,
              onDrag: _onDrag,
              onDragEnd: _onDragEnd,
              onClose: widget.onClose,
              onShowMore: widget.onShowMore,
              onTitleTap: _onTitleTap,
              onTitleLongPress: _onTitleLongPress,
            ),
            if (!controller.miniDensity) _searchBar(context),
            Expanded(child: _body()),
            if (!controller.miniDensity)
              _StatusBar(
                controller: controller,
                onCopy: _copyCurrent,
                onExport: _export,
                onClear: _clear,
                bottomSafeInset: statusBarBottomInset,
              ),
          ],
        ),
        if (controller.mode == FloatingLogMode.pro) ...[
          Positioned(
            right: 0,
            bottom: 0,
            child: _ResizeHandle(
              icon: Icons.south_east_rounded,
              onResize: _onResize,
              onEnd: _onResizeEnd,
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: _ResizeHandle(
              icon: Icons.south_west_rounded,
              onResize: (delta) => _onResize(delta, fromLeft: true),
              onEnd: _onResizeEnd,
            ),
          ),
        ],
      ],
    );
  }

  Widget _searchBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 36,
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: ClearableTextField(
        controller: _search,
        onChanged: _onSearch,
        style: const TextStyle(fontSize: 11),
        decoration: const InputDecoration(
          isDense: true,
          hintText: '搜索日志…',
          hintStyle: TextStyle(fontSize: 11),
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          border: OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _body() {
    if (controller.tabIndex == 1) {
      return NetworkLogPanel(
        controller: controller,
        revision: DebugLogService.instance.revision,
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: RuntimeLogBuffer.instance.revision,
      builder: (context, _, _) {
        final entries = controller.filterRuntime(
          RuntimeLogBuffer.instance.snapshot(),
        );
        return RuntimeLogPanel(controller: controller, entries: entries);
      },
    );
  }

  Future<void> _export() async {
    if (controller.tabIndex == 1) {
      await FloatingLogExporter.exportNetwork();
      if (!mounted) return;
      controller.showStatus('接口日志导出已打开');
    } else {
      await FloatingLogExporter.exportRuntime();
      if (!mounted) return;
      controller.showStatus('实时日志导出已打开');
    }
  }

  Future<void> _copyCurrent() async {
    final content = controller.tabIndex == 1
        ? await DebugLogService.instance.exportLogs()
        : FloatingLogExporter.buildRuntimeText();
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    controller.showStatus('当前页日志已复制');
  }

  Future<void> _clear() async {
    if (controller.tabIndex == 1) {
      await DebugLogService.instance.clearLogs();
    } else {
      RuntimeLogBuffer.instance.clear();
    }
    if (!mounted) return;
    controller
      ..resetFilters()
      ..showStatus('当前页日志已清空');
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.controller,
    required this.onDrag,
    required this.onDragEnd,
    required this.onClose,
    required this.onShowMore,
    required this.onTitleTap,
    required this.onTitleLongPress,
  });

  final FloatingLogWindowController controller;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDragEnd;
  final VoidCallback onClose;
  final VoidCallback onShowMore;
  final VoidCallback onTitleTap;
  final VoidCallback onTitleLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTitleTap,
      onLongPress: onTitleLongPress,
      child: Container(
        height: 34,
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.75),
        padding: const EdgeInsets.only(left: 2, right: 2),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) => onDrag(details.delta),
              onPanEnd: (_) => onDragEnd(),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(
                  Icons.drag_indicator,
                  size: 15,
                  color: scheme.outline,
                ),
              ),
            ),
            _tab(context, 0, '实时'),
            _tab(context, 1, '接口'),
            const Spacer(),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: controller.following ? '自动跟随已开启' : '自动跟随已关闭',
              onPressed: () => controller.setFollowing(!controller.following),
              icon: Icon(
                controller.following
                    ? Icons.sync_rounded
                    : Icons.sync_disabled_rounded,
                size: 17,
                color: controller.following ? scheme.primary : scheme.outline,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '更多',
              onPressed: onShowMore,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: scheme.outline,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '收起窗口',
              onPressed: onClose,
              icon: Icon(Icons.close_rounded, size: 18, color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, int index, String text) {
    final scheme = Theme.of(context).colorScheme;
    final selected = controller.tabIndex == index;
    return InkWell(
      key: ValueKey('floating.log.tab.$index'),
      onTap: () => controller.setTab(index),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.controller,
    required this.onCopy,
    required this.onExport,
    required this.onClear,
    required this.bottomSafeInset,
  });

  final FloatingLogWindowController controller;
  final VoidCallback onCopy;
  final VoidCallback onExport;
  final VoidCallback onClear;
  final double bottomSafeInset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 24 + bottomSafeInset,
      padding: EdgeInsets.fromLTRB(7, 0, 7, bottomSafeInset),
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      child: Row(
        children: [
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: controller.tabIndex == 0
                  ? RuntimeLogBuffer.instance.revision
                  : DebugLogService.instance.revision,
              builder: (context, _, _) => Text(
                controller.statusMessage ??
                    (controller.tabIndex == 0
                        ? '运行 ${RuntimeLogBuffer.instance.totalCount}/'
                              '${RuntimeLogBuffer.instance.capacity}'
                              '${RuntimeLogBuffer.instance.dropped > 0 ? ' · 丢弃 ${RuntimeLogBuffer.instance.dropped}' : ''}'
                        : '接口 ${DebugLogService.instance.recentEntries.length}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: controller.statusMessage == null
                      ? scheme.outline
                      : scheme.primary,
                ),
              ),
            ),
          ),
          _action(context, Icons.delete_outline, '清空', onClear),
          _action(context, Icons.copy_all_outlined, '复制', onCopy),
          _action(context, Icons.ios_share_rounded, '导出', onExport),
        ],
      ),
    );
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          children: [
            Icon(icon, size: 12, color: scheme.outline),
            const SizedBox(width: 2),
            Text(
              label,
              style: TextStyle(fontSize: 9, color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.icon,
    required this.onResize,
    required this.onEnd,
  });

  final IconData icon;
  final ValueChanged<Offset> onResize;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (details) => onResize(details.delta),
      onPanEnd: (_) => onEnd(),
      child: SizedBox(
        width: 24,
        height: 24,
        child: Icon(icon, size: 12, color: scheme.outline),
      ),
    );
  }
}
