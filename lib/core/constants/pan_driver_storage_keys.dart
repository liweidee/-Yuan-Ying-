/// 本地网盘账号的独立 Hive 存储。
///
/// 与通用 app_settings 分离，避免账号凭据随普通设置导出或被其他模块误读。
abstract final class PanDriverStorageKeys {
  static const String box = 'pan_driver_accounts';
  static const String accounts = 'accounts';
  static const String activeAccounts = 'active_accounts';
  static const String cleanupJobs = 'cleanup_jobs';
}
