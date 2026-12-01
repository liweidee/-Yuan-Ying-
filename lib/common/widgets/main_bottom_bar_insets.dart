import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';

/// 主入口页面的底部栏视觉避让值。
abstract final class MainBottomBarInsets {
  static const String _mainRouteName = '/';

  /// 内容需要避开的底部区域高度。
  ///
  /// 悬浮底栏按覆盖式设计不占用内容高度；桌面端和独立路由只避让
  /// 系统底部安全区。
  static double of(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    final isMainRoute = ModalRoute.of(context)?.settings.name == _mainRouteName;

    if (mainController == null ||
        !isMainRoute ||
        !mainController.useBottomNav.value) {
      return MediaQuery.paddingOf(context).bottom;
    }

    final _ = mainController.navStyleVersion.value;
    if (mainController.currentNavBarStyle == NavigationBarStyle.floating) {
      return 0.0;
    }
    return mainController.bottomContentInset;
  }

  /// 原生滚动内容的标准化尾部 padding。
  static double contentPadding(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    final _ = mainController?.navStyleVersion.value;
    final isFloatingMainBar =
        mainController != null &&
        ModalRoute.of(context)?.settings.name == _mainRouteName &&
        mainController.useBottomNav.value &&
        mainController.currentNavBarStyle == NavigationBarStyle.floating;
    if (isFloatingMainBar) return 0.0;

    return of(context) + Style.bottomContentSpacing;
  }
}
