/// 实时运行日志级别。
///
/// 位掩码用于筛选；label 始终展示，避免只靠颜色传达级别。
enum RuntimeLogLevel {
  verbose(1, 'V', '冗长'),
  debug(2, 'D', '调试'),
  info(4, 'I', '信息'),
  warn(8, 'W', '警告'),
  error(16, 'E', '错误');

  const RuntimeLogLevel(this.mask, this.label, this.cn);

  final int mask;
  final String label;
  final String cn;

  static const allMask = 1 | 2 | 4 | 8 | 16;
}
