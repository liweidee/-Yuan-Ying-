import 'backup_category.dart';

/// 描述一个参与备份的 Hive Box
class BackupEntry {
  /// Hive Box 名
  final String boxName;

  /// 所属分类
  final BackupCategory category;

  /// 用户可见名
  final String displayName;

  /// 仅属于当前设备的键
  ///
  /// 这些键不会导出，恢复时也不会覆盖目标设备当前值。例如：
  /// - 下载记录（本地文件路径）
  /// - 本地扫描路径（用户设备专属）
  final Set<String> localOnlyKeys;

  const BackupEntry({
    required this.boxName,
    required this.category,
    required this.displayName,
    this.localOnlyKeys = const {},
  });
}
