import 'package:flutter/foundation.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

/// 悬浮日志运行期开关和返回键桥。
///
/// 与现有“详细调试记录”开关完全独立：本开关只控制实时内存日志和悬浮 UI，
/// 不改变 SystemLogService / DebugLogService / CatVodLogService 的落盘行为。
abstract final class FloatingLogSettings {
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(
    _readEnabled(),
  );

  static bool Function()? backHandler;

  static void setEnabled(bool value) {
    if (enabled.value == value) return;
    try {
      SettingPref.floatingLogEnabled = value;
      if (value) {
        // 每次开启从精简模式起步；同一开启会话内仍可手动切到专业模式。
        SettingPref.floatingLogWinMode = 'simple';
      } else {
        SettingPref.floatingLogWinRect = null;
        SettingPref.floatingLogWinPreset = 'mini';
        SettingPref.floatingLogWinMode = 'pro';
      }
    } catch (_) {
      // 设置写入失败不阻断本次运行期开关。
    }
    enabled.value = value;
  }

  static bool consumeBack() => backHandler?.call() ?? false;

  /// 设置箱被清空或外部直接改 Pref 后同步运行期 notifier。
  static void reload() {
    enabled.value = _readEnabled();
  }

  static bool _readEnabled() {
    try {
      return SettingPref.floatingLogEnabled;
    } catch (_) {
      // 纯 Dart/Widget 测试没有初始化 Hive；生产启动时读取真实配置。
      return false;
    }
  }
}
