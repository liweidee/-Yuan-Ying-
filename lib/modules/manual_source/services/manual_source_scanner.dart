// lib/modules/manual_source/services/manual_source_scanner.dart

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/manual_source_item.dart';
import '../models/web_source_meta.dart';
import 'manual_source_store.dart';

abstract final class ManualSourceScanner {
  static Future<Directory> spiderRoot() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'spider'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Directory> typeDir(ManualSourceType type) async {
    final root = await spiderRoot();
    final dir = Directory(p.join(root.path, type.dirName));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<List<ManualSourceItem>> scanAll() async {
    await ManualSourceStore.ensureOpen();
    final metas = ManualSourceStore.readAll();
    final order = ManualSourceStore.readOrder();
    final result = <ManualSourceItem>[];

    // 1. 扫描文件源（html 特殊处理：聚合 .web.json / .html）
    for (final type in ManualSourceType.values) {
      if (!type.isFileBased) continue;

      if (type == ManualSourceType.html) {
        await _scanHtmlDir(result, metas);
        continue;
      }

      final dir = await typeDir(type);
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File) continue;
        if (isDependencyLibrary(e.path)) continue;
        if (!e.path.toLowerCase().endsWith('.${type.ext}')) continue;
        try {
          final stat = await e.stat();
          final name = p.basenameWithoutExtension(e.path);
          final id = 'manual_${type.name}_$name';
          final sourceKey = type == ManualSourceType.js ? 'catvod_$id' : id;
          final meta = metas[id];
          result.add(
            ManualSourceItem(
              type: type,
              name: name,
              path: e.path,
              size: stat.size,
              modified: stat.modified,
              storageId: id,
              sourceKey: sourceKey,
              disabled: meta?.disabled ?? false,
              searchable: meta?.searchable ?? 1,
              filterable: meta?.filterable ?? 1,
              quickSearch: meta?.quickSearch ?? 1,
              ext: meta?.ext ?? '',
            ),
          );
        } catch (_) {}
      }
    }

    // 2. T4 源
    for (final entry in metas.entries) {
      final id = entry.key;
      if (!id.startsWith('manual_t4_')) continue;
      final meta = entry.value;
      if (meta.online) continue;
      if (meta.api == null || meta.api!.isEmpty) continue;
      result.add(
        ManualSourceItem(
          type: ManualSourceType.t4,
          name: meta.name ?? id.substring('manual_t4_'.length),
          path: meta.api!,
          size: 0,
          modified: DateTime.fromMillisecondsSinceEpoch(0),
          storageId: id,
          sourceKey: id,
          online: true,
          disabled: meta.disabled,
          searchable: meta.searchable,
          filterable: meta.filterable,
          quickSearch: meta.quickSearch,
          ext: meta.ext ?? '',
        ),
      );
    }

    // 3. 在线源（包括手动添加和配置导入）
    for (final entry in metas.entries) {
      final meta = entry.value;
      if (!meta.online) continue;
      final type = ManualSourceType.values.firstWhere(
        (e) => e.name == meta.manualKind,
        orElse: () => _inferOnlineType(meta.runtimeSite),
      );
      final name = meta.name?.trim();
      final api = meta.api?.trim();
      if (name == null || name.isEmpty || api == null || api.isEmpty) continue;

      result.add(
        ManualSourceItem(
          type: type,
          name: name,
          path: api,
          size: 0,
          modified: DateTime.fromMillisecondsSinceEpoch(0),
          storageId: entry.key,
          sourceKey: meta.sourceKey,
          online: true,
          runtimeSite: meta.runtimeSite,
          disabled: meta.disabled,
          searchable: meta.searchable,
          filterable: meta.filterable,
          quickSearch: meta.quickSearch,
          ext: meta.ext ?? '',
          customDisplayName: name,
        ),
      );
    }

    // 4. 排序
    if (order.isEmpty) {
      result.sort((a, b) {
        final t = a.type.index.compareTo(b.type.index);
        if (t != 0) return t;
        return a.name.compareTo(b.name);
      });
      await ManualSourceStore.saveOrder(result.map((e) => e.id).toList());
      return result;
    }

    final orderIndex = <String, int>{};
    for (int i = 0; i < order.length; i++) {
      orderIndex[order[i]] = i;
    }
    final validIds = result.map((e) => e.id).toSet();
    final cleanedOrder = order.where(validIds.contains).toList();

    result.sort((a, b) {
      final ai = orderIndex[a.id];
      final bi = orderIndex[b.id];
      if (ai == null && bi == null) return a.name.compareTo(b.name);
      if (ai == null) return 1;
      if (bi == null) return -1;
      return ai.compareTo(bi);
    });

    final sortedIds = result.map((e) => e.id).toList();
    if (cleanedOrder.length != order.length ||
        !_sameIds(cleanedOrder, sortedIds)) {
      await ManualSourceStore.saveOrder(sortedIds);
    }

    return result;
  }

  static bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// `_lib.*` 是爬虫依赖文件，不进入手动源列表。
  static bool isDependencyLibrary(String path) {
    return p.basename(path).toLowerCase().startsWith('_lib.');
  }

  static ManualSourceType _inferOnlineType(Map<String, dynamic>? site) {
    final api = site?['api']?.toString().toLowerCase() ?? '';
    final lang = site?['lang']?.toString().toLowerCase() ?? '';
    if (api.startsWith('web://') || lang == 'html') {
      return ManualSourceType.html;
    }
    if (api == 'csp_xyqhiker' || lang == 'xyq') {
      return ManualSourceType.xyq;
    }
    if (api == 'csp_xbpq' || lang == 'xbpq') return ManualSourceType.xbpq;
    if (lang == 'dr2' || api.contains('drpy2')) return ManualSourceType.dr2;
    if (lang == 'dr3') return ManualSourceType.dr3;
    if (lang == 'hipy' || api.contains('.py')) return ManualSourceType.py;
    if (lang == 'js' || api.contains('.js')) return ManualSourceType.js;
    return ManualSourceType.t4;
  }

  /// 扫描 html/ 目录，聚合 .web.json / .html / .js
  static Future<void> _scanHtmlDir(
    List<ManualSourceItem> result,
    Map<String, ManualSourceMeta> metas,
  ) async {
    final dir = await typeDir(ManualSourceType.html);

    // 收集所有文件：baseName → File，并区分类型
    final webJsonMap = <String, File>{}; // xxx.web.json → xxx
    final htmlMap = <String, File>{}; // xxx.html → xxx
    // final jsSet = <String>{};         // 孤立 js 不处理，也不需要单独存

    await for (final e in dir.list(followLinks: false)) {
      if (e is! File) continue;
      final fileName = p.basename(e.path);
      final lower = fileName.toLowerCase();

      if (lower.endsWith('.web.json')) {
        final base = fileName.substring(
          0,
          fileName.length - '.web.json'.length,
        );
        webJsonMap[base] = e;
      } else if (lower.endsWith('.html')) {
        final base = p.basenameWithoutExtension(fileName);
        htmlMap[base] = e;
      }
      // .js 视为配套文件，不独立成源
    }

    // 合并所有基名
    final allBases = <String>{...webJsonMap.keys, ...htmlMap.keys};

    for (final base in allBases) {
      // 优先用 web.json，其次 .html
      final file = webJsonMap[base] ?? htmlMap[base];
      if (file == null) continue;

      try {
        final stat = await file.stat();

        // 显示名：优先读 web.json 的 name
        String? customDisplayName;
        Map<String, dynamic>? runtimeSite;
        if (file.path.toLowerCase().endsWith('.web.json')) {
          try {
            final content = await file.readAsString();
            final parsed = WebSourceMeta.parse(content);
            if (parsed != null) {
              runtimeSite = parsed.raw;
              if (parsed.name.isNotEmpty) {
                final cleaned = parsed.name
                    .replaceAll(RegExp(r'\(WEB\)', caseSensitive: false), '')
                    .trim();
                if (cleaned.isNotEmpty) customDisplayName = cleaned;
              }
            }
          } catch (_) {}
        }

        // meta id 兼容：新 → manual_html_xxx；旧 → manual_web_xxx
        final htmlId = 'manual_html_$base';
        final webId = 'manual_web_$base';
        final meta = metas[htmlId] ?? metas[webId];

        result.add(
          ManualSourceItem(
            type: ManualSourceType.html,
            name: base,
            path: file.path,
            size: stat.size,
            modified: stat.modified,
            storageId: htmlId,
            sourceKey: htmlId,
            disabled: meta?.disabled ?? false,
            searchable: meta?.searchable ?? 1,
            filterable: meta?.filterable ?? 1,
            quickSearch: meta?.quickSearch ?? 1,
            ext: meta?.ext ?? '',
            runtimeSite: runtimeSite ?? meta?.runtimeSite,
            customDisplayName: customDisplayName,
          ),
        );
      } catch (_) {}
    }
  }

  /// 保存文件
  /// - HTML 类型：保留原文件名（.web.json / .html / .js），冲突时加数字后缀但不改扩展
  /// - 其他类型：单文件，重命名 `base.ext`
  static Future<String> saveBytes(
    ManualSourceType type,
    String fileName,
    List<int> bytes,
  ) async {
    final dir = await typeDir(type);

    if (type == ManualSourceType.html) {
      var target = File(p.join(dir.path, fileName));
      int i = 1;
      while (target.existsSync()) {
        final lower = fileName.toLowerCase();
        String renamed;
        if (lower.endsWith('.web.json')) {
          final base = fileName.substring(0, fileName.length - 9);
          renamed = '${base}_$i.web.json';
        } else if (lower.endsWith('.html')) {
          final base = fileName.substring(0, fileName.length - 5);
          renamed = '${base}_$i.html';
        } else if (lower.endsWith('.js')) {
          final base = fileName.substring(0, fileName.length - 3);
          renamed = '${base}_$i.js';
        } else {
          final ext = p.extension(fileName);
          final base = fileName.substring(0, fileName.length - ext.length);
          renamed = '${base}_$i$ext';
        }
        target = File(p.join(dir.path, renamed));
        i++;
      }
      await target.writeAsBytes(bytes, flush: true);
      return target.path;
    }

    // 其他类型原逻辑
    var base = p.basenameWithoutExtension(fileName);
    var target = File(p.join(dir.path, '$base.${type.ext}'));
    int i = 1;
    while (target.existsSync()) {
      target = File(p.join(dir.path, '${base}_$i.${type.ext}'));
      i++;
    }
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  /// HTML/Web 文件组必须使用同一个冲突后缀，避免主文件和配套 JS 失配。
  static Future<List<String>> saveHtmlBundle(
    List<({String fileName, List<int> bytes})> files,
  ) async {
    if (files.isEmpty) return const [];
    final dir = await typeDir(ManualSourceType.html);
    final bases = files.map((e) => _htmlBaseName(e.fileName)).toSet();
    if (bases.length != 1) {
      throw const FormatException('HTML 文件组必须使用相同 basename');
    }

    int suffixIndex = 0;
    List<String> names = const [];
    while (true) {
      names = files.map((file) {
        return suffixIndex == 0
            ? file.fileName
            : _addSuffix(file.fileName, suffixIndex);
      }).toList();
      if (!names.any((name) => File(p.join(dir.path, name)).existsSync())) {
        break;
      }
      suffixIndex++;
    }

    final saved = <String>[];
    final paths = <String>[];
    try {
      for (int i = 0; i < files.length; i++) {
        final target = File(p.join(dir.path, names[i]));
        await target.writeAsBytes(files[i].bytes, flush: true);
        saved.add(target.path);
        paths.add(target.path);
      }
      return paths;
    } catch (_) {
      for (final path in saved) {
        final file = File(path);
        if (file.existsSync()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
      rethrow;
    }
  }

  /// 返回一个源对应的全部本地文件：
  /// - HTML：同 basename 的 .web.json / .html / .js 文件组
  /// - 其他类型：单文件
  static Future<List<File>> filesForItem(ManualSourceItem item) async {
    if (!item.type.isFileBased || item.path.isEmpty) return const [];

    if (item.type == ManualSourceType.html) {
      final dir = File(item.path).parent;
      if (!dir.existsSync()) return const [];
      final base = _htmlBaseName(p.basename(item.path)).toLowerCase();
      final files = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final lower = name.toLowerCase();
        if (!lower.endsWith('.web.json') &&
            !lower.endsWith('.html') &&
            !lower.endsWith('.js')) {
          continue;
        }
        if (_htmlBaseName(name).toLowerCase() == base) {
          files.add(entity);
        }
      }
      files.sort((a, b) => a.path.compareTo(b.path));
      return files;
    }

    final file = File(item.path);
    return file.existsSync() ? [file] : const [];
  }

  /// 删除一个源对应的全部本地文件。
  static Future<void> deleteFile(ManualSourceItem item) async {
    for (final file in await filesForItem(item)) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  static String _htmlBaseName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.web.json')) {
      return fileName.substring(0, fileName.length - '.web.json'.length);
    }
    if (lower.endsWith('.html')) {
      return fileName.substring(0, fileName.length - '.html'.length);
    }
    if (lower.endsWith('.js')) {
      return fileName.substring(0, fileName.length - '.js'.length);
    }
    return p.basenameWithoutExtension(fileName);
  }

  static String _addSuffix(String fileName, int suffix) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.web.json')) {
      final base = fileName.substring(0, fileName.length - '.web.json'.length);
      return '${base}_$suffix.web.json';
    }
    if (lower.endsWith('.html')) {
      final base = fileName.substring(0, fileName.length - '.html'.length);
      return '${base}_$suffix.html';
    }
    if (lower.endsWith('.js')) {
      final base = fileName.substring(0, fileName.length - '.js'.length);
      return '${base}_$suffix.js';
    }
    final ext = p.extension(fileName);
    final base = fileName.substring(0, fileName.length - ext.length);
    return '${base}_$suffix$ext';
  }
}
