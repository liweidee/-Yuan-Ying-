import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';

/// 让底部弹窗默认使用内容高度，内容足够时统一为屏幕的 60%。
///
/// 内容超过最大高度时由内部滚动区域消费，不会为了凑高度制造空白。
class AdaptiveBottomSheetSize extends StatefulWidget {
  const AdaptiveBottomSheetSize({super.key, required this.child});

  final Widget child;

  @override
  State<AdaptiveBottomSheetSize> createState() =>
      _AdaptiveBottomSheetSizeState();
}

class _AdaptiveBottomSheetSizeState extends State<AdaptiveBottomSheetSize> {
  final GlobalKey _contentKey = GlobalKey();
  double? _height;
  double? _screenHeight;
  bool _measureScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextScreenHeight = MediaQuery.sizeOf(context).height;
    if (_screenHeight != nextScreenHeight) {
      _screenHeight = nextScreenHeight;
      _height = null;
      _scheduleMeasure();
    }
  }

  @override
  void didUpdateWidget(covariant AdaptiveBottomSheetSize oldWidget) {
    super.didUpdateWidget(oldWidget);
    _height = null;
    _scheduleMeasure();
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || box.size.height <= 0) return;

      final screenHeight = _screenHeight ?? MediaQuery.sizeOf(context).height;
      final preferred =
          screenHeight * BottomSheetLayout.sheetInitialHeightFactor;
      final measured = box.size.height;
      final target = measured >= preferred ? preferred : measured;
      if (_height == null || (_height! - target).abs() > 0.5) {
        setState(() => _height = target);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = screenHeight * BottomSheetLayout.maxHeightFactor;
    _scheduleMeasure();

    Widget content = KeyedSubtree(key: _contentKey, child: widget.child);
    if (_height != null) {
      content = SizedBox(height: _height, child: content);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Opacity(opacity: _height == null ? 0 : 1, child: content),
    );
  }
}
