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
  /// 二级路由的 Scaffold 已经扣除系统底部安全区，因此这里返回 0；
  /// 主 Tab 在 extendBody 下才需要读取实际底栏高度。
  static double of(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    final isMainRoute = ModalRoute.of(context)?.settings.name == _mainRouteName;

    if (mainController == null ||
        !isMainRoute ||
        !mainController.useBottomNav.value) {
      return 0.0;
    }

    final _ = mainController.navStyleVersion.value;
    if (mainController.currentNavBarStyle == NavigationBarStyle.floating) {
      return 0.0;
    }
    return mainController.bottomContentInset;
  }

  /// 原生滚动内容的标准化尾部 padding。
  ///
  /// 二级/三级路由使用与播放设置一致的 [Style.safeSpace] 底部间距；
  /// 主 Tab 在此基础上再避让实际底栏高度。Web 页面不使用该方法，只预留
  /// [of] 返回的实际遮挡高度。
  static double contentPadding(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    final isMainRoute = ModalRoute.of(context)?.settings.name == _mainRouteName;
    if (mainController == null ||
        !isMainRoute ||
        !mainController.useBottomNav.value) {
      return Style.safeSpace;
    }

    return of(context) + Style.bottomContentSpacing;
  }
}
