import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/services/desktop/desktop_close_decision.dart';
import 'package:yuanying/services/desktop/desktop_exit_coordinator.dart';
import 'package:yuanying/services/desktop/desktop_tray_service.dart';

abstract final class DesktopCloseCoordinator {
  static Future<void> handleWindowClose() async {
    final tray = DesktopTrayService.instance;
    final windowVisible = await tray.isWindowVisible();
    final action = DesktopCloseDecision.decide(
      closeToTray: SettingPref.closeToTray,
      trayAvailable: tray.available,
      exiting: DesktopExitCoordinator.exiting,
      windowVisible: windowVisible,
    );
    debugPrint(
      '[DesktopClose] action=$action '
      'closeToTray=${SettingPref.closeToTray} '
      'trayAvailable=${tray.available} '
      'windowVisible=$windowVisible',
    );
    if (action == DesktopCloseAction.ignore) return;
    if (action == DesktopCloseAction.hideToTray) {
      unawaited(tray.hideToTray());
      return;
    }
    await DesktopExitCoordinator.exitApp();
  }
}
