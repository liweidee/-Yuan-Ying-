import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';

/// 主入口页面的底部栏视觉避让值。
abstract final class MainBottomBarInsets {
  static const String _mainRouteName = '/';

  /// 独立设置、管理、帮助等非主路由页面的固定标准尾部留白。
  ///
  /// 独立页面没有主 Shell 底部导航，桌面端和移动端都只保留
  /// [Style.safeSpace]，不得读取主底栏高度或叠加系统安全区。
  static const double standaloneContentPadding = Style.safeSpace;

  /// 当前页面是否真正位于主 Shell 的首路由内。
  ///
  /// 匿名跳转（如 `Get.to`）可能没有独立的路由名称，不能只比较
  /// [ModalRouteSettings.name]，否则独立页面会误叠加主底栏高度。
  static bool _isMainShellRoute(BuildContext context) {
    final route = ModalRoute.of(context);
    return route != null &&
        route.isFirst &&
        route.settings.name == _mainRouteName;
  }

  /// 内容需要避开的底部区域高度。
  ///
  /// 二级路由的 Scaffold 已经扣除系统底部安全区，因此这里返回 0；
  /// 主 Tab 在 extendBody 下才需要读取实际底栏高度。
  static double of(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;

    if (mainController == null ||
        !_isMainShellRoute(context) ||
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
  /// 主 Tab 避让实际底栏高度并保留 [Style.bottomContentSpacing]；
  /// 非主路由固定使用 [standaloneContentPadding]。独立设置/管理/帮助页
  /// 应直接使用 [standaloneContentPadding]，不要依赖路由名称动态推断。
  /// Web 页面不使用该方法，只预留 [of] 返回的实际遮挡高度。
  static double contentPadding(BuildContext context) {
    final mainController = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    if (mainController == null ||
        !_isMainShellRoute(context) ||
        !mainController.useBottomNav.value) {
      return standaloneContentPadding;
    }

    return of(context) + Style.bottomContentSpacing;
  }
}
