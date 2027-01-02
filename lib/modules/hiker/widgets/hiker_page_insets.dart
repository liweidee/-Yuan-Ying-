import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';

/// 小程序页面统一的底部滚动安全距离。
abstract final class HikerPageInsets {
  /// 滚动内容与底部边界之间的最小视觉间距。
  static const double contentSpacing = Style.safeSpace;

  /// 可滚动内容的底部 padding。
  ///
  /// - 独立设置/管理/帮助路由：系统底部安全区与 12dp 取较大值。
  /// - 主壳内固定底栏：使用 MainController 实测底栏高度 + 12dp。
  /// - 主壳内悬浮底栏：系统底部安全区与 12dp 取较大值。
  /// - 主壳内小程序二级页/详情页隐藏全局底栏：系统底部安全区与 12dp
  ///   取较大值。
  /// - 桌面端主壳：没有系统安全区时保留 12dp 视觉尾距。
  /// - 自带固定操作栏并使用 `Scaffold(extendBody: true)` 的页面：
  ///   使用操作栏基础高度 + 系统安全区 + 12dp。
  static double scrollBottom(
    BuildContext context, {
    double fixedBarHeight = 0,
  }) {
    return resolve(
      mainBarInset: MainBottomBarInsets.fixedBarHeightOf(context),
      systemBottom: MainBottomBarInsets.systemBottomOf(context),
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
    return math.max(systemBottom, contentSpacing);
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
