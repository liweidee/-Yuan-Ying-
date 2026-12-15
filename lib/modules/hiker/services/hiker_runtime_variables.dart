import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 小程序内嵌 WebView 与 JS 引擎共享的临时变量。
///
/// 海阔 883 的 `fy_bridge_app.putVar/getVar` 直接读写同一份宿主变量；
/// WebView 刷新后由规则脚本重新读取。变量只保存在当前进程内，不写入 Hive。
abstract final class HikerRuntimeVariables {
  static const globalPrefix = 'hiker.var.global.';
  static final Map<String, String> _values = <String, String>{};

  static String get(String key, [Object? fallback]) {
    return _values[key] ?? fallback?.toString() ?? '';
  }

  static void put(String key, Object? value) {
    if (key.isEmpty) return;
    _values[key] = value is String ? value : jsonEncode(value);
  }

  static void clear(String key) {
    _values.remove(key);
  }

  static List<String> keysWithPrefix(String prefix) {
    return [
      for (final key in _values.keys)
        if (key.startsWith(prefix)) key.substring(prefix.length),
    ];
  }

  static String getGlobal(String key, [Object? fallback]) {
    return get(
      '$globalPrefix$key',
      fallback == null || fallback is String ? fallback : fallback.toString(),
    );
  }

  static void putGlobal(String key, Object? value) {
    put('$globalPrefix$key', value);
  }

  static void clearGlobal(String key) {
    clear('$globalPrefix$key');
  }

  static Map<String, String> globalSnapshot() {
    return <String, String>{
      for (final entry in _values.entries)
        if (entry.key.startsWith(globalPrefix))
          entry.key.substring(globalPrefix.length): entry.value,
    };
  }

  @visibleForTesting
  static void clearAll() {
    _values.clear();
  }
}
