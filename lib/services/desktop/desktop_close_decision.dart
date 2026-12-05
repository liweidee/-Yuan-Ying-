enum DesktopCloseAction { hideToTray, exitApp, ignore }

abstract final class DesktopCloseDecision {
  static DesktopCloseAction decide({
    required bool closeToTray,
    required bool trayAvailable,
    required bool exiting,
    required bool windowVisible,
  }) {
    if (exiting) return DesktopCloseAction.exitApp;
    if (closeToTray && trayAvailable && !windowVisible) {
      return DesktopCloseAction.ignore;
    }
    if (closeToTray && trayAvailable) {
      return DesktopCloseAction.hideToTray;
    }
    return DesktopCloseAction.exitApp;
  }
}
