import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yuanying/core/constants/storage_keys.dart';

/// Web Tab 持久化存储。
///
/// 所有脚本命名空间统一存放在固定 Box 中，备份清单无需感知动态 Box 名。
abstract final class WebTabDsStore {
  static const String boxName = StorageKeys.webTabDsBox;
  static const String defaultNamespace = 'default';
  static const String legacyDefaultBoxName = 'web_ds_default';
  static const String legacyBoxPrefix = 'web_ds_';

  static const int _schemaVersion = 1;
  static const String _schemaVersionKey = '__yy_schema_version__';

  static Future<void>? _ready;

  static Box<dynamic> get _box => Hive.box<dynamic>(boxName);

  /// 打开固定 Box，并把旧版动态命名空间迁移进来。
  static Future<void> ensureReady() => _ready ??= _prepare();

  static Future<void> _prepare() async {
    if (!Hive.isBoxOpen(boxName)) {
      await Hive.openBox<dynamic>(boxName);
    }
    if (_box.get(_schemaVersionKey) == _schemaVersion) return;

    var migrated = await _migrateLegacyBox(
      legacyDefaultBoxName,
      defaultNamespace,
    );
    if (!kIsWeb) {
      migrated = await _migrateLegacyFiles() && migrated;
    }
    if (migrated) {
      await _box.put(_schemaVersionKey, _schemaVersion);
    }
  }

  static Future<dynamic> get(String namespace, String key) async {
    if (key.isEmpty) return null;
    await ensureReady();
    return _box.get(_entryKey(namespace, key));
  }

  static Future<void> set(
    String namespace,
    String key,
    dynamic value,
  ) async {
    if (key.isEmpty) return;
    await ensureReady();
    await _box.put(_entryKey(namespace, key), value);
  }

  static Future<void> delete(String namespace, String key) async {
    if (key.isEmpty) return;
    await ensureReady();
    await _box.delete(_entryKey(namespace, key));
  }

  static String normalizeNamespace(String? value) {
    final normalized = value?.trim() ?? '';
    return normalized.isEmpty ? defaultNamespace : normalized;
  }

  static String _entryKey(String namespace, String key) =>
      jsonEncode(<String>[normalizeNamespace(namespace), key]);

  static Future<bool> _migrateLegacyFiles() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      if (!directory.existsSync()) return true;
      var migrated = true;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final fileName = p.basename(entity.path);
        if (!fileName.endsWith('.hive')) continue;
        final boxName = fileName.substring(0, fileName.length - '.hive'.length);
        if (!boxName.startsWith(legacyBoxPrefix)) continue;
        if (boxName == legacyDefaultBoxName) continue;
        final namespace = boxName.substring(legacyBoxPrefix.length);
        if (namespace.isEmpty) continue;
        migrated = await _migrateLegacyBox(boxName, namespace) && migrated;
      }
      return migrated;
    } catch (e) {
      debugPrint('[WebTabDsStore] 扫描旧命名空间失败: $e');
      return false;
    }
  }

  static Future<bool> _migrateLegacyBox(
    String legacyBoxName,
    String namespace,
  ) async {
    try {
      final isOpen = Hive.isBoxOpen(legacyBoxName);
      if (!isOpen && !await Hive.boxExists(legacyBoxName)) return true;
      final legacy = isOpen
          ? Hive.box<dynamic>(legacyBoxName)
          : await Hive.openBox<dynamic>(legacyBoxName);
      final entries = <String, dynamic>{};
      for (final entry in legacy.toMap().entries) {
        final targetKey = _entryKey(namespace, entry.key.toString());
        if (_box.containsKey(targetKey)) continue;
        entries[targetKey] = entry.value;
      }
      if (entries.isNotEmpty) await _box.putAll(entries);
      return true;
    } catch (e) {
      debugPrint('[WebTabDsStore] 迁移 $legacyBoxName 失败: $e');
      return false;
    }
  }

  @visibleForTesting
  static void resetForTesting() {
    _ready = null;
  }
}
