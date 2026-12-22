import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';

/// 小程序页面统一的底部滚动安全距离。
abstract final class HikerPageInsets {
  /// 固定底栏后的额外内容间距。
  ///
  /// 只有真正有固定底部导航/操作栏时才追加；桌面端、悬浮底栏以及只有
  /// 系统手势区的页面都不额外留白。
  static const double contentSpacing = Style.safeSpace;

  /// 可滚动内容的底部 padding。
  ///
  /// - 独立设置类路由：与设置/关于页一致，固定 12dp。
  /// - 主壳内固定底栏：使用 MainController 实测底栏高度 + 12dp。
  /// - 主壳内悬浮底栏：只保留系统底部安全区，不追加 12dp。
  /// - 主壳内小程序二级页/详情页隐藏全局底栏：只保留系统底部安全区，
  ///   不追加 12dp；桌面端为 0。
  /// - 桌面端主壳：没有底栏与安全区，为 0。
  /// - 自带固定操作栏并使用 `Scaffold(extendBody: true)` 的页面：
  ///   使用操作栏基础高度 + 系统安全区 + 12dp。
  static double scrollBottom(
    BuildContext context, {
    double fixedBarHeight = 0,
  }) {
    // 独立设置类路由没有主壳底部导航，沿用设置页/关于页的全局规范：
    // 桌面与移动端都只保留 12dp 标准尾部间距，不再叠加系统安全区。
    final route = ModalRoute.of(context);
    if (fixedBarHeight <= 0 && route != null && !route.isFirst) {
      return MainBottomBarInsets.standaloneContentPadding;
    }
    return resolve(
      mainBarInset: MainBottomBarInsets.of(context),
      systemBottom: MediaQuery.viewPaddingOf(context).bottom,
      fixedBarHeight: fixedBarHeight,
    );
  }

  static double resolve({
    required double mainBarInset,
    required double systemBottom,
    double fixedBarHeight = 0,
  }) {
    if (fixedBarHeight > 0) {
      return fixedBarHeight + systemBottom + contentSpacing;
    }
    if (mainBarInset > 0) {
      return mainBarInset + contentSpacing;
    }
    return systemBottom;
  }

  static EdgeInsets addToPadding(
    BuildContext context,
    EdgeInsets padding, {
    double fixedBarHeight = 0,
  }) {
    return padding.copyWith(
      bottom:
          padding.bottom +
          scrollBottom(
            context,
            fixedBarHeight: fixedBarHeight,
          ),
    );
  }
}
