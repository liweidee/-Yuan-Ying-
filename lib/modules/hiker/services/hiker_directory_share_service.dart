import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

class HikerDirectoryShareService {
  HikerDirectoryShareService._();

  static bool suppressSystemShareForTests = false;

  static Future<File> createArchive({
    required Directory source,
    required Directory cache,
    String zipName = '',
  }) async {
    if (!source.existsSync()) {
      throw const FileSystemException('待分享文件夹不存在');
    }
    final files = source.listSync().whereType<File>().toList(growable: false);
    if (files.isEmpty) {
      throw const FileSystemException('待分享文件夹为空');
    }
    final archive = Archive();
    for (final file in files) {
      final bytes = file.readAsBytesSync();
      archive.addFile(
        ArchiveFile(path.basename(file.path), bytes.length, bytes),
      );
    }
    final name = zipName.trim().isEmpty
        ? '${path.basename(source.path)}.hk合集.zip'
        : HikerPaths.safeSegment(path.basename(zipName));
    await cache.create(recursive: true);
    final target = File(path.join(cache.path, name));
    if (target.existsSync()) await target.delete();
    await target.writeAsBytes(ZipEncoder().encode(archive), flush: true);
    return target;
  }
}
