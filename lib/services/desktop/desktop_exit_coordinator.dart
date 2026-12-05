import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:window_manager/window_manager.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_center_bootstrap.dart';
import 'package:yuanying/modules/push/services/phone_push_server.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_service_manager.dart';
import 'package:yuanying/nodejs/nodejs_service.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';

/// 桌面端“真正退出”的唯一出口。
///
/// 关闭窗口是否隐藏由 DesktopCloseCoordinator 判断；一旦决定退出，就统一走
/// 本类，确保普通关闭、托盘菜单退出不会各自维护一套清理代码。
abstract final class DesktopExitCoordinator {
  static bool _started = false;
  static final List<Future<void> Function()> _beforeDestroy = [];

  static bool get exiting => _started;

  static void registerBeforeDestroy(Future<void> Function() callback) {
    if (!_beforeDestroy.contains(callback)) {
      _beforeDestroy.add(callback);
    }
  }

  static Future<void> exitApp({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_started) return;
    _started = true;
    debugPrint('[DesktopExit] cleanup start');

    // 保持原有视觉行为：点击关闭后先隐藏窗口，后台清理最多等待 12 秒。
    try {
      await windowManager.setSkipTaskbar(true);
      await windowManager.hide();
    } catch (error) {
      debugPrint('[DesktopExit] initial hide failed: $error');
    }

    try {
      await _cleanup().timeout(timeout);
    } on TimeoutException {
      debugPrint('[DesktopExit] cleanup timeout');
    } catch (error) {
      debugPrint('[DesktopExit] cleanup failed: $error');
    }

    for (final callback in List<Future<void> Function()>.from(_beforeDestroy)) {
      try {
        await callback();
      } catch (error) {
        debugPrint('[DesktopExit] before-destroy failed: $error');
      }
    }

    debugPrint('[DesktopExit] cleanup complete, destroying window');
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (error) {
      debugPrint('[DesktopExit] destroy window failed: $error');
    }
    exit(0);
  }

  static Future<void> _cleanup() async {
    Future<void> guard(String name, Future<void> Function() action) async {
      try {
        await action();
        debugPrint('[DesktopExit] $name stopped');
      } catch (error) {
        debugPrint('[DesktopExit] $name failed: $error');
      }
    }

    // 保持原有退出顺序；手机推送必须在本机进程退出前主动释放监听端口。
    await guard('phone-push', PhonePushServer.instance.stop);
    await guard('nodejs', NodeJSService.instance.shutdown);
    await guard('media-proxy', MediaProxyBackend.instance.stop);
    await guard('sandbox', SandboxServiceManager.instance.shutdown);
    await guard(
      'plugin-center',
      () => PluginCenterBootstrap.shutdown(waitForExit: false),
    );
  }
}
