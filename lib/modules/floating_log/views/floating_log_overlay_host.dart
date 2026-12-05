import 'dart:async';

import 'package:flutter/material.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/modules/floating_log/views/floating_log_window.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart';
import 'package:yuanying/services/runtime_log/floating_log_settings.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';
import 'package:yuanying/utils/android_pip_helper.dart';

/// 全局悬浮日志宿主。
///
/// 必须挂在 `MaterialApp.builder` 的 MediaQuery 覆盖之内。关闭时直接返回
/// child，不产生 Stack、监听器或定时器。
class FloatingLogOverlayHost extends StatelessWidget {
  const FloatingLogOverlayHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: FloatingLogSettings.enabled,
      builder: (context, enabled, _) {
        if (!enabled) return child;
        return _FloatingLogOverlay(child: child);
      },
    );
  }
}

class _FloatingLogOverlay extends StatefulWidget {
  const _FloatingLogOverlay({required this.child});

  final Widget child;

  @override
  State<_FloatingLogOverlay> createState() => _FloatingLogOverlayState();
}

enum _OverlaySheet { none, more }

class _FloatingLogOverlayState extends State<_FloatingLogOverlay> {
  final FloatingLogWindowController _window = FloatingLogWindowController();
  bool _windowOpen = false;
  _OverlaySheet _sheet = _OverlaySheet.none;
  String? _feedback;
  Timer? _feedbackTimer;

  Size _screen = Size.zero;
  EdgeInsets _padding = EdgeInsets.zero;

  bool get _suppressed =>
      appFullscreenActive.value || AndroidPipHelper.isPipActive.value;

  @override
  void initState() {
    super.initState();
    FloatingLogSettings.backHandler = _handleBack;
    appFullscreenActive.addListener(_onSuppressedChanged);
    AndroidPipHelper.isPipActive.addListener(_onSuppressedChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      RuntimeLogBuffer.instance.notifyConsumersAttached();
    });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    appFullscreenActive.removeListener(_onSuppressedChanged);
    AndroidPipHelper.isPipActive.removeListener(_onSuppressedChanged);
    if (identical(FloatingLogSettings.backHandler, _handleBack)) {
      FloatingLogSettings.backHandler = null;
    }
    _window.dispose();
    super.dispose();
  }

  void _onSuppressedChanged() {
    if (!mounted) return;
    if (_suppressed) {
      _sheet = _OverlaySheet.none;
      _windowOpen = false;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        RuntimeLogBuffer.instance.notifyConsumersAttached();
      });
    }
    setState(() {});
  }

  bool _handleBack() {
    if (!mounted) return false;
    if (_sheet != _OverlaySheet.none) {
      setState(() => _sheet = _OverlaySheet.none);
      return true;
    }
    if (_windowOpen) {
      _closeWindow();
      return true;
    }
    return false;
  }

  void _openWindow() {
    RuntimeLogBuffer.instance.clearUnread();
    setState(() => _windowOpen = true);
  }

  void _closeWindow() {
    if (!_windowOpen) return;
    setState(() {
      _sheet = _OverlaySheet.none;
      _windowOpen = false;
    });
  }

  void _showFeedback(String message) {
    _feedbackTimer?.cancel();
    setState(() => _feedback = message);
    _feedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  void _applyPreset(FloatingLogPreset preset) {
    if (_screen == Size.zero) return;
    _window
      ..applyPreset(preset, _screen, _padding)
      ..persist(_screen);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _screen = constraints.biggest;
        // 使用 viewPadding：iOS 底部手势条在父级 removePadding 或键盘
        // 消费 padding 后仍能作为悬浮层的稳定安全边界。
        _padding = MediaQuery.viewPaddingOf(context);
        return Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (!_suppressed && !_windowOpen)
              Positioned.fill(
                child: _FloatingLogFab(
                  screen: _screen,
                  padding: _padding,
                  onOpen: _openWindow,
                  onMenu: () {
                    setState(() {
                      _sheet = _sheet == _OverlaySheet.more
                          ? _OverlaySheet.none
                          : _OverlaySheet.more;
                    });
                  },
                ),
              ),
            if (!_suppressed && _windowOpen)
              FloatingLogWindow(
                controller: _window,
                screen: _screen,
                padding: _padding,
                onClose: _closeWindow,
                onShowMore: () {
                  setState(() => _sheet = _OverlaySheet.more);
                },
                onShutdown: () {
                  _closeWindow();
                  FloatingLogSettings.setEnabled(false);
                },
              ),
            if (_sheet != _OverlaySheet.none)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _sheet = _OverlaySheet.none),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.25),
                  ),
                ),
              ),
            if (_sheet != _OverlaySheet.none)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _MoreSheet(
                  controller: _window,
                  onClose: () => setState(() => _sheet = _OverlaySheet.none),
                  onPreset: _applyPreset,
                  onSwitchMode: () {
                    _window.switchMode(_screen, _padding);
                    setState(() {});
                  },
                  onPause: () {
                    RuntimeLogBuffer.instance.collectPaused =
                        !RuntimeLogBuffer.instance.collectPaused;
                    _showFeedback(
                      RuntimeLogBuffer.instance.collectPaused
                          ? '已暂停实时采集'
                          : '已恢复实时采集',
                    );
                    setState(() {});
                  },
                  onResetFilters: () {
                    _window.resetFilters();
                    _showFeedback('筛选条件已重置');
                  },
                  onShutdown: () {
                    _closeWindow();
                    FloatingLogSettings.setEnabled(false);
                  },
                ),
              ),
            if (_feedback != null)
              Positioned(
                left: 0,
                right: 0,
                top: _padding.top + 12,
                child: IgnorePointer(
                  child: Center(
                    child: Material(
                      color: Theme.of(
                        context,
                      ).colorScheme.inverseSurface.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Text(
                          _feedback!,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onInverseSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FloatingLogFab extends StatefulWidget {
  const _FloatingLogFab({
    required this.screen,
    required this.padding,
    required this.onOpen,
    required this.onMenu,
  });

  final Size screen;
  final EdgeInsets padding;
  final VoidCallback onOpen;
  final VoidCallback onMenu;

  @override
  State<_FloatingLogFab> createState() => _FloatingLogFabState();
}

class _FloatingLogFabState extends State<_FloatingLogFab> {
  static const double _size = 44;
  Offset _center = Offset.zero;
  Size _lastScreen = Size.zero;
  bool _ready = false;
  bool _dragging = false;
  bool _dimmed = false;
  Timer? _dimTimer;

  @override
  void initState() {
    super.initState();
    _startDimTimer();
  }

  @override
  void dispose() {
    _dimTimer?.cancel();
    super.dispose();
  }

  void _startDimTimer() {
    _dimTimer?.cancel();
    _dimTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_dragging) setState(() => _dimmed = true);
    });
  }

  void _resetDim() {
    _dimTimer?.cancel();
    if (_dimmed) setState(() => _dimmed = false);
    _startDimTimer();
  }

  void _ensurePosition() {
    if (_ready) return;
    _ready = true;
    List<double>? ratios;
    try {
      ratios = SettingPref.floatingLogFabPos;
    } catch (_) {
      // 无 Hive 的纯 Widget 测试使用默认位置。
    }
    _center = ratios == null
        ? Offset(
            widget.screen.width - widget.padding.right - 8 - _size / 2,
            widget.screen.height * 0.62,
          )
        : Offset(
            ratios[0] * widget.screen.width,
            ratios[1] * widget.screen.height,
          );
    _center = _clamp(_center);
  }

  Offset _clamp(Offset center) {
    return Offset(
      center.dx.clamp(
        widget.padding.left + 8 + _size / 2,
        widget.screen.width - widget.padding.right - 8 - _size / 2,
      ),
      center.dy.clamp(
        widget.padding.top + 8 + _size / 2,
        widget.screen.height - widget.padding.bottom - 8 - _size / 2,
      ),
    );
  }

  void _snap() {
    final leftGap = _center.dx - _size / 2 - widget.padding.left;
    final rightGap =
        widget.screen.width - widget.padding.right - (_center.dx + _size / 2);
    if (leftGap < 40 && leftGap <= rightGap) {
      _center = Offset(
        widget.padding.left + 8 + _size / 2,
        _center.dy,
      );
    } else if (rightGap < 40) {
      _center = Offset(
        widget.screen.width - widget.padding.right - 8 - _size / 2,
        _center.dy,
      );
    }
    _center = _clamp(_center);
  }

  void _persist() {
    if (widget.screen.width <= 0 || widget.screen.height <= 0) return;
    try {
      SettingPref.floatingLogFabPos = [
        (_center.dx / widget.screen.width).clamp(0, 1),
        (_center.dy / widget.screen.height).clamp(0, 1),
      ];
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    _ensurePosition();
    if (_lastScreen != Size.zero && _lastScreen != widget.screen) {
      _center = _clamp(
        Offset(
          _center.dx / _lastScreen.width * widget.screen.width,
          _center.dy / _lastScreen.height * widget.screen.height,
        ),
      );
    }
    _lastScreen = widget.screen;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        AnimatedPositioned(
          key: const ValueKey('floating.log.fab'),
          duration: _dragging
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          left: _center.dx - _size / 2 - 2,
          top: _center.dy - _size / 2 - 2,
          child: GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            onPanStart: (_) {
              _dragging = true;
              _resetDim();
            },
            onPanUpdate: (details) {
              setState(() => _center = _clamp(_center + details.delta));
            },
            onPanEnd: (_) {
              _dragging = false;
              setState(_snap);
              _persist();
              _resetDim();
            },
            onTap: () {
              _resetDim();
              widget.onOpen();
            },
            onLongPress: widget.onMenu,
            child: SizedBox(
              width: _size + 4,
              height: _size + 4,
              child: Opacity(
                opacity: _dragging
                    ? 1
                    : _dimmed
                    ? 0.35
                    : 0.88,
                child: Transform.scale(
                  scale: _dragging ? 1.06 : 1,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: _size,
                        height: _size,
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primary,
                          boxShadow: [
                            BoxShadow(
                              color: scheme.shadow.withValues(alpha: 0.28),
                              blurRadius: _dragging ? 12 : 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.terminal_rounded,
                          size: 20,
                          color: scheme.onPrimary,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: ValueListenableBuilder<int>(
                          valueListenable: RuntimeLogBuffer.instance.revision,
                          builder: (context, _, _) {
                            final count =
                                RuntimeLogBuffer.instance.unreadWarnError;
                            if (count == 0) return const SizedBox.shrink();
                            final hasError =
                                RuntimeLogBuffer.instance.unreadError > 0;
                            return Container(
                              constraints: const BoxConstraints(
                                minWidth: 16,
                                minHeight: 16,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasError
                                    ? scheme.error
                                    : scheme.tertiary,
                                border: Border.all(
                                  color: scheme.surface,
                                  width: 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                count > 99 ? '99+' : '$count',
                                style: TextStyle(
                                  fontSize: 8,
                                  fontWeight: FontWeight.w700,
                                  color: hasError
                                      ? scheme.onError
                                      : scheme.onTertiary,
                                ),
                              ),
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
        ),
      ],
    );
  }
}

class _MoreSheet extends StatelessWidget {
  const _MoreSheet({
    required this.controller,
    required this.onClose,
    required this.onPreset,
    required this.onSwitchMode,
    required this.onPause,
    required this.onResetFilters,
    required this.onShutdown,
  });

  final FloatingLogWindowController controller;
  final VoidCallback onClose;
  final ValueChanged<FloatingLogPreset> onPreset;
  final VoidCallback onSwitchMode;
  final VoidCallback onPause;
  final VoidCallback onResetFilters;
  final VoidCallback onShutdown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 6),
                  _section(context, '窗口形态'),
                  for (final preset in FloatingLogPreset.values)
                    if (preset != FloatingLogPreset.custom)
                      _row(
                        context,
                        _presetLabel(preset),
                        selected: controller.preset == preset,
                        onTap: () {
                          onPreset(preset);
                          onClose();
                        },
                      ),
                  _section(context, '显示'),
                  _row(
                    context,
                    controller.mode == FloatingLogMode.pro
                        ? '切换到精简模式'
                        : '切换到专业模式',
                    onTap: onSwitchMode,
                  ),
                  _section(context, '不透明度'),
                  _choiceRow(
                    context,
                    FloatingLogWindowController.opacityTiers
                        .map((value) => '${(value * 100).round()}%')
                        .toList(),
                    controller.opacityIdx,
                    controller.setOpacityIdx,
                  ),
                  _section(context, '字号'),
                  _choiceRow(
                    context,
                    const ['小', '中', '大'],
                    controller.fontIdx,
                    controller.setFontIdx,
                  ),
                  _section(context, '运行日志缓冲'),
                  _choiceRow(
                    context,
                    RuntimeLogBuffer.capacityTiers
                        .map((value) => '$value')
                        .toList(),
                    controller.bufferIdx,
                    controller.setBufferIdx,
                  ),
                  _section(context, '操作'),
                  _row(
                    context,
                    '重置筛选与跟随',
                    onTap: () {
                      onResetFilters();
                      onClose();
                    },
                  ),
                  _row(
                    context,
                    RuntimeLogBuffer.instance.collectPaused
                        ? '恢复实时采集'
                        : '暂停实时采集',
                    onTap: onPause,
                  ),
                  _row(
                    context,
                    '关闭悬浮日志',
                    danger: true,
                    onTap: onShutdown,
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _presetLabel(FloatingLogPreset preset) => switch (preset) {
    FloatingLogPreset.mini => '迷你条',
    FloatingLogPreset.half => '半屏',
    FloatingLogPreset.large => '大窗',
    FloatingLogPreset.full => '全屏',
    FloatingLogPreset.custom => '自定义',
  };

  Widget _section(BuildContext context, String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.outline,
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String title, {
    bool selected = false,
    bool danger = false,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          color: danger ? scheme.error : null,
        ),
      ),
      trailing: selected
          ? Icon(Icons.check_rounded, size: 17, color: scheme.primary)
          : null,
      onTap: onTap,
    );
  }

  Widget _choiceRow(
    BuildContext context,
    List<String> labels,
    int selected,
    ValueChanged<int> onSelected,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Wrap(
        spacing: 6,
        children: [
          for (var index = 0; index < labels.length; index++)
            ChoiceChip(
              label: Text(labels[index]),
              selected: selected == index,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(index),
            ),
        ],
      ),
    );
  }
}
