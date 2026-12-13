import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';

/// 小程序页面统一的底部滚动安全距离。
abstract final class HikerPageInsets {
  /// 非悬浮底栏后的固定内容间距。
  static const double contentSpacing = Style.safeSpace;

  /// 可滚动内容的底部 padding。
  ///
  /// - 主 Tab：使用 MainController 实测的非悬浮底栏高度，该高度已包含
  ///   iOS Home Indicator。
  /// - 二级页面：保留系统底部安全区。
  /// - 自带固定操作栏并使用 `Scaffold(extendBody: true)` 的页面：
  ///   使用操作栏基础高度 + 系统安全区。
  /// 所有情况最后再加固定的 12 逻辑像素。
  static double scrollBottom(
    BuildContext context, {
    double fixedBarHeight = 0,
  }) {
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
    final bottomBarInset = fixedBarHeight > 0
        ? fixedBarHeight + systemBottom
        : mainBarInset > 0
        ? mainBarInset
        : systemBottom;
    return bottomBarInset + contentSpacing;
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
