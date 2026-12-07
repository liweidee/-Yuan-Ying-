import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

abstract final class WebHomeStore {
  static const configBoxName = 'webhome_config';
  static const userSourceBoxName = 'webhome_extension_sources';
  static const settingsBoxName = 'webhome_extension_settings';
  static const extensionLogsKey = 'extension_logs';
  static const mediaSnifferEnabledKey = 'media_sniffer_enabled';
  static const cloudDetectorEnabledKey = 'cloud_detector_enabled';
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static final ValueNotifier<int> capabilitiesRevision = ValueNotifier<int>(0);
  static Future<void> _logWriteChain = Future<void>.value();

  static Box get _config => Hive.box(configBoxName);
  static Box get _sources => Hive.box(userSourceBoxName);
  static Box get _settings => Hive.box(settingsBoxName);

  static Future<void> ensureOpen() async {
    if (!Hive.isBoxOpen(configBoxName)) await Hive.openBox(configBoxName);
    if (!Hive.isBoxOpen(userSourceBoxName)) {
      await Hive.openBox(userSourceBoxName);
    }
    if (!Hive.isBoxOpen(settingsBoxName)) {
      await Hive.openBox(settingsBoxName);
    }
  }

  static bool get enabled =>
      _settings.get('enabled', defaultValue: true) as bool? ?? true;

  static Future<void> setEnabled(bool value) async {
    await ensureOpen();
    await _settings.put('enabled', value);
    _notifyChanged();
  }

  static bool get mediaSnifferEnabled =>
      _settings.get(mediaSnifferEnabledKey, defaultValue: true) as bool? ??
      true;

  static Future<void> setMediaSnifferEnabled(bool value) async {
    await ensureOpen();
    await _settings.put(mediaSnifferEnabledKey, value);
    capabilitiesRevision.value++;
  }

  static bool get cloudDetectorEnabled =>
      _settings.get(cloudDetectorEnabledKey, defaultValue: true) as bool? ??
      true;

  static Future<void> setCloudDetectorEnabled(bool value) async {
    await ensureOpen();
    await _settings.put(cloudDetectorEnabledKey, value);
    capabilitiesRevision.value++;
  }

  static bool extensionEnabled(String id, {required bool defaultValue}) {
    final value = _settings.get('ext_${id.trim()}');
    return value is bool ? value : defaultValue;
  }

  static Future<void> setExtensionEnabled(String id, bool value) async {
    await ensureOpen();
    await _settings.put('ext_${id.trim()}', value);
    _notifyChanged();
  }

  static List<Map<String, dynamic>> get globalExtensions {
    final raw = _config.get('webHomeExtensions');
    if (raw is! List) return const [];
    return raw.whereType<Map>().map(_toMap).toList();
  }

  static Future<void> saveGlobalExtensions(List<dynamic> extensions) async {
    await ensureOpen();
    await _config.put('webHomeExtensions', extensions);
    _notifyChanged();
  }

  static List<Map<String, dynamic>> get userSources {
    final raw = _sources.get('sources');
    if (raw is! List) return const [];
    return raw.whereType<Map>().map(_toMap).toList();
  }

  static Future<void> saveUserSources(
    List<Map<String, dynamic>> sources,
  ) async {
    await ensureOpen();
    await _sources.put('sources', sources);
    _notifyChanged();
  }

  static Future<void> upsertUserSource(Map<String, dynamic> source) async {
    final id = source['id']?.toString().trim() ?? '';
    if (id.isEmpty) {
      throw const FormatException('WebHome 扩展源缺少 id');
    }
    final normalized = {...source, 'id': id};
    final sources = [...userSources];
    final index = sources.indexWhere(
      (e) => e['id']?.toString().trim() == id,
    );
    if (index >= 0) {
      sources[index] = normalized;
    } else {
      sources.add(normalized);
    }
    await saveUserSources(sources);
  }

  static Future<void> removeUserSource(String id) async {
    final normalizedId = id.trim();
    final sources = userSources
        .where((e) => e['id']?.toString().trim() != normalizedId)
        .toList();
    await saveUserSources(sources);
  }

  static List<Map<String, dynamic>> get extensionLogs {
    final raw = _settings.get(extensionLogsKey);
    if (raw is! List) return const [];
    return raw.whereType<Map>().map(_toMap).toList();
  }

  static Future<void> appendExtensionLog(Map<String, dynamic> entry) {
    final operation = _logWriteChain.then(
      (_) => _appendExtensionLogNow(entry),
    );
    _logWriteChain = operation.catchError((_) {});
    return operation;
  }

  static Future<void> _appendExtensionLogNow(
    Map<String, dynamic> entry,
  ) async {
    await ensureOpen();
    final logs = [
      ...extensionLogs,
      {
        ..._sanitizeMap(entry),
        'time': DateTime.now().millisecondsSinceEpoch,
      },
    ];
    final trimmed = logs.length > 300 ? logs.sublist(logs.length - 300) : logs;
    await _settings.put(extensionLogsKey, trimmed);
  }

  static Future<void> clearExtensionLogs() async {
    await _logWriteChain;
    await ensureOpen();
    await _settings.delete(extensionLogsKey);
  }

  static Future<Directory> cacheDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'webhome_ext'));
  }

  static Future<void> clearCacheState() async {
    await ensureOpen();
    final keys = _sources.keys.toList();
    for (final key in keys) {
      if (key.toString().startsWith('cache_')) {
        await _sources.delete(key);
      }
    }
    final dir = await cacheDirectory();
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
    _notifyChanged();
  }

  static void _notifyChanged() {
    revision.value++;
  }

  static Map<String, dynamic> _toMap(Map value) =>
      Map<String, dynamic>.from(value);

  static Map<String, dynamic> _sanitizeMap(Map<dynamic, dynamic> value) {
    return value.map(
      (key, item) => MapEntry(key.toString(), _sanitizeValue(item, key)),
    );
  }

  static dynamic _sanitizeValue(dynamic value, [dynamic key]) {
    final normalizedKey = key?.toString().toLowerCase() ?? '';
    if (const {
      'token',
      'password',
      'passwd',
      'pwd',
      'cookie',
      'authorization',
      'auth',
      'secret',
      'apikey',
      'api_key',
      'access_token',
    }.contains(normalizedKey)) {
      return '[redacted]';
    }
    if (value is Map) return _sanitizeMap(value);
    if (value is List) return value.map(_sanitizeValue).toList();
    if (value is String) {
      return value.replaceAllMapped(
        RegExp(
          r'([?&;](?:pwd|password|passwd|token|auth|key)=)[^&;\s]+',
          caseSensitive: false,
        ),
        (match) => '${match.group(1)}[redacted]',
      );
    }
    return value;
  }
}
