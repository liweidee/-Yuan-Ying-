import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';

/// 新业务代码的显式实时日志入口。
abstract final class RuntimeLog {
  static void verbose(String source, String message, {String? detail}) {
    RuntimeLogBuffer.instance.log(
      RuntimeLogLevel.verbose,
      source,
      message,
      detail: detail,
    );
  }

  static void debug(String source, String message, {String? detail}) {
    RuntimeLogBuffer.instance.log(
      RuntimeLogLevel.debug,
      source,
      message,
      detail: detail,
    );
  }

  static void info(String source, String message, {String? detail}) {
    RuntimeLogBuffer.instance.log(
      RuntimeLogLevel.info,
      source,
      message,
      detail: detail,
    );
  }

  static void warn(String source, String message, {String? detail}) {
    RuntimeLogBuffer.instance.log(
      RuntimeLogLevel.warn,
      source,
      message,
      detail: detail,
    );
  }

  static void error(String source, String message, {String? detail}) {
    RuntimeLogBuffer.instance.log(
      RuntimeLogLevel.error,
      source,
      message,
      detail: detail,
    );
  }
}
