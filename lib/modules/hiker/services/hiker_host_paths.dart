part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的沙盒路径解析与外部授权检查。
class HikerHostPathResolver {
  HikerHostPathResolver({
    required this.paths,
    required this.ruleTitle,
    required this.approvedExternalPaths,
  });

  final HikerPaths paths;
  final String ruleTitle;
  final Set<String> approvedExternalPaths;

  String resolve(String value) {
    if (value.startsWith('hiker://files/')) {
      return resolveHikerFile(value.substring('hiker://files/'.length));
    }
    if (value.startsWith('file://')) {
      final candidate = File.fromUri(Uri.parse(value));
      final normalized = candidate.path.replaceAll('\\', '/');
      final androidStorage = androidStorageRelative(normalized);
      if (androidStorage != null) {
        return resolveHikerFile(androidStorage);
      }
      final filesIndex = normalized.indexOf('/files/');
      if (filesIndex >= 0) {
        return resolveHikerFile(normalized.substring(filesIndex + 7));
      }
      if (!isWithinRoot(candidate.path) &&
          !isApprovedExternal(candidate.path)) {
        throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
      }
      return candidate.path;
    }
    final androidStorage = androidStorageRelative(value);
    if (androidStorage != null) {
      return resolveHikerFile(androidStorage);
    }
    final candidate = File(
      path.isAbsolute(value)
          ? value
          : path.join(paths.rulePackageFor(ruleTitle).path, value),
    );
    if (!isWithinRoot(candidate.path) && !isApprovedExternal(candidate.path)) {
      throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
    }
    return candidate.path;
  }

  bool isApprovedExternal(String candidate) {
    final normalized = path.normalize(path.absolute(candidate));
    for (final approved in approvedExternalPaths) {
      if (normalized == approved) return true;
      try {
        final type = FileSystemEntity.typeSync(approved);
        if (type == FileSystemEntityType.directory &&
            path.isWithin(approved, normalized)) {
          return true;
        }
      } on FileSystemException {
        // Keep exact-path approval when metadata is unavailable.
      }
    }
    return false;
  }

  static String? androidStorageRelative(String value) {
    const prefixes = ['/storage/emulated/0/', '/sdcard/'];
    for (final prefix in prefixes) {
      if (value == prefix.substring(0, prefix.length - 1)) return '';
      if (value.startsWith(prefix)) {
        return value.substring(prefix.length);
      }
    }
    return null;
  }

  String resolveHikerFile(String rawRelative) {
    var relative = rawRelative;
    try {
      relative = Uri.decodeFull(relative);
    } on ArgumentError {
      // Keep the original path when legacy rules contain malformed escapes.
    }
    relative = relative.replaceAll('\\', '/');
    final segments = relative
        .split('/')
        .where((value) => value.isNotEmpty)
        .toList();
    if (segments.isEmpty) return paths.root.path;
    String root;
    var rest = relative;
    switch (segments.first) {
      case 'libs':
        root = paths.libsFor(ruleTitle).path;
        rest = segments.join('/');
      case 'data':
        root = paths.dataFor(ruleTitle).path;
        rest = segments.length > 2 && segments[1] == ruleTitle
            ? segments.skip(2).join('/')
            : segments.skip(1).join('/');
      case 'data2':
        root = paths.data2For(ruleTitle).path;
        rest = segments.length > 2 && segments[1] == ruleTitle
            ? segments.skip(2).join('/')
            : segments.skip(1).join('/');
      case 'cache':
        root = paths.cache.path;
        rest = segments.skip(1).join('/');
      case 'rules':
        root = paths.rules.path;
        rest = segments.skip(1).join('/');
      default:
        root = paths.root.path;
        // 海阔规则常用 `hiker://files//icon/...` 这种双斜杠地址。
        // segments 已过滤空段；这里必须使用规范化后的相对段，不能把
        // 带前导分隔符的 relative 交给 Windows path.join，否则会拼出
        // 当前盘根目录而被越界检查拒绝。
        // `Documents/...` 等目录本身就是 hiker://files 下的第一段，不能
        // 像 libs/data/cache/rules 那样剥掉。微博、阅读等规则会把页面
        // 写到 hiker://files/Documents/rules/...，再由 getPath() 取真实路径。
        rest = segments.join('/');
    }
    final candidate = path.normalize(path.join(root, rest));
    if (!isWithinRoot(candidate)) {
      throw const FileSystemException('Hiker 文件路径越界');
    }
    return candidate;
  }

  bool isWithinRoot(String value) {
    final root = path.normalize(path.absolute(paths.root.path));
    final candidate = path.normalize(path.absolute(value));
    return candidate == root || candidate.startsWith('$root${path.separator}');
  }
}
