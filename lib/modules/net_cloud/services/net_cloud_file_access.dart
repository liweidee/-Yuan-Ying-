import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import 'package:yuanying/modules/net_cloud/upstream/platform/file_access.dart';

/// 网盘下载选择目录所需的最小文件访问实现。
///
/// 下载内容由 [CloudDownloadManager] 直接写入目标目录，不复用 Wenxi 的
/// Gopeed 进程；这里只负责目录选择、文件存在性和删除等本地操作。
class NetCloudFileAccess extends FileAccess {
  NetCloudFileAccess(this.defaultDirectory);

  final Directory defaultDirectory;

  @override
  Future<String?> chooseDirectory() =>
      getDirectoryPath(confirmButtonText: '选择下载目录');

  @override
  Future<FileAvailability> inspect(String? path) async {
    if (path == null || path.isEmpty) return FileAvailability.missing;
    try {
      final file = File(path);
      if (file.existsSync()) return FileAvailability.present;
      return Directory(path).existsSync()
          ? FileAvailability.present
          : FileAvailability.missing;
    } on FileSystemException {
      return FileAvailability.inaccessible;
    }
  }

  @override
  Future<int> freeBytes(String path) async {
    // 该能力仅被 Wenxi Gopeed 下载器用于临时目录预算；网盘直写下载器
    // 以实际写入错误处理空间不足，因此返回 -1 表示平台未提供预检。
    return -1;
  }

  @override
  Future<void> cancelExport(String id) async {}

  @override
  Future<String> save({
    required String id,
    required File source,
    required String name,
    required String relativePath,
    String? destination,
    required void Function() checkpoint,
    void Function(int copied, int total)? onProgress,
  }) async {
    checkpoint();
    final root = Directory(destination ?? defaultDirectory.path);
    await root.create(recursive: true);
    final directory = Directory(
      p.joinAll([
        root.path,
        ...relativePath
            .replaceAll('\\', '/')
            .split('/')
            .where((part) => part.isNotEmpty && part != '.' && part != '..')
            .map(safeFileName),
      ]),
    );
    await directory.create(recursive: true);
    final safe = safeFileName(name);
    var target = File(p.join(directory.path, safe));
    if (target.existsSync()) {
      final stem = p.basenameWithoutExtension(safe);
      final extension = p.extension(safe);
      target = File(p.join(directory.path, '${stem}_$id$extension'));
    }
    final output = target.openWrite();
    var copied = 0;
    final total = await source.length();
    try {
      await for (final bytes in source.openRead()) {
        checkpoint();
        output.add(bytes);
        copied += bytes.length;
        onProgress?.call(copied, total);
      }
      await output.flush();
      await output.close();
      return target.path;
    } catch (_) {
      await output.close();
      if (target.existsSync()) await target.delete();
      rethrow;
    }
  }

  @override
  Future<void> delete(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    } else if (Directory(path).existsSync()) {
      await Directory(path).delete(recursive: true);
    }
  }
}
