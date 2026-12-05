import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_trash_entry.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_scanner.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_store.dart';
import 'package:yuanying/modules/py_source/models/py_local_source.dart';
import 'package:yuanying/modules/py_source/services/py_source_meta_store.dart';

abstract final class ManualSourceTrashService {
  static const Duration retention = Duration(days: 30);
  static const String manifestName = 'entry.json';

  static Future<Directory> root() async {
    final spider = await ManualSourceScanner.spiderRoot();
    final dir = Directory(p.join(spider.parent.path, 'manual_source_trash'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<List<ManualSourceTrashEntry>> list({
    bool cleanupExpired = true,
    ManualSourceType? type,
  }) async {
    if (cleanupExpired) await cleanupExpiredEntries();
    return _readEntries(type: type);
  }

  static Future<int> count({ManualSourceType? type}) async =>
      (await _readEntries(type: type)).length;

  static Future<ManualSourceTrashEntry> moveToTrash(
    ManualSourceItem item,
  ) async {
    if (item.id.isEmpty || item.name.isEmpty) {
      throw const FormatException('手动源缺少 id 或名称');
    }

    final rootDir = await root();
    final now = DateTime.now();
    final trashId = await _uniqueTrashId(rootDir, item.id, now);
    final entryDir = Directory(p.join(rootDir.path, trashId));
    final filesDir = Directory(p.join(entryDir.path, 'files'));
    await filesDir.create(recursive: true);

    final sourceMeta = _readMetaForItem(item);
    final pySiteKey = _pySiteKey(item);
    PySourceMeta? pyMeta;
    if (item.isLocalFile && item.type == ManualSourceType.py) {
      await PySourceMetaStore.ensureOpen();
      pyMeta = PySourceMetaStore.read(pySiteKey);
    }
    final files = item.isLocalFile && item.type.isFileBased
        ? await ManualSourceScanner.filesForItem(item)
        : const <File>[];
    final archived = <ManualSourceTrashFile>[];
    final moved = <({File source, File target})>[];

    try {
      for (var index = 0; index < files.length; index++) {
        final source = files[index];
        await _assertSourceFileAllowed(source);
        final stat = source.statSync();
        final storedName =
            '${index.toString().padLeft(3, '0')}_${p.basename(source.path)}';
        final target = File(p.join(filesDir.path, storedName));
        await _moveFile(source, target);
        moved.add((source: target, target: source));
        archived.add(
          ManualSourceTrashFile(
            originalPath: source.path,
            storedName: storedName,
            size: stat.size,
          ),
        );
      }

      final entry = ManualSourceTrashEntry(
        trashId: trashId,
        sourceId: item.id,
        type: item.type,
        name: item.name,
        displayName: item.displayName,
        path: item.path,
        sourceKey: item.sourceKey,
        online: item.online,
        disabled: item.disabled,
        searchable: item.searchable,
        filterable: item.filterable,
        quickSearch: item.quickSearch,
        ext: item.ext,
        deletedAt: now,
        meta: sourceMeta,
        pyMeta: pyMeta?.toJson(),
        files: archived,
      );
      await _writeManifest(entryDir, entry);

      try {
        await ManualSourceStore.remove(item.id);
        if (item.isLocalFile && item.type == ManualSourceType.html) {
          await ManualSourceStore.remove('manual_web_${item.name}');
        }
        if (pyMeta != null) {
          await PySourceMetaStore.remove(pySiteKey);
        }
      } catch (_) {
        await ManualSourceStore.write(item.id, sourceMeta);
        if (pyMeta != null) {
          await PySourceMetaStore.write(pySiteKey, pyMeta);
        }
        await _restoreMovedFiles(moved);
        await _deleteDirectoryQuietly(entryDir);
        rethrow;
      }
      return entry;
    } catch (_) {
      await _restoreMovedFiles(moved);
      await _deleteDirectoryQuietly(entryDir);
      rethrow;
    }
  }

  static Future<void> restore(ManualSourceTrashEntry entry) async {
    final rootDir = await root();
    final entryDir = _entryDirectory(rootDir, entry.trashId);
    final filesDir = Directory(p.join(entryDir.path, 'files'));
    if (!File(p.join(entryDir.path, manifestName)).existsSync()) {
      throw StateError('回收站条目不存在或已损坏');
    }

    final active = await ManualSourceScanner.scanAll();
    final key = entry.sourceKey;
    final conflict = active.any(
      (item) =>
          item.id == entry.sourceId ||
          (key != null && key.isNotEmpty && item.sourceKey == key),
    );
    if (conflict) {
      throw StateError('同名手动源已存在，无法恢复');
    }

    final allowedDir = await ManualSourceScanner.typeDir(entry.type);
    final allowedDirPath = p.normalize(allowedDir.absolute.path);
    final moves = <({File source, File target})>[];
    for (final archivedFile in entry.files) {
      final source = File(
        p.join(
          filesDir.path,
          p.basename(archivedFile.storedName),
        ),
      );
      final target = File(archivedFile.originalPath);
      if (!source.existsSync()) {
        throw StateError('回收站文件缺失：${archivedFile.originalPath}');
      }
      if (p.normalize(target.parent.absolute.path) != allowedDirPath) {
        throw StateError('回收站文件路径异常：${archivedFile.originalPath}');
      }
      if (target.existsSync()) {
        throw StateError('原位置已有同名文件，无法恢复：${target.path}');
      }
      moves.add((source: source, target: target));
    }

    final applied = <({File source, File target})>[];
    var metaWritten = false;
    var pyMetaWritten = false;
    try {
      for (final move in moves) {
        await move.target.parent.create(recursive: true);
        await _moveFile(move.source, move.target);
        applied.add(move);
      }
      await ManualSourceStore.write(entry.sourceId, entry.meta);
      metaWritten = true;
      final pyMeta = entry.pyMeta;
      if (pyMeta != null) {
        await PySourceMetaStore.write(
          _pySiteKey(entry),
          PySourceMeta.fromJson(pyMeta),
        );
        pyMetaWritten = true;
      }
      await ManualSourceStore.appendOrder(entry.sourceId);
    } catch (_) {
      if (pyMetaWritten) {
        try {
          await PySourceMetaStore.remove(_pySiteKey(entry));
        } catch (_) {}
      }
      if (metaWritten) {
        try {
          await ManualSourceStore.remove(entry.sourceId);
        } catch (_) {}
      }
      await _restoreMovedFiles(applied);
      rethrow;
    }

    final manifest = File(p.join(entryDir.path, manifestName));
    if (manifest.existsSync()) await manifest.delete();
    await _deleteDirectoryQuietly(entryDir);
  }

  static Future<void> purge(ManualSourceTrashEntry entry) async {
    final rootDir = await root();
    final entryDir = _entryDirectory(rootDir, entry.trashId);
    if (entryDir.existsSync()) {
      await entryDir.delete(recursive: true);
    }
  }

  static Future<int> empty({ManualSourceType? type}) async {
    if (type != null) {
      final entries = await _readEntries(type: type);
      var removed = 0;
      for (final entry in entries) {
        try {
          await purge(entry);
          removed++;
        } catch (_) {}
      }
      return removed;
    }
    final rootDir = await root();
    var removed = 0;
    await for (final entity in rootDir.list(followLinks: false)) {
      if (entity is! Directory) continue;
      try {
        await entity.delete(recursive: true);
        removed++;
      } catch (_) {}
    }
    return removed;
  }

  static Future<int> cleanupExpiredEntries({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final entries = await _readEntries();
    var removed = 0;
    final rootDir = await root();
    for (final entry in entries) {
      if (current.difference(entry.deletedAt) <= retention) continue;
      final entryDir = _entryDirectory(rootDir, entry.trashId);
      try {
        if (entryDir.existsSync()) {
          await entryDir.delete(recursive: true);
          removed++;
        }
      } catch (_) {}
    }
    return removed;
  }

  static Future<List<ManualSourceTrashEntry>> _readEntries({
    ManualSourceType? type,
  }) async {
    final rootDir = await root();
    final result = <ManualSourceTrashEntry>[];
    for (final entity in rootDir.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final manifest = File(p.join(entity.path, manifestName));
      if (!manifest.existsSync()) continue;
      try {
        final decoded = jsonDecode(await manifest.readAsString());
        if (decoded is! Map) continue;
        final data = Map<String, dynamic>.from(decoded);
        data['trashId'] = p.basename(entity.path);
        final entry = ManualSourceTrashEntry.fromJson(data);
        if (type == null || entry.type == type) result.add(entry);
      } catch (_) {}
    }
    result.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return result;
  }

  static Future<String> _uniqueTrashId(
    Directory rootDir,
    String sourceId,
    DateTime now,
  ) async {
    final stamp = now.millisecondsSinceEpoch;
    final safe = sourceId
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-\u4e00-\u9fa5]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final base = '${stamp}_${safe.isEmpty ? 'source' : safe}';
    var candidate = base;
    var index = 1;
    while (Directory(p.join(rootDir.path, candidate)).existsSync()) {
      candidate = '${base}_$index';
      index++;
    }
    return candidate;
  }

  static ManualSourceMeta _readMetaForItem(ManualSourceItem item) {
    final meta = ManualSourceStore.read(item.id);
    if (meta != null) return meta;
    if (item.type == ManualSourceType.html) {
      final legacy = ManualSourceStore.read('manual_web_${item.name}');
      if (legacy != null) return legacy;
    }
    return ManualSourceMeta(
      name: item.name,
      api: item.online ? item.path : null,
      ext: item.ext,
      sourceKey: item.sourceKey,
      manualKind: item.type.name,
      online: item.online,
      disabled: item.disabled,
      searchable: item.searchable,
      filterable: item.filterable,
      quickSearch: item.quickSearch,
    );
  }

  static String _pySiteKey(Object source) {
    final name = switch (source) {
      ManualSourceItem item => item.name,
      ManualSourceTrashEntry entry => entry.name,
      _ => throw ArgumentError('不支持的手动源类型'),
    };
    return 'local_py_$name';
  }

  static Future<void> _writeManifest(
    Directory entryDir,
    ManualSourceTrashEntry entry,
  ) async {
    final target = File(p.join(entryDir.path, manifestName));
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(entry.toJson()),
      flush: true,
    );
    if (target.existsSync()) await target.delete();
    await temp.rename(target.path);
  }

  static Future<void> _moveFile(File source, File target) async {
    if (target.existsSync()) {
      throw FileSystemException('目标文件已存在', target.path);
    }
    try {
      await source.rename(target.path);
    } on FileSystemException {
      try {
        await source.copy(target.path);
        await source.delete();
      } catch (_) {
        try {
          if (target.existsSync()) await target.delete();
        } catch (_) {}
        rethrow;
      }
    }
  }

  static Directory _entryDirectory(Directory rootDir, String trashId) {
    if (trashId.isEmpty ||
        trashId == '.' ||
        trashId == '..' ||
        p.basename(trashId) != trashId) {
      throw StateError('回收站条目路径异常');
    }
    return Directory(p.join(rootDir.path, trashId));
  }

  static Future<void> _restoreMovedFiles(
    List<({File source, File target})> moves,
  ) async {
    for (final move in moves.reversed) {
      try {
        if (move.source.existsSync()) {
          await move.source.rename(move.target.path);
        }
      } catch (_) {}
    }
  }

  static Future<void> _deleteDirectoryQuietly(Directory dir) async {
    try {
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  static Future<void> _assertSourceFileAllowed(File file) async {
    final root = await ManualSourceScanner.spiderRoot();
    final rootPath = p.normalize(root.absolute.path);
    final filePath = p.normalize(file.absolute.path);
    if (!p.isWithin(rootPath, filePath)) {
      throw StateError('源文件路径越界：${file.path}');
    }
  }
}
