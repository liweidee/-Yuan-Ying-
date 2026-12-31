import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

/// 为自定义底栏页面提供内容安全区。
///
/// 不缩小页面视口，也不修改 MediaQuery 安全区，只由滚动视图显式读取
/// 并增加内容底部 padding。壁纸模式下内容仍可从底栏后方经过，同时最后
/// 一项可以完整滚动到底栏上方。
///
/// Scaffold(extendBody: true) 会把 body 的 MediaQuery.padding.bottom
/// 设置为运行时实际底栏高度；该值包含 iOS Home Indicator 安全区。
class BottomBarContentInsets extends StatelessWidget {
  const BottomBarContentInsets({
    super.key,
    required this.style,
    required this.child,
  });

  final NavigationBarStyle style;
  final Widget child;

  static double of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_BottomBarContentInsetScope>()
            ?.bottomInset ??
        0.0;
  }

  static double systemBottomOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_BottomBarContentInsetScope>()
            ?.systemBottom ??
        0.0;
  }

  /// 模块自有底栏后的统一尾部留白。
  ///
  /// 固定底栏已经包含系统安全区，因此只加 12dp 视觉间距；悬浮底栏不占
  /// 固定布局，取系统底部安全区与 12dp 的较大值，不额外叠加。
  static double contentPadding(BuildContext context) {
    final bottomInset = of(context);
    if (bottomInset > 0) {
      return bottomInset + Style.bottomContentSpacing;
    }
    return math.max(
      systemBottomOf(context),
      Style.bottomContentSpacing,
    );
  }

  static EdgeInsets addToPadding(
    BuildContext context,
    EdgeInsets padding,
  ) {
    return padding.copyWith(bottom: contentPadding(context));
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    if (style == NavigationBarStyle.floating) {
      return _BottomBarContentInsetScope(
        bottomInset: 0,
        systemBottom: mediaQuery.viewPadding.bottom,
        child: child,
      );
    }

    // 使用 Scaffold 实测后注入 body 的 padding，而不是手算底栏高度。
    // 这样 iOS Home Indicator、系统导航区和文本布局造成的实际高度差
    // 都会原样进入内容避让值。
    final bottomInset = mediaQuery.padding.bottom;
    return _BottomBarContentInsetScope(
      bottomInset: bottomInset,
      systemBottom: mediaQuery.viewPadding.bottom,
      child: child,
    );
  }
}

class _BottomBarContentInsetScope extends InheritedWidget {
  const _BottomBarContentInsetScope({
    required this.bottomInset,
    required this.systemBottom,
    required super.child,
  });

  final double bottomInset;
  final double systemBottom;

  @override
  bool updateShouldNotify(_BottomBarContentInsetScope oldWidget) {
    return bottomInset != oldWidget.bottomInset ||
        systemBottom != oldWidget.systemBottom;
  }
}
