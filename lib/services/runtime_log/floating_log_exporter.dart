import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';
import 'package:yuanying/utils/app_version.dart';
import 'package:yuanying/utils/storage_utils.dart';

abstract final class FloatingLogExporter {
  static String buildRuntimeText() {
    final buffer = StringBuffer()
      ..writeln('# 源影实时运行日志')
      ..writeln('版本: ${AppVersion.display}')
      ..writeln(
        '平台: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      )
      ..writeln('构建: ${_buildType()}')
      ..writeln('导出: ${DateTime.now().toIso8601String()}')
      ..writeln(
        '数量: ${RuntimeLogBuffer.instance.totalCount}'
        ' · 丢弃: ${RuntimeLogBuffer.instance.dropped}',
      )
      ..writeln('---');
    for (final entry in RuntimeLogBuffer.instance.snapshot()) {
      buffer.writeln(entry.oneLine());
    }
    return buffer.toString();
  }

  static Future<void> exportRuntime() async {
    await StorageUtils.saveBytes2File(
      name: _fileName('yuanying_runtime_log', 'txt'),
      bytes: Uint8List.fromList(utf8.encode(buildRuntimeText())),
    );
  }

  static Future<void> exportNetwork() async {
    final content = await DebugLogService.instance.exportLogs();
    await StorageUtils.saveBytes2File(
      name: _fileName('yuanying_network_log', 'json'),
      bytes: Uint8List.fromList(utf8.encode(content)),
    );
  }

  static String _buildType() {
    if (kDebugMode) return 'debug';
    if (kProfileMode) return 'profile';
    return 'release';
  }

  static String _fileName(String prefix, String extension) {
    final time = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${prefix}_${time.year}${two(time.month)}${two(time.day)}_'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}.$extension';
  }
}
