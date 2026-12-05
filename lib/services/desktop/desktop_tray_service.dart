import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:yuanying/core/constants/app_constants.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/services/desktop/desktop_exit_coordinator.dart';

/// Windows 桌面托盘。非 Windows 平台所有入口均 no-op。
class DesktopTrayService with TrayListener {
  DesktopTrayService._();

  static final DesktopTrayService instance = DesktopTrayService._();
  static const String _iconPath = 'assets/images/logo/ico/app_icon.ico';

  bool _initialized = false;
  bool _hideInFlight = false;
  bool _showInFlight = false;

  bool get available => _initialized;

  Future<bool> isWindowVisible() async {
    if (!_initialized) return false;
    try {
      return await windowManager.isVisible();
    } catch (error) {
      debugPrint('[DesktopTray] visibility check failed: $error');
      return false;
    }
  }

  Future<bool> enable() async {
    if (!Platform.isWindows) return false;
    if (_initialized) return true;
    try {
      await trayManager.setIcon(_iconPath);
      await trayManager.setToolTip(AppConstants.appName);
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: '显示主窗口'),
            MenuItem.separator(),
            MenuItem(key: 'exit', label: '退出 ${AppConstants.appName}'),
          ],
        ),
      );
      trayManager.addListener(this);
      _initialized = true;
      DesktopExitCoordinator.registerBeforeDestroy(disable);
      debugPrint('[DesktopTray] enabled');
      return true;
    } catch (error) {
      debugPrint('[DesktopTray] enable failed: $error');
      trayManager.removeListener(this);
      try {
        await trayManager.destroy();
      } catch (_) {}
      _initialized = false;
      return false;
    }
  }

  Future<void> disable() async {
    if (!_initialized) return;
    _initialized = false;
    trayManager.removeListener(this);
    try {
      await trayManager.destroy();
    } catch (error) {
      debugPrint('[DesktopTray] destroy failed: $error');
    }
    debugPrint('[DesktopTray] disabled');
  }

  Future<void> hideToTray({bool silent = false}) async {
    if (!_initialized || _hideInFlight) return;
    if (!await isWindowVisible()) {
      debugPrint('[DesktopTray] close ignored: window already hidden');
      return;
    }
    _hideInFlight = true;
    try {
      if (!silent && !SettingPref.trayHintShown) {
        SettingPref.trayHintShown = true;
        try {
          SmartDialog.showToast('已最小化到托盘，右键托盘图标可退出');
          await Future<void>.delayed(const Duration(milliseconds: 1600));
        } catch (_) {}
      }
      // 不设置 skipTaskbar：窗口隐藏后任务栏自然消失，二次启动走原生
      // ShowWindow 恢复时也不会留下永久无任务栏的状态。
      debugPrint('[DesktopTray] hiding main window');
      await windowManager.hide();
      debugPrint('[DesktopTray] main window hidden');
    } catch (error) {
      debugPrint('[DesktopTray] hide failed: $error');
    } finally {
      _hideInFlight = false;
    }
  }

  Future<void> showMainWindow() async {
    if (_showInFlight) return;
    _showInFlight = true;
    try {
      debugPrint('[DesktopTray] showing main window');
      await windowManager.setSkipTaskbar(false);
      await windowManager.show();
      await windowManager.focus();
      debugPrint('[DesktopTray] main window shown');
    } catch (error) {
      debugPrint('[DesktopTray] show failed: $error');
    } finally {
      _showInFlight = false;
    }
  }

  @override
  Future<void> onTrayIconMouseDown() async {
    if (!_initialized) return;
    try {
      if (await windowManager.isVisible()) {
        await hideToTray(silent: true);
      } else {
        await showMainWindow();
      }
    } catch (error) {
      debugPrint('[DesktopTray] click failed: $error');
    }
  }

  @override
  Future<void> onTrayIconRightMouseDown() async {
    if (!_initialized) return;
    try {
      // tray_manager 0.5.3 在 Windows 下仍需要 bringAppToFront 才能稳定弹出菜单。
      await trayManager.popUpContextMenu(
        // ignore: deprecated_member_use
        bringAppToFront: true,
      );
    } catch (error) {
      debugPrint('[DesktopTray] context menu failed: $error');
    }
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(showMainWindow());
      case 'exit':
        unawaited(DesktopExitCoordinator.exitApp());
    }
  }
}
