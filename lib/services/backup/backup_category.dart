/// 备份分类
enum BackupCategory {
  settings('设置与账户'),
  media('收藏与历史'),
  sources('站点与配置包'),
  cloud('网盘配置');

  const BackupCategory(this.label);

  /// 用户可见的分类名
  final String label;

  /// 从字符串名称反序列化（用于 manifest.json 解析）
  static BackupCategory? fromName(String name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// 网盘配置包含登录凭据，导出时必须由用户主动勾选。
  static Set<BackupCategory> exportDefaults() =>
      values.where((category) => category != cloud).toSet();

  static Set<BackupCategory> restoreDefaults(
    Iterable<BackupCategory> available,
  ) => available.where((category) => category != cloud).toSet();
}
