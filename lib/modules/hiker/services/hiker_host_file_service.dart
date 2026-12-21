part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的本地文件读写、复制与元数据能力。
class HikerHostFileService {
  const HikerHostFileService({required this.pathResolver});

  final HikerHostPathResolver pathResolver;

  String read({required String rawPath, required bool base64Mode}) {
    final file = File(pathResolver.resolve(rawPath));
    if (!file.existsSync()) return '';
    final bytes = file.readAsBytesSync();
    final content = base64Mode
        ? base64Encode(bytes)
        : utf8.decode(bytes, allowMalformed: true);
    final repaired = base64Mode
        ? content
        : HikerLegacyFileRepair.sanitizeText(file.path, content);
    return base64Mode
        ? repaired
        : (file.path.toLowerCase().endsWith('.js')
              ? HikerEsmAdapter.transform(repaired)
              : repaired);
  }

  Future<void> writeText(String rawPath, String content) async {
    final file = File(pathResolver.resolve(rawPath));
    final repaired = HikerLegacyFileRepair.sanitizeText(file.path, content);
    await file.parent.create(recursive: true);
    await file.writeAsString(repaired, flush: true);
  }

  Future<void> writeBinary(String rawPath, List<int> bytes) async {
    final file = File(pathResolver.resolve(rawPath));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> appendBinary(String rawPath, List<int> bytes) async {
    final file = File(pathResolver.resolve(rawPath));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, mode: FileMode.append, flush: true);
  }

  Future<void> writeHex(String rawPath, String value) async {
    final file = File(pathResolver.resolve(rawPath));
    final hex = value.replaceAll(RegExp(r'\s+'), '');
    final bytes = <int>[];
    for (var index = 0; index + 1 < hex.length; index += 2) {
      bytes.add(int.parse(hex.substring(index, index + 2), radix: 16));
    }
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  int copyFiles(String rawSource, String rawTarget) {
    final sourcePath = pathResolver.resolve(rawSource);
    final targetEntity = FileSystemEntity.typeSync(sourcePath);
    var targetPath = pathResolver.resolve(rawTarget);
    if (targetEntity != FileSystemEntityType.directory &&
        targetPath.endsWith(path.separator)) {
      targetPath = path.join(targetPath, path.basename(sourcePath));
    }
    if (targetEntity == FileSystemEntityType.directory) {
      final source = Directory(sourcePath);
      var count = 0;
      for (final entity in source.listSync(recursive: true)) {
        final relative = path.relative(entity.path, from: source.path);
        if (entity is Directory) {
          Directory(
            path.join(targetPath, relative),
          ).createSync(recursive: true);
        } else {
          File(
            entity.path,
          ).copySync(path.join(targetPath, relative));
        }
        count++;
      }
      return count;
    }
    File(sourcePath).copySync(targetPath);
    return 1;
  }

  Map<String, Object?> fileInfo(String rawPath) {
    final resolved = pathResolver.resolve(rawPath);
    final type = FileSystemEntity.typeSync(resolved, followLinks: false);
    final exists = type != FileSystemEntityType.notFound;
    final isDirectory = type == FileSystemEntityType.directory;
    final isFile = type == FileSystemEntityType.file;
    var length = 0;
    var modified = 0;
    try {
      if (isFile) {
        final file = File(resolved);
        length = file.lengthSync();
        modified = file.lastModifiedSync().millisecondsSinceEpoch;
      } else if (isDirectory) {
        modified = Directory(
          resolved,
        ).statSync().modified.millisecondsSinceEpoch;
      }
    } on FileSystemException {
      // Preserve enough metadata for the page to show a readable error.
    }
    return {
      'path': resolved,
      'rawPath': rawPath,
      'name': path.basename(resolved),
      'exists': exists,
      'directory': isDirectory,
      'file': isFile,
      'size': length,
      'modified': modified,
    };
  }

  List<Map<String, Object?>> listFiles(String rawPath) {
    final resolved = pathResolver.resolve(rawPath);
    final directory = Directory(resolved);
    if (!directory.existsSync()) return const [];
    final entries = directory.listSync(followLinks: false)
      ..sort((left, right) {
        final leftDirectory = left is Directory;
        final rightDirectory = right is Directory;
        if (leftDirectory != rightDirectory) return leftDirectory ? -1 : 1;
        return path
            .basename(left.path)
            .toLowerCase()
            .compareTo(path.basename(right.path).toLowerCase());
      });
    return [
      for (final entry in entries) fileInfo(entry.path),
    ];
  }

  String rename(String rawSource, String newName) {
    final source = File(pathResolver.resolve(rawSource));
    final normalizedName = path.basename(newName.trim());
    if (!source.existsSync() || normalizedName.isEmpty) {
      throw const FileSystemException('重命名失败');
    }
    final target = path.join(source.parent.path, normalizedName);
    File(source.path).renameSync(target);
    return pathResolver.resolve(target);
  }

  static String formatSize(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var index = 0;
    while (value >= 1024 && index + 1 < units.length) {
      value /= 1024;
      index++;
    }
    return '${index == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2)}'
        '${units[index]}';
  }
}
