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
  /// - 主 Tab：使用 MainController 实测的非悬浮底栏高度，该高度已包含
  ///   iOS Home Indicator。
  /// - 二级页面：保留系统底部安全区。
  /// - 自带固定操作栏并使用 `Scaffold(extendBody: true)` 的页面：
  ///   使用操作栏基础高度 + 系统安全区。
  /// 固定底栏：底栏高度 + 12；仅有系统底部安全区：只保留安全区；
  /// 桌面端没有底栏也没有安全区，因此为 0。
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
