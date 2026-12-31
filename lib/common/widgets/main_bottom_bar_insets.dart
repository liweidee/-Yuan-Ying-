import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';

/// 主 Shell 向当前主 Tab 页面显式提供的底部布局数据。
///
/// [fixedBarHeight] 是真正占据布局空间并覆盖内容的主底栏总高度，已经包含
/// 系统底部安全区；悬浮底栏、收起状态、全屏隐藏和无底栏时均为 0。
/// [systemBottom] 是 Shell 所在移动界面的系统底部安全区；桌面 Shell 为 0。
class MainBottomBarInsetsScope extends InheritedWidget {
  const MainBottomBarInsetsScope({
    super.key,
    required this.fixedBarHeight,
    required this.systemBottom,
    required super.child,
  }) : assert(fixedBarHeight >= 0),
       assert(systemBottom >= 0);

  final double fixedBarHeight;
  final double systemBottom;

  @override
  bool updateShouldNotify(MainBottomBarInsetsScope oldWidget) {
    return fixedBarHeight != oldWidget.fixedBarHeight ||
        systemBottom != oldWidget.systemBottom;
  }
}

/// 主底栏、系统安全区和滚动尾距的唯一计算入口。
///
/// 页面类型由 [MainBottomBarInsetsScope] 显式声明，不再通过路由名称、
/// `isFirst` 或控制器注册状态猜测，避免匿名路由和嵌套路由误判。
abstract final class MainBottomBarInsets {
  static MainBottomBarInsetsScope? _scopeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<MainBottomBarInsetsScope>();
  }

  /// 当前主 Tab 真正需要避让的固定底栏总高度。
  ///
  /// 固定底栏高度已经包含系统底部安全区；悬浮底栏和隐藏底栏返回 0。
  /// 独立二级/三级路由不在主 Shell 作用域内，因此固定返回 0。
  static double fixedBarHeightOf(BuildContext context) {
    return _scopeOf(context)?.fixedBarHeight ?? 0.0;
  }

  /// 当前页面需要避让的底部遮挡。
  ///
  /// 固定底栏返回底栏总高度（不附带视觉间距）；悬浮底栏、无固定底栏和
  /// 独立路由只返回系统底部安全区；桌面端为 0。该值只用于 WebView 视口、
  /// FAB 等几何避让，不包含列表的视觉呼吸间距。
  static double of(BuildContext context) {
    final fixedBarHeight = fixedBarHeightOf(context);
    return fixedBarHeight > 0 ? fixedBarHeight : systemBottomOf(context);
  }

  /// 当前宿主环境中真实的系统底部安全区。
  ///
  /// 主 Shell 使用构建时读取的物理 `viewPadding.bottom`；独立路由直接读取
  /// 当前页面的 `viewPadding.bottom`。桌面端没有底部安全区时为 0。
  static double systemBottomOf(BuildContext context) {
    final scope = _scopeOf(context);
    if (scope != null) return scope.systemBottom;
    return MediaQuery.maybeOf(context)?.viewPadding.bottom ?? 0.0;
  }

  /// 主 Tab 原生滚动内容的标准化尾部 padding。
  ///
  /// - 固定底栏：底栏总高度（已含系统安全区）+ 12dp；
  /// - 悬浮底栏、全屏/隐藏底栏：系统底部安全区与 12dp 取较大值；
  /// - 桌面端没有系统安全区时仅保留 12dp 视觉尾距，不模拟移动底栏。
  ///
  /// Web 页面只避让底栏本体时使用 [of]，不要使用该方法。
  static double contentPadding(BuildContext context) {
    final fixedBarHeight = fixedBarHeightOf(context);
    if (fixedBarHeight > 0) {
      return fixedBarHeight + Style.bottomContentSpacing;
    }
    return math.max(
      systemBottomOf(context),
      Style.bottomContentSpacing,
    );
  }

  /// 没有主 Shell 固定底栏的独立二级/三级路由使用的滚动尾距。
  ///
  /// 移动端保留真实系统底部安全区，确保 iOS Home Indicator / Android 手势区
  /// 不遮挡最后一项；桌面端没有系统安全区时保留 12dp 视觉尾距。该方法不读取
  /// 主底栏高度，也不会在已有系统安全区上额外叠加 12dp。
  static double standaloneContentPadding(BuildContext context) {
    return math.max(
      systemBottomOf(context),
      Style.bottomContentSpacing,
    );
  }
}
