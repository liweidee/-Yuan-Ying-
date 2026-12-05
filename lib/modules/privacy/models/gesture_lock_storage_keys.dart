/// 手势锁本地存储键。
///
/// 独立 Box 不参与设置备份，避免手势凭据跨设备迁移或被配置导入覆盖。
abstract final class GestureLockStorageKeys {
  static const String box = 'gesture_lock';
  static const String enabled = 'enabled';
  static const String salt = 'salt';
  static const String hash = 'hash';
  static const String hashVersion = 'hashVersion';
}
