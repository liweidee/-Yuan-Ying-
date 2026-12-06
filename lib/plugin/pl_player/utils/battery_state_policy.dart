/// 全屏电量的统一启停策略。
abstract final class BatteryStatePolicy {
  static bool shouldMonitor({
    required bool isFullScreen,
    required int batteryPosition,
  }) {
    return isFullScreen && batteryPosition != 0;
  }
}
