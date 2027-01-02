import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:get/get.dart';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:yuanying/common/assets.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/main/widgets/mobile_more_navigation_sheet.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/modules/setting/controllers/bg_config_controller.dart';
import 'package:yuanying/common/widgets/floating_navigation_bar.dart';
import 'package:yuanying/common/widgets/lazy_keep_alive_indexed_stack.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/browser/controllers/browser_chrome.dart';

const Set<NavigationBarType> persistentMainNavigationTypes =
    <NavigationBarType>{
      NavigationBarType.browser,
      NavigationBarType.hiker,
    };

/// 主壳 Scaffold 是否让当前 Tab 的内容从屏幕 y=0 开始绘制。
///
/// iOS FlutterViewController 本身覆盖整个屏幕，只要主壳不把 body 排到
/// 状态栏下方，Hiker 详情、直播黑底和全屏 WebView 才能真实绘制到刘海区域。
/// 各页面仍通过 MediaQuery.padding.top 保留可交互内容的安全距离。
@visibleForTesting
bool mainPageExtendsBodyBehindAppBar({
  required bool wallpaperActive,
  required NavigationBarType selectedBar,
  bool webFullscreen = false,
  bool liveMobileStage = true,
}) {
  return selectedBar == NavigationBarType.hiker ||
      (selectedBar == NavigationBarType.live && liveMobileStage) ||
      (selectedBar == NavigationBarType.web && webFullscreen) ||
      (selectedBar == NavigationBarType.cloud &&
          defaultTargetPlatform == TargetPlatform.iOS) ||
      (wallpaperActive &&
          (selectedBar == NavigationBarType.web ||
              selectedBar == NavigationBarType.browser));
}

@visibleForTesting
bool mainPageHidesBottomNavigation({
  required bool webFullscreen,
  required bool browserFullscreen,
  required NavigationBarType selectedBar,
  required bool hikerSecondaryPageVisible,
}) {
  return webFullscreen ||
      browserFullscreen ||
      (selectedBar == NavigationBarType.hiker && hikerSecondaryPageVisible);
}

/// 计算主 Shell 当前需要向内容避让的固定底栏总高度。
///
/// 底栏高度包含设备系统安全区；悬浮、全屏/隐藏、桌面布局以及首页开启
/// 滚动收齐时均返回 0。收齐开关只影响首页，不得影响其他主 Tab。
@visibleForTesting
double mainPageFixedBottomBarHeight({
  required bool useBottomNav,
  required bool hideMainBottomBar,
  required bool isHome,
  required bool homeCollapseEnabled,
  required NavigationBarStyle style,
  required double systemBottom,
}) {
  if (!useBottomNav ||
      hideMainBottomBar ||
      style == NavigationBarStyle.floating ||
      (isHome && homeCollapseEnabled)) {
    return 0;
  }
  return style.baseHeight + systemBottom.clamp(0.0, double.infinity).toDouble();
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});
  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  late final MainController _controller;

  @override
  void initState() {
    super.initState();
    _controller = Get.put(MainController());
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    _controller.updateUseBottomNav(width: size.width, height: size.height);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final padding = MediaQuery.viewPaddingOf(context);

    // PopScope 移入 Obx 内部：让 canPop / onPopInvoked 能随
    //   selectedIndex 与 isWebFullscreen 变化实时刷新。
    return Obx(() {
      final _ = _controller.navStyleVersion.value;

      if (Get.isRegistered<BgConfigController>()) {
        final _ = Get.find<BgConfigController>().version.value;
      }
      final bgActive = SettingPref.bgActive;

      final useBottomNav = _controller.useBottomNav.value;
      final selectedIndex = _controller.selectedIndex.value;
      final navigationBars = _controller.navigationBars;
      final isWebFullscreen = _controller.isWebFullscreen.value;
      final isBrowserFullscreen = _controller.isBrowserFullscreen.value;
      final isAnyFullscreen = isWebFullscreen || isBrowserFullscreen;
      final selectedBar = navigationBars[selectedIndex];
      final hideMainBottomBar = mainPageHidesBottomNavigation(
        webFullscreen: isWebFullscreen,
        browserFullscreen: isBrowserFullscreen,
        selectedBar: selectedBar,
        hikerSecondaryPageVisible:
            _controller.isHikerSecondaryPageVisible.value,
      );
      final liveMobileStage = MediaQuery.sizeOf(context).width <= 800;
      final liveOverBlack =
          selectedBar == NavigationBarType.live &&
          liveMobileStage &&
          _controller.isLiveBlackStageVisible.value;
      final currentNavBarStyle = _controller.currentNavBarStyle;
      final fixedBottomBarHeight = mainPageFixedBottomBarHeight(
        useBottomNav: useBottomNav,
        hideMainBottomBar: hideMainBottomBar,
        isHome: selectedBar == NavigationBarType.home,
        homeCollapseEnabled: _controller.hideBottomBar.value,
        style: currentNavBarStyle,
        systemBottom: padding.bottom,
      );
      final systemBottom = padding.bottom;
      final homeIndex = navigationBars.indexOf(NavigationBarType.home);
      final exitAnchorIndex = homeIndex >= 0 ? homeIndex : 0;
      final extendBodyBehindAppBar = mainPageExtendsBodyBehindAppBar(
        wallpaperActive: bgActive,
        selectedBar: selectedBar,
        webFullscreen: isWebFullscreen,
        liveMobileStage: liveMobileStage,
      );

      return PopScope(
        // 全屏时禁止直接 pop，先由 onPopInvoked 退出全屏
        canPop:
            !isAnyFullscreen &&
            _controller.directExitOnBack &&
            selectedIndex == exitAnchorIndex &&
            selectedBar != NavigationBarType.browser,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (selectedBar == NavigationBarType.browser &&
              BrowserChrome.backHandler?.call() == true) {
            return;
          }

          // 全屏时：系统返回键先退出全屏，不退出 App
          if (isWebFullscreen) {
            _controller.setWebFullscreen(false);
            return;
          }
          if (isBrowserFullscreen) {
            _controller.setBrowserFullscreen(false);
            return;
          }

          // 原有逻辑（回首页）
          if (_controller.directExitOnBack) {
            if (selectedIndex == exitAnchorIndex &&
                selectedBar == NavigationBarType.browser) {
              SystemNavigator.pop();
            } else if (selectedIndex != exitAnchorIndex) {
              _controller.switchPage(exitAnchorIndex);
            }
          }
        },
        child: useBottomNav
            ? Scaffold(
                extendBody: true,
                extendBodyBehindAppBar: extendBodyBehindAppBar,
                resizeToAvoidBottomInset: false,
                // backgroundColor: bgActive ? Colors.transparent : colorScheme.surface,
                appBar: AppBar(
                  toolbarHeight: 0,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  systemOverlayStyle: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: liveOverBlack
                        ? Brightness.light
                        : theme.brightness == Brightness.light
                        ? Brightness.dark
                        : Brightness.light,
                    statusBarBrightness: liveOverBlack
                        ? Brightness.dark
                        : theme.brightness == Brightness.light
                        ? Brightness.light
                        : Brightness.dark,
                  ),
                ),
                body: MainBottomBarInsetsScope(
                  fixedBarHeight: fixedBottomBarHeight,
                  systemBottom: systemBottom,
                  child: LazyKeepAliveIndexedStack(
                    index: selectedIndex,
                    persistentKeys: {
                      for (final type in persistentMainNavigationTypes)
                        ValueKey(type),
                    },
                    children: [
                      for (final item in navigationBars)
                        KeyedSubtree(key: ValueKey(item), child: item.page),
                    ],
                  ),
                ),
                // 全屏时隐藏移动端底部导航栏
                bottomNavigationBar: hideMainBottomBar
                    ? null
                    : _buildMobileBottomBar(
                        colorScheme: colorScheme,
                        selectedIndex: selectedIndex,
                        navigationBars: navigationBars,
                      ),
              )
            // ================= 桌面端 =================
            : _buildDesktopBody(
                theme: theme,
                colorScheme: colorScheme,
                bgActive: bgActive,
                padding: padding,
                selectedIndex: selectedIndex,
                navigationBars: navigationBars,
                isWebFullscreen: isAnyFullscreen,
              ),
      );
    });
  }

  // ================= 桌面端布局 =================
  // 抽成独立方法，便于"全屏时隐藏左侧导航栏"的 if 包裹与 key 保护。
  //   结构、颜色、动画逻辑与原内联版本完全一致。
  Widget _buildDesktopBody({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required bool bgActive,
    required EdgeInsets padding,
    required int selectedIndex,
    required List<NavigationBarType> navigationBars,
    required bool isWebFullscreen,
  }) {
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: bgActive ? Colors.transparent : colorScheme.surface,
      appBar: AppBar(
        toolbarHeight: 0,
        backgroundColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: theme.brightness == Brightness.light
              ? Brightness.dark
              : Brightness.light,
          statusBarBrightness: theme.brightness == Brightness.light
              ? Brightness.light
              : Brightness.dark,
        ),
      ),
      body: Row(
        children: [
          // 桌面端左侧导航栏：必须有 ClipRect 限制范围！
          // 全屏时隐藏；固定 key 保证 Element 复用
          if (!isWebFullscreen)
            RepaintBoundary(
              key: const ValueKey('desktop_nav'),
              child: ClipRect(
                child: BackdropFilter(
                  filter: bgActive
                      ? ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15)
                      : ui.ImageFilter.blur(sigmaX: 0, sigmaY: 0),
                  child: Container(
                    width: 80,
                    padding: EdgeInsets.only(
                      top: padding.top + 15,
                      bottom: padding.bottom + 15,
                    ),
                    decoration: BoxDecoration(
                      color: bgActive
                          ? colorScheme.surface.withValues(
                              alpha: isDark ? 0.65 : 0.55,
                            )
                          : colorScheme.surface,
                      border: Border(
                        right: BorderSide(
                          // 开启壁纸时，边框更透一点，不破坏通透感；未开启时使用标准的 outline
                          color: bgActive
                              ? colorScheme.outline.withValues(alpha: 0.1)
                              : colorScheme.outline.withValues(alpha: 0.15),
                          width: 1,
                        ),
                      ),
                      // 如果你之前觉得有阴影，也可以加上这层极弱的阴影（二选一即可，建议只留边框）
                      // boxShadow: [
                      //   BoxShadow(
                      //     color: Colors.black.withValues(alpha: 0.05),
                      //     blurRadius: 4,
                      //     offset: const Offset(1, 0),
                      //   ),
                      // ],
                    ),
                    child: Column(
                      children: [
                        _buildAppLogo(),
                        const SizedBox(height: 16),
                        Expanded(
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: navigationBars.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (context, index) {
                              final item = navigationBars[index];
                              final isSelected = index == selectedIndex;
                              return _NavItem(
                                key: ValueKey('nav_$index'),
                                item: item,
                                isSelected: isSelected,
                                onTap: () => _controller.switchPage(index),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // 固定 key：防止全屏切换时 page 的 Element 被重建导致 WebView 重载
          Expanded(
            key: const ValueKey('desktop_content'),
            child: MainBottomBarInsetsScope(
              fixedBarHeight: 0,
              systemBottom: padding.bottom,
              child: LazyKeepAliveIndexedStack(
                index: selectedIndex,
                persistentKeys: {
                  for (final type in persistentMainNavigationTypes)
                    ValueKey(type),
                },
                children: [
                  for (final item in navigationBars)
                    KeyedSubtree(key: ValueKey(item), child: item.page),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  NavigationDestination _buildNavigationDestination(
    MobileNavEntry entry,
    ColorScheme colorScheme,
  ) {
    final type = entry.type;
    final more = entry.isMore;
    return NavigationDestination(
      tooltip: more ? '更多' : (type?.label ?? ''),
      icon: Icon(
        more ? Icons.more_horiz_rounded : type!.icon.icon,
        size: 24,
        color: colorScheme.outline,
      ),
      selectedIcon: Icon(
        more ? Icons.more_horiz_rounded : type!.selectIcon.icon,
        size: 24,
        color: colorScheme.primary,
      ),
      label: more ? '更多' : type!.label,
    );
  }

  BottomNavigationBarItem _buildBottomNavigationItem(
    MobileNavEntry entry,
    ColorScheme colorScheme,
  ) {
    final type = entry.type;
    final more = entry.isMore;
    return BottomNavigationBarItem(
      icon: Icon(
        more ? Icons.more_horiz_rounded : type!.icon.icon,
        size: 16,
        color: colorScheme.outline,
      ),
      activeIcon: Icon(
        more ? Icons.more_horiz_rounded : type!.selectIcon.icon,
        size: 16,
        color: colorScheme.primary,
      ),
      label: more ? '更多' : type!.label,
    );
  }

  void _showMoreNavigationSheet(MobileNavPlan plan) {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => MobileMoreNavigationSheet(
        entries: plan.overflowEntries,
        selectedPageIndex: _controller.selectedIndex.value,
        onSelected: (entry) {
          Navigator.of(sheetContext).pop();
          final pageIndex = entry.pageIndex;
          if (pageIndex != null) {
            _controller.switchPage(pageIndex);
          }
        },
      ),
    );
  }

  Widget _buildMobileBottomBar({
    required ColorScheme colorScheme,
    required int selectedIndex,
    required List<NavigationBarType> navigationBars,
  }) {
    final style = SettingPref.navigationBarStyle;
    final inactiveBackground = Theme.of(context).canvasColor;
    final inactiveShadow = Theme.of(context).shadowColor;
    final mobilePlan = style == NavigationBarStyle.floating
        ? null
        : resolveMobileNavPlan(
            navigationBars: navigationBars,
            selectedIndex: selectedIndex,
            maxSlots: SettingPref.mobileNavMaxSlots,
          );
    final displayEntries =
        mobilePlan?.entries ??
        <MobileNavEntry>[
          for (var i = 0; i < navigationBars.length; i++)
            MobileNavEntry.tab(
              type: navigationBars[i],
              pageIndex: i,
            ),
        ];
    final displaySelectedIndex =
        mobilePlan?.selectedDisplayIndex ?? selectedIndex;

    void onDestinationSelected(int index) {
      if (index < 0 || index >= displayEntries.length) return;
      final entry = displayEntries[index];
      if (entry.isMore) {
        if (mobilePlan != null) {
          _showMoreNavigationSheet(mobilePlan);
        }
        return;
      }
      final pageIndex = entry.pageIndex;
      if (pageIndex != null) {
        _controller.switchPage(pageIndex);
      }
    }

    final baseNavigationBar = NavigationBar(
      backgroundColor: SettingPref.bgActive
          ? Colors.transparent
          : inactiveBackground,
      surfaceTintColor: Colors.transparent,
      shadowColor: SettingPref.bgActive ? Colors.transparent : inactiveShadow,
      height: 56,
      elevation: SettingPref.bgActive ? 0 : 8,
      selectedIndex: displaySelectedIndex,
      onDestinationSelected: onDestinationSelected,
      indicatorColor: Colors.transparent,
      labelPadding: EdgeInsets.zero,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colorScheme.primary,
          );
        }
        return TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.normal,
          color: colorScheme.outline,
        );
      }),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => Colors.transparent,
      ),
      destinations: displayEntries
          .map((entry) => _buildNavigationDestination(entry, colorScheme))
          .toList(),
    );

    Widget compactBottomBar = BottomNavigationBar(
      elevation: SettingPref.bgActive ? 0 : null,
      backgroundColor: SettingPref.bgActive
          ? Colors.transparent
          : inactiveBackground,
      currentIndex: displaySelectedIndex,
      onTap: onDestinationSelected,
      type: BottomNavigationBarType.fixed,
      iconSize: 16,
      selectedFontSize: 12,
      unselectedFontSize: 12,
      items: displayEntries
          .map((entry) => _buildBottomNavigationItem(entry, colorScheme))
          .toList(),
    );

    final capsuleNavigationBar = NavigationBar(
      backgroundColor: SettingPref.bgActive
          ? Colors.transparent
          : inactiveBackground,
      surfaceTintColor: Colors.transparent,
      shadowColor: SettingPref.bgActive ? Colors.transparent : inactiveShadow,
      height: 70,
      elevation: SettingPref.bgActive ? 0 : 8,
      selectedIndex: displaySelectedIndex,
      onDestinationSelected: onDestinationSelected,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colorScheme.primary,
          );
        }
        return TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.normal,
          color: colorScheme.outline,
        );
      }),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => Colors.transparent,
      ),
      destinations: displayEntries
          .map((entry) => _buildNavigationDestination(entry, colorScheme))
          .toList(),
    );

    final minimalNavigationBar = NavigationBar(
      backgroundColor: SettingPref.bgActive
          ? Colors.transparent
          : inactiveBackground,
      surfaceTintColor: Colors.transparent,
      shadowColor: SettingPref.bgActive ? Colors.transparent : inactiveShadow,
      height: 48,
      elevation: SettingPref.bgActive ? 0 : 8,
      selectedIndex: displaySelectedIndex,
      onDestinationSelected: onDestinationSelected,
      indicatorColor: colorScheme.primaryContainer.withValues(alpha: 0.5),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => Colors.transparent,
      ),
      destinations: displayEntries
          .map((entry) => _buildNavigationDestination(entry, colorScheme))
          .toList(),
    );

    Widget bottomBar;
    switch (style) {
      case NavigationBarStyle.default_:
        bottomBar = baseNavigationBar;
        break;
      case NavigationBarStyle.defaultCompact:
        bottomBar = compactBottomBar;
        break;
      case NavigationBarStyle.floating:
        bottomBar = FloatingNavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: _controller.switchPage,
          backgroundColor: colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          bottomPadding: 8.0,
          destinations: navigationBars
              .map(
                (item) => FloatingNavigationDestination(
                  label: item.label,
                  icon: Icon(
                    item.icon.icon,
                    size: 24,
                    color: colorScheme.outline,
                  ),
                  selectedIcon: Icon(
                    item.selectIcon.icon,
                    size: 24,
                    color: colorScheme.primary,
                  ),
                ),
              )
              .toList(),
        );
        break;
      case NavigationBarStyle.capsule:
        bottomBar = capsuleNavigationBar;
        break;
      case NavigationBarStyle.minimal:
        bottomBar = minimalNavigationBar;
        break;
    }

    // 统一处理底栏的毛玻璃效果（必须有 ClipRect 包裹）
    Widget finalBottomBar = bottomBar;
    if (SettingPref.bgActive) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final surfaceColor = colorScheme.surface;

      if (style != NavigationBarStyle.floating) {
        finalBottomBar = RepaintBoundary(
          child: ClipRect(
            // 限制模糊范围，绝对不让整页模糊
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15),
              child: Container(
                width: double.infinity, // 撑满全宽去白边
                color: surfaceColor.withValues(
                  alpha: isDark ? 0.75 : 0.65,
                ), // 无边框
                child: bottomBar,
              ),
            ),
          ),
        );
      }
    }

    return Obx(() {
      if (!_controller.hideBottomBar.value) {
        return finalBottomBar;
      }
      if (_controller.isInstantMode) {
        final bool show = _controller.showBottomBar.value;
        return AnimatedSlide(
          offset: Offset(0, show ? 0 : 1),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          child: finalBottomBar,
        );
      } else {
        final double slideFactor =
            (_controller.barOffset.value / Style.topBarHeight).clamp(0.0, 1.0);
        return FractionalTranslation(
          translation: Offset(0, slideFactor),
          child: finalBottomBar,
        );
      }
    });
  }

  Widget _buildAppLogo() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox(
      width: 56,
      height: 56,
      child: Image.asset(
        isDark ? Assets.logoDark : Assets.logoLight,
        width: 44,
        height: 44,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => Icon(
          Icons.tv,
          size: 32,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.item,
    required this.isSelected,
    required this.onTap,
    super.key,
  });

  final NavigationBarType item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? item.selectIcon.icon : item.icon.icon,
                size: 22,
                color: isSelected ? colorScheme.primary : colorScheme.outline,
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
