import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/hiker/views/hiker_miniapp_settings_page.dart';
import 'package:yuanying/modules/setting/views/extra_setting_page.dart';

/// 小程序专用设置与源影应用设置的路由边界。
abstract final class HikerSystemNavigator {
  static const String appNavigationPrefix = 'hiker://app@';

  static NavigationBarType? appNavigationTypeFromUrl(String url) {
    if (!url.startsWith(appNavigationPrefix)) return null;
    final raw = url
        .substring(appNavigationPrefix.length)
        .split('#')
        .first
        .split('?')
        .first
        .trim();
    if (raw.isEmpty) return null;
    final normalized = raw.toLowerCase();
    return switch (normalized) {
      'home' || '首页' || '影视首页' => NavigationBarType.home,
      'live' || '直播' => NavigationBarType.live,
      'web' => NavigationBarType.web,
      'browser' || '浏览' || '浏览器' || '内置浏览器' => NavigationBarType.browser,
      'localfile' || '本地文件' || '文件' => NavigationBarType.localFile,
      'download' || '下载' => NavigationBarType.download,
      'lab' || '实验室' => NavigationBarType.lab,
      'setting' || '设置' || '应用设置' => NavigationBarType.setting,
      'hiker' || '小程序' || '小程序工作台' => NavigationBarType.hiker,
      _ => null,
    };
  }

  /// 切换源影主模块；对应模块未启用时返回 false，由调用方明确提示用户。
  static bool openAppNavigation(
    NavigationBarType type, {
    MainController? mainController,
  }) {
    final main =
        mainController ??
        (Get.isRegistered<MainController>()
            ? Get.find<MainController>()
            : null);
    if (main == null) return false;
    final index = main.indexOfNavigationBarType(type);
    if (index < 0) return false;
    main.switchPage(index);
    return true;
  }

  static Future<T?> openMiniProgramSettings<T>() async {
    final dynamic result;
    if (_hasRoute(AppPages.hikerMiniSettings)) {
      // AppPages 注册的是 dynamic GetPageRoute；这里不能用 T 作为路由泛型，
      // 否则真实路由表会在 Navigator 入栈时发生 Route<dynamic> → Route<T> 转型异常。
      result = await Get.toNamed<dynamic>(AppPages.hikerMiniSettings);
    } else {
      result = await Get.to<dynamic>(
        () => const HikerMiniProgramSettingsPage(),
      );
    }
    if (result == null) return null;
    return result is T ? result : null;
  }

  static Future<void> openAppSettings({bool advanced = false}) async {
    if (openAppNavigation(NavigationBarType.setting)) {
      Get.until((route) => route.isFirst);
    } else {
      Get.toNamed<void>(AppPages.setting);
    }
    if (advanced) {
      await Get.to<dynamic>(() => const ExtraSettingPage());
    }
  }

  static bool _hasRoute(String name) =>
      Get.routeTree.routes.any((route) => route.name == name);
}
