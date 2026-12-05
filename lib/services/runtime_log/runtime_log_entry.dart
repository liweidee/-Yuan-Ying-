import 'package:yuanying/services/runtime_log/log_level.dart';

/// 一条不可变的实时运行日志。
///
/// [message] 用于列表快速扫描；[detail] 承载堆栈、长 URL 或其它大文本，
/// 默认折叠，避免高频日志撑爆悬浮列表。
class RuntimeLogEntry {
  const RuntimeLogEntry({
    required this.seq,
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
    this.detail,
    this.traceId,
  });

  final int seq;
  final DateTime timestamp;
  final RuntimeLogLevel level;

  /// 稳定来源标识，例如 player / proxy / catvod。
  final String source;
  final String message;
  final String? detail;
  final String? traceId;

  static const uiClipMax = 6000;

  static String clipForUi(
    String text, {
    required int used,
    int max = uiClipMax,
  }) {
    final remain = max - used;
    if (text.length <= remain) return text;
    final keep = remain.clamp(0, text.length);
    return '${text.substring(0, keep)}'
        '\n…[界面截断 ${text.length - keep} 字符，复制/导出可见全文]';
  }

  String oneLine() {
    final buffer = StringBuffer(
      '${formatTimestamp(timestamp)} ${level.label} $source $message',
    );
    if (detail != null && detail!.isNotEmpty) {
      buffer
        ..writeln()
        ..write(detail);
    }
    return buffer.toString();
  }

  static String formatTimestamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.'
        '${time.millisecond.toString().padLeft(3, '0')}';
  }
}
