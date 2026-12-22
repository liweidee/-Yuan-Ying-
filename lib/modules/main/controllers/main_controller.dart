// lib/modules/main/controllers/main_controller.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/models/common/bar_hide_type.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/modules/live/controllers/live_controller.dart';
import 'package:yuanying/modules/browser/controllers/browser_chrome.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/utils/storage_manager.dart';

class MainController extends GetxController {
  // ===== 导航配置 =====
  late List<NavigationBarType> navigationBars = List<NavigationBarType>.of(
    navigationBarDisplayOrder,
  );

  // ===== 状态管理 =====
  final RxInt selectedIndex = 0.obs;
  final RxBool useBottomNav = true.obs;

  // ===== 顶部栏 Instant 模式专用状态 =====
  final RxBool showTopBar = true.obs;

  // ===== 底部栏 Instant 模式专用状态 =====
  final RxBool showBottomBar = true.obs;

  // ===== 同步模式共享偏移 =====
  final RxDouble barOffset = 0.0.obs;

  // ===== 底栏收齐设置 =====
  final RxBool hideBottomBar = SettingPref.hideBottomBar.obs;
  BarHideType get barHideType => SettingPref.barHideType;

  // ===== 顶部栏收齐设置 =====
  final RxBool hideTopBar = SettingPref.hideTopBar.obs;

  // ===== 返回时直接退出 =====
  bool directExitOnBack = SettingPref.directExitOnBack;

  bool get isInstantMode => barHideType == BarHideType.instant;

  final RxInt navStyleVersion = 0.obs;

  final RxDouble bottomBarHeight = 56.0.obs;

  bool get needsCorrection => hideTopBar.value;

  /// 非首页主 Tab 内容需要避让的移动端底栏高度。
  ///
  /// 非首页底栏不参与滚动收齐，因此该值不能受 hideBottomBar 开关影响。
  /// 桌面端导航在左侧；全屏或悬浮底栏不需要增加内容尾部间距。
  double get bottomContentInset {
    // 让读取该值的 Obx 同时跟随底栏样式变化。
    final _ = navStyleVersion.value;
    if (!useBottomNav.value ||
        isWebFullscreen.value ||
        isBrowserFullscreen.value ||
        (isHikerSecondaryPageVisible.value &&
            selectedIndex.value >= 0 &&
            selectedIndex.value < navigationBars.length &&
            navigationBars[selectedIndex.value] == NavigationBarType.hiker) ||
        currentNavBarStyle == NavigationBarStyle.floating) {
      return 0.0;
    }
    return bottomBarHeight.value;
  }

  /// 首页底栏会随首页滚动收齐，继续沿用首页原有的开关判断。
  double get homeBottomContentInset {
    final _ = navStyleVersion.value;
    if (!useBottomNav.value ||
        isWebFullscreen.value ||
        isBrowserFullscreen.value ||
        hideBottomBar.value ||
        currentNavBarStyle == NavigationBarStyle.floating) {
      return 0.0;
    }
    return bottomBarHeight.value;
  }

  // ============================================================
  // Web Tab 全屏状态（供 MainPage 隐藏/恢复导航栏）
  // ============================================================
  final RxBool isWebFullscreen = false.obs;
  final RxBool isBrowserFullscreen = false.obs;
  final RxBool isHikerSecondaryPageVisible = false.obs;

  /// 直播 Tab 当前是否显示从屏幕顶部铺底的黑色视频舞台。
  /// 主壳据此把状态栏图标切为浅色，其它直播状态仍跟随应用主题。
  final RxBool isLiveBlackStageVisible = false.obs;

  void setLiveBlackStageVisible(bool value) {
    if (isLiveBlackStageVisible.value == value) return;
    isLiveBlackStageVisible.value = value;
  }

  /// 幂等设置；只有真正发生变化时才写入，避免 Worker 循环触发。
  void setWebFullscreen(bool value) {
    if (isWebFullscreen.value == value) return;
    isWebFullscreen.value = value;
  }

  void setBrowserFullscreen(bool value) {
    if (isBrowserFullscreen.value == value) return;
    isBrowserFullscreen.value = value;
  }

  /// 小程序二级页/详情页在移动端需要隐藏全局底栏。
  void setHikerSecondaryPageVisible(bool value) {
    if (isHikerSecondaryPageVisible.value == value) return;
    isHikerSecondaryPageVisible.value = value;
  }

  // ============================================================
  // 获取直播 Tab 的索引
  // ============================================================

  int get liveTabIndex {
    for (int i = 0; i < navigationBars.length; i++) {
      if (navigationBars[i] == NavigationBarType.live) {
        return i;
      }
    }
    return -1;
  }

  // ============================================================
  // 通知 LiveController
  // ============================================================

  void _notifyLiveController({required bool pause}) {
    try {
      final LiveController liveController = Get.find<LiveController>(
        tag: 'live',
      );
      if (pause) {
        liveController.pauseBySystem();
      } else {
        liveController.resumeBySystem();
      }
    } catch (_) {
      // LiveController 未注册，静默忽略
    }
  }

  // ============================================================

  void setNavBarConfig({bool preserveSelection = false}) {
    final previousType =
        preserveSelection &&
            selectedIndex.value >= 0 &&
            selectedIndex.value < navigationBars.length
        ? navigationBars[selectedIndex.value]
        : null;
    final List<int>? savedSort = SettingPref.navBarSort;
    final List<dynamic>? rawSeen = StorageManager.getSetting<List>(
      SettingBoxKey.navBarSeenValues,
    );
    final Set<int>? seenSet = rawSeen?.whereType<int>().toSet();
    navigationBars = resolveNavigationBarOrder(
      savedSort: savedSort,
      seenIndices: seenSet,
    );
    // 设置不可隐藏，但保留用户配置的位置。
    if (!navigationBars.contains(NavigationBarType.setting)) {
      navigationBars.add(NavigationBarType.setting);
    }
    if (savedSort != null) {
      final savedIndices = savedSort.toSet();
      final hasNewValue = navigationBars.any(
        (value) => !savedIndices.contains(value.index),
      );
      final normalized = navigationBars.map((e) => e.index).toList();
      final needsNormalization =
          normalized.length != savedSort.length ||
          [
            for (var i = 0; i < normalized.length; i++)
              normalized[i] != savedSort[i],
          ].any((different) => different);
      if (hasNewValue || rawSeen == null || needsNormalization) {
        SettingPref.navBarSort = normalized;
        StorageManager.setSetting(
          SettingBoxKey.navBarSeenValues,
          NavigationBarType.values.map((e) => e.index).toList(),
        );
      }
    }

    final targetPage =
        previousType != null && navigationBars.contains(previousType)
        ? previousType
        : SettingPref.defaultHomePage;
    final index = navigationBars.indexOf(targetPage);
    selectedIndex.value = index >= 0 ? index : 0;
  }

  @override
  void onInit() {
    super.onInit();
    setNavBarConfig();
    _updateUseBottomNav();
    barOffset.value = 0.0;
    showBottomBar.value = true;
    showTopBar.value = true;
  }

  void updateUseBottomNav({double? width, double? height}) {
    _updateUseBottomNav(width: width, height: height);
  }

  void _updateUseBottomNav({double? width, double? height}) {
    if (width != null && height != null) {
      useBottomNav.value = _isPortrait(width, height);
    } else {
      final context = Get.context;
      if (context != null) {
        final size = MediaQuery.sizeOf(context);
        useBottomNav.value = _isPortrait(size.width, size.height);
      } else {
        useBottomNav.value = true;
      }
    }
  }

  bool _isPortrait(double width, double height) {
    return width < 600 || height >= width;
  }

  // ============================================================
  // switchPage：添加直播通知
  // ============================================================

  void switchPage(int index) {
    if (selectedIndex.value == index) return;

    final int oldIndex = selectedIndex.value;
    final int liveIdx = liveTabIndex;

    // 如果从直播 Tab 切出去 → 暂停直播
    if (liveIdx != -1 && oldIndex == liveIdx) {
      _notifyLiveController(pause: true);
    }
    if (oldIndex >= 0 &&
        oldIndex < navigationBars.length &&
        navigationBars[oldIndex] == NavigationBarType.browser) {
      BrowserChrome.pauseMediaHandler?.call();
    }

    selectedIndex.value = index;
    // 收齐状态属于当前页面，切换 Tab 时恢复可见，避免首页状态带到
    // 不参与滚动收齐的直播、Web、下载、文件等页面。
    barOffset.value = 0.0;
    showBottomBar.value = true;

    // 切换 Tab 时退出 Web 全屏
    //   放在 selectedIndex 之后，避免 WebTabPage 可见时顶栏闪烁。
    setWebFullscreen(false);
    setBrowserFullscreen(false);

    // 如果切到直播 Tab → 恢复直播（仅当用户没有手动暂停时）
    if (liveIdx != -1 && index == liveIdx) {
      _notifyLiveController(pause: false);
    }
  }

  int indexOfNavigationBarType(NavigationBarType type) {
    return navigationBars.indexOf(type);
  }

  // ============================================================

  NavigationBarStyle get currentNavBarStyle => SettingPref.navigationBarStyle;

  void refreshNavBarStyle() {
    navStyleVersion.value++;
  }

  void refreshHideBottomBar() {
    final next = SettingPref.hideBottomBar;
    if (hideBottomBar.value == next) return;

    hideBottomBar.value = next;
    // 开启或关闭收齐都从可见状态开始，避免复用上一次的隐藏偏移。
    barOffset.value = 0.0;
    showBottomBar.value = true;
  }

  void refreshHideTopBar() {
    hideTopBar.value = SettingPref.hideTopBar;
    if (!hideTopBar.value) {
      barOffset.value = 0.0;
    }
  }
}
