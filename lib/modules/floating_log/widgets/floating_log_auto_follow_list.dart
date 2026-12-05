import 'package:flutter/material.dart';

/// 反向日志列表：offset=0 为最新。用户上滑后暂停跟随，并通过底部提示
/// 告知新增条数。该组件只处理显示状态，不改日志缓冲。
class FloatingLogAutoFollowList extends StatefulWidget {
  const FloatingLogAutoFollowList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.following,
    required this.onFollowingChanged,
    this.padding = const EdgeInsets.symmetric(vertical: 2),
    this.empty,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool following;
  final ValueChanged<bool> onFollowingChanged;
  final EdgeInsets padding;
  final Widget? empty;

  @override
  State<FloatingLogAutoFollowList> createState() =>
      _FloatingLogAutoFollowListState();
}

class _FloatingLogAutoFollowListState extends State<FloatingLogAutoFollowList> {
  final ScrollController _scroll = ScrollController();
  int _lastCount = 0;
  int _pausedAtCount = 0;

  @override
  void initState() {
    super.initState();
    _lastCount = widget.itemCount;
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant FloatingLogAutoFollowList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.following && widget.itemCount != _lastCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
    }
    if (oldWidget.following && !widget.following) {
      _pausedAtCount = _lastCount;
    }
    if (!oldWidget.following && widget.following) {
      _pausedAtCount = widget.itemCount;
    }
    _lastCount = widget.itemCount;
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atLatest = _scroll.offset <= 4;
    if (!atLatest && widget.following) {
      widget.onFollowingChanged(false);
    }
  }

  void _backToLatest() {
    widget.onFollowingChanged(true);
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount == 0) {
      return widget.empty ?? const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final newCount = widget.following
        ? 0
        : (widget.itemCount - _pausedAtCount).clamp(0, 1 << 30);
    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          reverse: true,
          padding: widget.padding,
          itemCount: widget.itemCount,
          itemBuilder: widget.itemBuilder,
        ),
        if (newCount > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 6,
            child: Center(
              child: Material(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: _backToLatest,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.arrow_downward_rounded,
                          size: 13,
                          color: scheme.onPrimary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '$newCount 条新日志',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onPrimary,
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
