/// 首页浏览器 L3 组装页（交接单 §3.1）。
///
/// 唯一把「工具栏 + 内容区 + 覆盖层」拼起来的地方；业务判定全部在 L0/L1，
/// 菜单/面板/下载等动作编排在 `browser_page_actions.dart`（mixin）。
library;

import 'dart:io' show Platform;

import 'package:yuanying/modules/browser/controllers/browser_controller.dart';
import 'package:yuanying/modules/browser/views/browser_page_actions.dart';
import 'package:yuanying/modules/browser/widgets/address_bar.dart';
import 'package:yuanying/modules/browser/widgets/browser_content.dart';
import 'package:yuanying/modules/browser/widgets/browser_error_view.dart';
import 'package:yuanying/modules/browser/widgets/browser_start_page.dart';
import 'package:yuanying/modules/browser/widgets/browser_tab_host.dart';
import 'package:yuanying/modules/browser/widgets/browser_toolbar.dart';
import 'package:yuanying/modules/browser/widgets/find_in_page_bar.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart'
    show
        FullscreenOwner,
        enterAppFullscreen,
        exitAppFullscreen,
        hideSystemBar,
        showSystemBar;
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/modules/browser/controllers/browser_chrome.dart';
import 'package:yuanying/modules/browser/widgets/browser_background.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> with BrowserPageActions {
  late final BrowserController _ctl = Get.isRegistered<BrowserController>()
      ? Get.find<BrowserController>()
      : Get.put(BrowserController(), permanent: true);

  @override
  BrowserController get browserController => _ctl;

  late final bool Function() _backHandler = _handleBack;
  late final void Function() _pauseMediaHandler = _ctl.pauseAllMedia;
  late final int _attachEpoch;
  late final AppLifecycleListener _lifecycle;
  Worker? _downloadWorker;
  Worker? _fullscreenWorker;
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    _attachEpoch = _ctl.attachPage();
    _lifecycle = AppLifecycleListener(
      onPause: _ctl.pauseAllMedia,
      onHide: _ctl.pauseAllMedia,
    );
    BrowserChrome.backHandler = _backHandler;
    BrowserChrome.pauseMediaHandler = _pauseMediaHandler;
    _downloadWorker = ever(_ctl.pendingDownload, (req) {
      if (req != null) showDownloadDialog();
    });
    if (Get.isRegistered<MainController>()) {
      _fullscreenWorker = ever(
        Get.find<MainController>().isBrowserFullscreen,
        (value) {
          if (_fullscreen != value) _applyFullscreen(value);
        },
      );
    }
    bindBrowserActions();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unbindBrowserActions();
    _downloadWorker?.dispose();
    _fullscreenWorker?.dispose();
    if (identical(BrowserChrome.backHandler, _backHandler)) {
      BrowserChrome.backHandler = null;
    }
    if (identical(BrowserChrome.pauseMediaHandler, _pauseMediaHandler)) {
      BrowserChrome.pauseMediaHandler = null;
    }
    BrowserChrome.immersive.value = false;
    exitAppFullscreen(FullscreenOwner.browser);
    if (_fullscreen) showSystemBar();
    if (Get.isRegistered<MainController>()) {
      Get.find<MainController>().setBrowserFullscreen(false);
    }
    _ctl.detachPage(_attachEpoch);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isLinux) {
      return const _LinuxUnsupportedView();
    }
    final bottomInset = _fullscreen ? 0.0 : MainBottomBarInsets.of(context);
    return ColoredBox(
      color: BrowserBackground.pageColor(Theme.of(context).colorScheme),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: LayoutBuilder(
          builder: (context, cons) {
            _ctl.viewportWidth = cons.maxWidth;
            return Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    if (!_fullscreen)
                      BrowserToolbar(
                        controller: _ctl,
                        addressBar: AddressBar(
                          controller: _ctl,
                          onEdit: openAddressEditor,
                        ),
                        onTabPanel: openTabPanel,
                        onMenu: openMenu,
                        onTabNew: newTab,
                        onHome: _ctl.goHome,
                        wallpaperActive: SettingPref.bgActive,
                      ),
                    Expanded(
                      child: Obx(() {
                        final tabs = List.of(_ctl.tabs);
                        final active = _ctl.activeTab;
                        final showStart = active == null || active.isBlank;
                        final showError = !showStart && active.failed.value;
                        return BrowserContent(
                          tabHosts: [
                            for (final t in tabs)
                              BrowserTabHost(
                                key: ValueKey(t.id),
                                controller: _ctl,
                                tab: t,
                                onLongLink: openLinkSheet,
                              ),
                          ],
                          activeIndex: _ctl.activeIndex.value,
                          showStart: showStart,
                          startPage: BrowserStartPage(
                            controller: _ctl,
                            onOpenUrl: _ctl.openInCurrentTab,
                            onOpenBookmarks: openBookmarks,
                            onOpenHistory: openHistory,
                            onOpenDownloads: showDownloads,
                            onOpenSettings: openSettings,
                          ),
                          showError: showError,
                          errorView: BrowserErrorView(
                            message: active?.errorText.value ?? '',
                            onRetry: _ctl.reload,
                            onEdit: _ctl.requestAddressFocus,
                          ),
                          findBar: _ctl.findVisible.value
                              ? FindInPageBar(controller: _ctl)
                              : null,
                        );
                      }),
                    ),
                  ],
                ),
                if (_fullscreen)
                  Positioned(
                    right: 12,
                    top: 12,
                    child: SafeArea(
                      child: Material(
                        color: Colors.black45,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: '退出全屏',
                          color: Colors.white,
                          icon: const Icon(Icons.fullscreen_exit),
                          onPressed: () => _setFullscreen(false),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ── 返回键分层：查找 → 覆盖层 → 全屏 → WebView 后退 → 关标签 → 交壳 ──
  bool _handleBack() {
    if (_ctl.findVisible.value) {
      _ctl.closeFind();
      return true;
    }
    if (_ctl.overlay.value != BrowserOverlay.none) {
      _ctl.closeOverlay();
      return true;
    }
    if (_fullscreen) {
      _setFullscreen(false);
      return true;
    }
    // 起始页覆盖态：不驱动被盖住的 WebView 历史，直接按标签层级处理
    if (_ctl.activeTab?.isBlank ?? true) {
      if (_ctl.tabs.length > 1) {
        _ctl.closeCurrentTab();
        return true;
      }
      return false;
    }
    if (_ctl.goBack()) return true;
    if (_ctl.tabs.length > 1) {
      _ctl.closeCurrentTab();
      return true;
    }
    return false;
  }

  @override
  void toggleFullscreen() => _setFullscreen(!_fullscreen);

  void _setFullscreen(bool value) {
    if (value == _fullscreen) return;
    _applyFullscreen(value);
    if (Get.isRegistered<MainController>()) {
      Get.find<MainController>().setBrowserFullscreen(value);
    }
  }

  void _applyFullscreen(bool value) {
    setState(() => _fullscreen = value);
    BrowserChrome.immersive.value = value;
    if (value) {
      enterAppFullscreen(FullscreenOwner.browser);
      hideSystemBar();
    } else {
      exitAppFullscreen(FullscreenOwner.browser);
      showSystemBar();
    }
  }
}

class _LinuxUnsupportedView extends StatelessWidget {
  const _LinuxUnsupportedView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.language,
              size: 48,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            const Text(
              '当前平台暂不支持内置浏览器',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '请使用系统浏览器访问网页。',
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
