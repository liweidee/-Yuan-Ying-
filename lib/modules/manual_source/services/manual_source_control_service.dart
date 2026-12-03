// lib/modules/manual_source/services/manual_source_control_service.dart

import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/models/online_source_draft.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_scanner.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_store.dart';
import 'package:yuanying/t4/services/source_manager.dart';

/// 手动源的 AI/自动化安全门面。
abstract final class ManualSourceControlService {
  static Future<List<ManualSourceItem>> list({
    String? type,
    String? search,
    bool? disabled,
    int limit = 200,
  }) async {
    final items = await ManualSourceScanner.scanAll();
    return filter(
      items,
      type: type,
      search: search,
      disabled: disabled,
      limit: limit,
    );
  }

  static List<ManualSourceItem> filter(
    List<ManualSourceItem> items, {
    String? type,
    String? search,
    bool? disabled,
    int limit = 200,
  }) {
    final typeFilter = _parseType(type);
    final keyword = search?.trim().toLowerCase() ?? '';
    final max = limit.clamp(1, 500).toInt();
    return items
        .where((item) {
          if (typeFilter != null && item.type != typeFilter) return false;
          if (disabled != null && item.disabled != disabled) return false;
          if (keyword.isEmpty) return true;
          return item.name.toLowerCase().contains(keyword) ||
              item.displayName.toLowerCase().contains(keyword) ||
              item.path.toLowerCase().contains(keyword) ||
              (item.sourceKey?.toLowerCase().contains(keyword) ?? false);
        })
        .take(max)
        .toList();
  }

  static Future<ManualSourceItem> addOnline({
    required String type,
    required String name,
    required String api,
    String ext = '',
    int searchable = 1,
    int filterable = 1,
    int quickSearch = 1,
  }) async {
    final sourceType = _parseType(type);
    if (sourceType == null ||
        sourceType == ManualSourceType.html && api.isEmpty) {
      throw ArgumentError('不支持的在线源类型：$type');
    }
    final draft = OnlineSourceDraft(
      type: sourceType,
      name: name.trim(),
      api: api.trim(),
      ext: ext.trim(),
      searchable: searchable,
      filterable: filterable,
      quickSearch: quickSearch,
    );
    if (!draft.hasValidConfiguration) {
      throw ArgumentError('在线源名称或地址无效');
    }
    final items = await ManualSourceScanner.scanAll();
    final sourceKey = _uniqueSourceKey(sourceType, draft.name, items);
    final id = 'manual_online_${DateTime.now().microsecondsSinceEpoch}';
    final normalizedApi = draft.requiresExt
        ? draft.ext.trim()
        : OnlineSourceDraft.normalizeAddress(sourceType, draft.api);
    await ManualSourceStore.write(
      id,
      ManualSourceMeta(
        name: draft.name,
        api: normalizedApi,
        ext: draft.ext.isEmpty ? null : draft.ext,
        searchable: draft.searchable,
        filterable: draft.filterable,
        quickSearch: draft.quickSearch,
        sourceKey: sourceKey,
        manualKind: sourceType.name,
        online: true,
        runtimeSite: draft.buildRuntimeSite(key: sourceKey),
      ),
    );
    await _refreshControllerIfOpen();
    final refreshed = await ManualSourceScanner.scanAll();
    return _find(refreshed, id);
  }

  static Future<Map<String, dynamic>> read(
    String idOrKey, {
    int maxBytes = 512 * 1024,
  }) async {
    final item = await _resolve(idOrKey);
    if (!item.isLocalFile || !item.type.isFileBased) {
      throw StateError('在线源没有本地文件可读取，请使用手动源列表中的 path');
    }
    final byteLimit = maxBytes.clamp(1, 2 * 1024 * 1024).toInt();
    final file = File(item.path);
    await _assertWithinSourceRoot(file);
    if (!file.existsSync()) throw StateError('源文件不存在：${item.path}');
    final size = await file.length();
    if (size > byteLimit) {
      throw StateError('源文件过大（$size bytes），上限 $byteLimit bytes');
    }
    return <String, dynamic>{
      'source': toJson(item),
      'bytes': size,
      'content': await file.readAsString(),
    };
  }

  static Future<ManualSourceItem> createLocal({
    required String type,
    required String name,
    required String content,
    String? fileName,
  }) async {
    final sourceType = _parseType(type);
    if (sourceType == null || !sourceType.isFileBased) {
      throw ArgumentError('该类型不支持创建本地文件源：$type');
    }
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('源名称不能为空');
    if (content.trim().isEmpty) throw ArgumentError('源内容不能为空');
    final targetName = normalizeLocalFileName(
      sourceType,
      fileName?.trim().isNotEmpty == true ? fileName!.trim() : cleanName,
    );
    final path = await ManualSourceScanner.saveBytes(
      sourceType,
      targetName,
      utf8.encode(content),
    );
    await _reloadSourceManager();
    final items = await ManualSourceScanner.scanAll();
    final created = items.where((item) => item.path == path).firstOrNull;
    if (created == null) {
      throw StateError('文件已写入，但源扫描未识别：$path');
    }
    return created;
  }

  static Future<ManualSourceItem> writeLocal(
    String idOrKey, {
    required String content,
  }) async {
    final item = await _resolve(idOrKey);
    if (!item.isLocalFile || !item.type.isFileBased) {
      throw StateError('只能写入手动源目录中的本地文件');
    }
    if (content.trim().isEmpty) throw ArgumentError('源内容不能为空');
    final file = File(item.path);
    await _assertWithinSourceRoot(file);
    if (!file.existsSync()) throw StateError('源文件不存在：${item.path}');
    await file.writeAsString(content, flush: true);
    await _reloadSourceManager();
    return _find(await ManualSourceScanner.scanAll(), item.id);
  }

  static Future<ManualSourceItem> setDisabled(
    String idOrKey, {
    required bool disabled,
  }) async {
    final item = await _resolve(idOrKey);
    final meta = ManualSourceStore.read(item.id) ?? const ManualSourceMeta();
    await ManualSourceStore.write(
      item.id,
      meta.copyWith(disabled: disabled),
    );
    await _refreshControllerIfOpen();
    return _find(await ManualSourceScanner.scanAll(), item.id);
  }

  static Future<ManualSourceItem> update(
    String idOrKey, {
    String? name,
    String? api,
    String? ext,
    int? searchable,
    int? filterable,
    int? quickSearch,
  }) async {
    final item = await _resolve(idOrKey);
    if (!item.online && (name != null || api != null || ext != null)) {
      throw StateError('本地源只能修改 searchable/filterable/quickSearch 和启用状态');
    }
    final meta = ManualSourceStore.read(item.id) ?? const ManualSourceMeta();
    Map<String, dynamic>? runtimeSite = meta.runtimeSite;
    var nextApi = meta.api;
    var nextName = meta.name;
    if (item.online) {
      final sourceType = item.type;
      final draft = OnlineSourceDraft(
        type: sourceType,
        name: (name ?? meta.name ?? item.name).trim(),
        api: (api ?? meta.api ?? item.path).trim(),
        ext: (ext ?? meta.ext ?? item.ext).trim(),
        searchable: searchable ?? item.searchable,
        filterable: filterable ?? item.filterable,
        quickSearch: quickSearch ?? item.quickSearch,
      );
      if (!draft.hasValidConfiguration) {
        throw ArgumentError('修改后的在线源配置无效');
      }
      nextName = draft.name;
      nextApi = draft.requiresExt
          ? draft.ext.trim()
          : OnlineSourceDraft.normalizeAddress(sourceType, draft.api);
      runtimeSite = draft.buildRuntimeSite(
        key: item.sourceKey ?? meta.sourceKey ?? item.id,
        preserve: meta.runtimeSite,
      );
    }
    await ManualSourceStore.write(
      item.id,
      ManualSourceMeta(
        searchable: searchable ?? item.searchable,
        filterable: filterable ?? item.filterable,
        quickSearch: quickSearch ?? item.quickSearch,
        disabled: item.disabled,
        name: nextName,
        api: nextApi,
        ext: ext ?? meta.ext,
        sourceKey: meta.sourceKey ?? item.sourceKey,
        manualKind: meta.manualKind ?? item.type.name,
        online: meta.online || item.online,
        runtimeSite: runtimeSite,
      ),
    );
    await _refreshControllerIfOpen();
    return _find(await ManualSourceScanner.scanAll(), item.id);
  }

  static Future<void> delete(String idOrKey) async {
    final item = await _resolve(idOrKey);
    if (item.isLocalFile && item.type.isFileBased) {
      await ManualSourceScanner.deleteFile(item);
    }
    await ManualSourceStore.remove(item.id);
    if (item.type == ManualSourceType.html && item.isLocalFile) {
      await ManualSourceStore.remove('manual_web_${item.name}');
    }
    await _refreshControllerIfOpen();
  }

  static Map<String, dynamic> toJson(ManualSourceItem item) {
    return <String, dynamic>{
      'id': item.id,
      'type': item.type.name,
      'name': item.name,
      'displayName': item.displayName,
      'path': item.path,
      'sourceKey': item.sourceKey,
      'online': item.online,
      'disabled': item.disabled,
      'searchable': item.searchable,
      'filterable': item.filterable,
      'quickSearch': item.quickSearch,
      'size': item.size,
    };
  }

  static ManualSourceType? _parseType(String? value) {
    final type = value?.trim().toLowerCase() ?? '';
    if (type.isEmpty) return null;
    if (type == 'python' || type == 'hipy') return ManualSourceType.py;
    if (type == 'drpy2') return ManualSourceType.dr2;
    if (type == 'drpy3') return ManualSourceType.dr3;
    if (type == 'javascript' ||
        type == 'cat' ||
        type == 'catvod' ||
        type == 'catjs') {
      return ManualSourceType.js;
    }
    for (final item in ManualSourceType.values) {
      if (item.name == type || item.label.toLowerCase() == type) {
        return item;
      }
    }
    throw ArgumentError(
      'type 仅支持 ${ManualSourceType.values.map((item) => item.name).join("/")}',
    );
  }

  static String _uniqueSourceKey(
    ManualSourceType type,
    String name,
    List<ManualSourceItem> items,
  ) {
    final base = switch (type) {
      ManualSourceType.js => 'catvod_$name',
      ManualSourceType.py => 'manual_py_$name',
      ManualSourceType.t4 => 'manual_t4_$name',
      ManualSourceType.html => 'manual_web_$name',
      _ => 'manual_${type.name}_$name',
    };
    final existing = items.map((item) => item.sourceKey ?? item.id).toSet();
    if (!existing.contains(base)) return base;
    var index = 1;
    while (existing.contains('${base}_$index')) {
      index++;
    }
    return '${base}_$index';
  }

  static Future<ManualSourceItem> _resolve(String idOrKey) async {
    final value = idOrKey.trim();
    if (value.isEmpty) throw ArgumentError('sourceId 不能为空');
    final items = await ManualSourceScanner.scanAll();
    for (final item in items) {
      if (item.id == value || item.sourceKey == value) return item;
    }
    final named = items.where((item) => item.displayName == value).toList();
    if (named.length == 1) return named.single;
    throw StateError('手动源不存在或名称不唯一：$value');
  }

  static ManualSourceItem _find(
    List<ManualSourceItem> items,
    String id,
  ) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    throw StateError('操作后未找到手动源：$id');
  }

  static Future<void> _refreshControllerIfOpen() async {
    if (Get.isRegistered<SourceManager>()) {
      await Get.find<SourceManager>().reloadManualSites();
      return;
    }
    if (Get.isRegistered<ManualSourceController>()) {
      await Get.find<ManualSourceController>().refresh();
    }
  }

  static Future<void> _reloadSourceManager() => _refreshControllerIfOpen();

  static Future<void> _assertWithinSourceRoot(File file) async {
    final root = await ManualSourceScanner.spiderRoot();
    final normalizedRoot = p.normalize(root.absolute.path);
    final normalizedFile = p.normalize(file.absolute.path);
    if (normalizedFile != normalizedRoot &&
        !p.isWithin(normalizedRoot, normalizedFile)) {
      throw StateError('源文件路径越界：${file.path}');
    }
  }

  /// 将 AI 提供的名称规范成源目录内可安全创建的单文件名。
  static String normalizeLocalFileName(ManualSourceType type, String value) {
    var name = p
        .basename(value)
        .replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), '_')
        .trim()
        .replaceFirst(RegExp(r'[. ]+$'), '');
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.toLowerCase().startsWith('_lib.')) {
      throw ArgumentError('文件名无效');
    }
    final lower = name.toLowerCase();
    if (type == ManualSourceType.html) {
      if (lower.endsWith('.js')) {
        throw ArgumentError('HTML 单文件创建只支持 .html 或 .web.json');
      }
      if (!lower.endsWith('.html') && !lower.endsWith('.web.json')) {
        name = '$name.html';
      }
      _assertSafeStem(type, name);
      return name;
    }
    if (!lower.endsWith('.${type.ext}')) {
      name = p.basenameWithoutExtension(name);
      name = '$name.${type.ext}';
    }
    _assertSafeStem(type, name);
    return name;
  }

  static void _assertSafeStem(ManualSourceType type, String name) {
    final stem = type == ManualSourceType.html
        ? (name.toLowerCase().endsWith('.web.json')
              ? name.substring(0, name.length - '.web.json'.length)
              : p.basenameWithoutExtension(name))
        : p.basenameWithoutExtension(name);
    final normalizedStem = stem.toLowerCase();
    if (stem.trim().isEmpty ||
        normalizedStem == '_lib' ||
        normalizedStem.startsWith('_lib.')) {
      throw ArgumentError('文件名无效');
    }
  }
}
