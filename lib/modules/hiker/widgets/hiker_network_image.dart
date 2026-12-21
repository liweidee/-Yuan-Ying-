import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

/// Hiker 图片专用加载器。
///
/// 不把失败字节交给 Flutter ImageCache：断流、HTML 错误页和损坏图片都在这里
/// 收敛为失败占位，同时按 URL+请求头做并发去重和短时负缓存，避免列表重建时
/// 成批重发请求或持续向控制台输出异常。
class HikerNetworkImage extends StatefulWidget {
  const HikerNetworkImage({
    super.key,
    required this.url,
    this.headers = const <String, String>{},
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.loadingBuilder,
    this.errorBuilder,
  });

  final String url;
  final Map<String, String> headers;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final WidgetBuilder? loadingBuilder;
  final WidgetBuilder? errorBuilder;

  @override
  State<HikerNetworkImage> createState() => _HikerNetworkImageState();
}

class _HikerNetworkImageState extends State<HikerNetworkImage> {
  Uint8List? _bytes;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    HikerImageRequestCache.revision.addListener(_reload);
    _load();
  }

  @override
  void didUpdateWidget(covariant HikerNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        !mapEquals(oldWidget.headers, widget.headers)) {
      _bytes = null;
      _failed = false;
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    HikerImageRequestCache.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    _bytes = null;
    _failed = false;
    setState(() {});
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final bytes = await HikerImageRequestCache.load(
      widget.url,
      widget.headers,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _bytes = bytes;
      _failed = bytes == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      if (HikerImageRequestCache.looksLikeSvg(bytes)) {
        return SvgPicture.memory(
          HikerImageRequestCache.sanitizeSvg(bytes),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          errorBuilder: (context, _, _) => _placeholder(context),
        );
      }
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame != null || wasSynchronouslyLoaded) return child;
          return _placeholder(context);
        },
        errorBuilder: (context, _, _) => _placeholder(context),
      );
    }
    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    final builder = _failed ? widget.errorBuilder : widget.loadingBuilder;
    return builder?.call(context) ?? const SizedBox.expand();
  }
}

class HikerImageRequestCache {
  const HikerImageRequestCache._();

  static const Duration _failureCooldown = Duration(minutes: 3);
  static const Duration _diskCacheTtl = Duration(days: 7);
  static const int _maxBytes = 32 * 1024 * 1024;
  static const int _maxRememberedFailures = 2048;

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static Future<Directory>? _cacheDirectoryFuture;
  static Future<HikerPaths>? _pathsFuture;
  @visibleForTesting
  static Future<Directory> Function()? cacheDirectoryOverride;
  @visibleForTesting
  static Future<HikerPaths> Function()? pathsOverride;
  @visibleForTesting
  static Future<Uint8List?> Function(Uri uri, Map<String, String> headers)?
  loaderOverride;
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  static final Map<String, DateTime> _recentFailures = <String, DateTime>{};

  static void clearRecentFailures() {
    _recentFailures.clear();
    revision.value++;
  }

  /// 清理小程序图片缓存；只删除缓存目录，不触碰规则、收藏或 Hiker 数据文件。
  static Future<void> clearDiskCache() async {
    try {
      final directory = await (_cacheDirectoryFuture ??= _resolveCacheDir());
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
      await directory.create(recursive: true);
    } catch (_) {
      // 缓存清理失败不应让设置页崩溃。
    }
    _recentFailures.clear();
    revision.value++;
  }

  @visibleForTesting
  static void resetDiskCacheForTesting() {
    _cacheDirectoryFuture = null;
    _pathsFuture = null;
    cacheDirectoryOverride = null;
    pathsOverride = null;
    loaderOverride = null;
  }

  static Future<Uint8List?> load(
    String rawUrl,
    Map<String, String> headers,
  ) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) {
      return Future<Uint8List?>.value();
    }
    if (uri.scheme == 'hiker' && uri.host == 'files') {
      return _loadHikerFile(uri);
    }
    if (uri.scheme == 'file') {
      try {
        final file = File.fromUri(uri);
        if (!file.existsSync() || file.lengthSync() > _maxBytes) return null;
        final bytes = await file.readAsBytes();
        return bytes.isEmpty ? null : bytes;
      } catch (_) {
        return null;
      }
    }
    if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return Future<Uint8List?>.value();
    }
    final override = loaderOverride;
    if (override != null) return override(uri, headers);
    final key = _cacheKey(uri.toString(), headers);
    final cached = await _readDiskCache(key);
    if (cached != null && cached.fresh) return cached.bytes;
    if (_hasRecentFailure(key)) return cached?.bytes;
    final pending = _inFlight[key];
    if (pending != null) return pending;

    late final Future<Uint8List?> request;
    request = _download(uri, headers)
        .then((bytes) async {
          if (bytes == null) {
            _rememberFailure(key);
          } else {
            await _writeDiskCache(key, bytes);
          }
          return bytes;
        })
        .whenComplete(() {
          if (identical(_inFlight[key], request)) _inFlight.remove(key);
        });
    _inFlight[key] = request;
    final downloaded = await request;
    return downloaded ?? cached?.bytes;
  }

  static Future<Uint8List?> _loadHikerFile(Uri uri) async {
    try {
      final paths = await (_pathsFuture ??= _openPaths());
      var relative = uri.path.replaceFirst(RegExp(r'^/+'), '');
      try {
        relative = Uri.decodeFull(relative);
      } on ArgumentError {
        // 保留原始相对路径，和 Host 文件服务保持一致。
      }
      relative = relative.replaceAll('\\', '/');
      final segments = relative
          .split('/')
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      if (segments.isEmpty) return null;
      late String root;
      var rest = relative;
      switch (segments.first) {
        case 'rules':
          root = paths.rules.path;
          rest = segments.skip(1).join('/');
        case 'libs':
          root = paths.libs.path;
          rest = segments.skip(1).join('/');
        case 'data':
          root = paths.data.path;
          rest = segments.skip(1).join('/');
        case 'data2':
          root = paths.data2.path;
          rest = segments.skip(1).join('/');
        case 'cache':
          root = paths.cache.path;
          rest = segments.skip(1).join('/');
        case 'downloads':
          root = paths.downloads.path;
          rest = segments.skip(1).join('/');
        default:
          root = paths.root.path;
      }
      final candidate = p.normalize(p.join(root, rest));
      if (!HikerPaths.isWithin(paths.root, candidate)) return null;
      final file = File(candidate);
      if (file.existsSync()) {
        if (file.lengthSync() > _maxBytes) return null;
        final bytes = await file.readAsBytes();
        return bytes.isEmpty ? null : bytes;
      }
      // 海阔主题常直接引用作者资源目录（如 hiker://files/Jm/lm/more/5.png）。
      // 迁移到源影后若本地尚无对应文件，按主题公开资源目录按需补齐并落盘，
      // 既保持图标外观一致，也避免每次预览都重新下载。
      final fallback = _remoteFallbackForHikerPath(relative);
      if (fallback == null) return null;
      final bytes = await _download(Uri.parse(fallback), const {});
      if (bytes == null) return null;
      try {
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        // 写入失败时仍使用本次下载字节显示，不阻塞页面。
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static String? _remoteFallbackForHikerPath(String relative) {
    const groups = <String, String>{
      'Jm/lm/more/': 'https://hikerfans.com/tubiao/more/',
      'Jm/lm/q/': 'https://hikerfans.com/tubiao/q/',
      'Jm/lm/music/': 'https://hikerfans.com/tubiao/music/',
      'Jm/lm/movie/': 'https://hikerfans.com/tubiao/movie/',
      'Jm/lm/messy/': 'https://hikerfans.com/tubiao/messy/',
      'Jm/vinua/': 'https://img.vinua.cn/images/',
    };
    for (final entry in groups.entries) {
      if (!relative.startsWith(entry.key)) continue;
      final name = relative.substring(entry.key.length);
      if (name.isEmpty || name.contains('/')) return null;
      return '${entry.value}${Uri.encodeComponent(name)}';
    }
    return null;
  }

  static Future<HikerPaths> _openPaths() {
    final override = pathsOverride;
    if (override != null) return override();
    return HikerPaths.open();
  }

  static Future<Uint8List?> _download(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClientFactory.createImageHttpClient();
    try {
      final request = await client.getUrl(uri);
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      if (response.contentLength > _maxBytes) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (builder.length + chunk.length > _maxBytes) return null;
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty || !_looksLikeImage(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static bool _looksLikeImage(Uint8List bytes) {
    if (bytes.length < 4) return false;
    if (bytes.length >= 16 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return true;
    }
    if (bytes.length >= 33 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[12] == 0x49 &&
        bytes[13] == 0x48 &&
        bytes[14] == 0x44 &&
        bytes[15] == 0x52) {
      return true;
    }
    if (bytes.length >= 13 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true;
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50 &&
        bytes.length >= 20) {
      return true;
    }
    if (looksLikeSvg(bytes)) return true;
    return bytes.length >= 18 && bytes[0] == 0x42 && bytes[1] == 0x4D;
  }

  static bool looksLikeSvg(Uint8List bytes) {
    if (bytes.isEmpty) return false;
    final length = bytes.length < 512 ? bytes.length : 512;
    final head = utf8
        .decode(bytes.sublist(0, length), allowMalformed: true)
        .replaceFirst('\uFEFF', '')
        .trimLeft()
        .toLowerCase();
    return head.startsWith('<svg') ||
        (head.startsWith('<?xml') && head.contains('<svg'));
  }

  /// flutter_svg 不支持 SVG <style> 元素。聚阅下载的部分 SVG 来自
  /// iconfont，内部含空的 <style/> 或按 class 声明的简单填充色；先内联
  /// fill/stroke 等通用表现属性并移除 style 块，避免日志刷屏或整图失败。
  static Uint8List sanitizeSvg(Uint8List bytes) {
    if (!looksLikeSvg(bytes)) return bytes;
    final String source;
    try {
      source = utf8.decode(bytes);
    } on FormatException {
      return bytes;
    }
    final stylePattern = RegExp(
      r'<style\b[^>]*>([\s\S]*?)</style\s*>',
      caseSensitive: false,
    );
    final css = stylePattern
        .allMatches(source)
        .map((match) => match.group(1) ?? '')
        .join('\n');
    var output = source
        .replaceAll(stylePattern, '')
        .replaceAll(
          RegExp(r'<style\b[^>]*/>', caseSensitive: false),
          '',
        );
    const supported = {
      'fill',
      'stroke',
      'stroke-width',
      'fill-opacity',
      'stroke-opacity',
      'opacity',
    };
    final styles = <String, Map<String, String>>{};
    for (final rule in RegExp(r'([^{}]+)\{([^{}]+)\}').allMatches(css)) {
      final declarations = <String, String>{};
      for (final declaration in (rule.group(2) ?? '').split(';')) {
        final colon = declaration.indexOf(':');
        if (colon <= 0) continue;
        final name = declaration.substring(0, colon).trim().toLowerCase();
        final value = declaration.substring(colon + 1).trim();
        if (supported.contains(name) && value.isNotEmpty) {
          declarations[name] = value;
        }
      }
      if (declarations.isEmpty) continue;
      for (final selector in (rule.group(1) ?? '').split(',')) {
        final normalized = selector.trim();
        if (RegExp(r'^[.#][A-Za-z_][\w-]*$').hasMatch(normalized)) {
          styles.putIfAbsent(normalized, () => {}).addAll(declarations);
        }
      }
    }
    if (styles.isNotEmpty) {
      output = output.replaceAllMapped(
        RegExp(r'<([A-Za-z][\w:-]*)\b([^<>]*?)(\s*/?)>'),
        (match) {
          var tag = match.group(1)!;
          if (tag.toLowerCase() == 'style') return match.group(0)!;
          var attributes = match.group(2)!;
          final additions = <String, String>{};
          final classMatch = RegExp(
            r'''\bclass\s*=\s*(["'])(.*?)\1''',
            caseSensitive: false,
          ).firstMatch(attributes);
          final idMatch = RegExp(
            r'''\bid\s*=\s*(["'])(.*?)\1''',
            caseSensitive: false,
          ).firstMatch(attributes);
          final selectors = <String>{
            if (idMatch != null) '#${idMatch.group(2)}',
            if (classMatch != null)
              for (final value in classMatch.group(2)!.split(RegExp(r'\s+')))
                if (value.isNotEmpty) '.$value',
          };
          for (final selector in selectors) {
            final declarations = styles[selector];
            if (declarations == null) continue;
            for (final entry in declarations.entries) {
              if (!RegExp(
                '\\b${RegExp.escape(entry.key)}\\s*=',
                caseSensitive: false,
              ).hasMatch(attributes)) {
                additions.putIfAbsent(entry.key, () => entry.value);
              }
            }
          }
          if (additions.isEmpty) return match.group(0)!;
          attributes += additions.entries
              .map((entry) => ' ${entry.key}="${entry.value}"')
              .join();
          return '<$tag$attributes${match.group(3)}>';
        },
      );
    }
    return output == source ? bytes : Uint8List.fromList(utf8.encode(output));
  }

  static bool _hasRecentFailure(String key) {
    final expiresAt = _recentFailures[key];
    if (expiresAt == null) return false;
    if (DateTime.now().isBefore(expiresAt)) return true;
    _recentFailures.remove(key);
    return false;
  }

  static void _rememberFailure(String key) {
    final now = DateTime.now();
    final expired = <String>[];
    for (final entry in _recentFailures.entries) {
      if (!now.isBefore(entry.value)) expired.add(entry.key);
    }
    for (final key in expired) {
      _recentFailures.remove(key);
    }
    if (_recentFailures.length >= _maxRememberedFailures) {
      _recentFailures.remove(_recentFailures.keys.first);
    }
    _recentFailures[key] = now.add(_failureCooldown);
  }

  static String _cacheKey(String url, Map<String, String> headers) {
    final headerEntries =
        headers.entries
            .map((entry) => '${entry.key.toLowerCase()}=${entry.value}')
            .toList(growable: false)
          ..sort();
    return '$url\n${headerEntries.join('\n')}';
  }

  static Future<_DiskImage?> _readDiskCache(String key) async {
    try {
      final file = await _diskEntry(key);
      if (!file.existsSync()) return null;
      final stat = file.statSync();
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !_looksLikeImage(bytes)) {
        file.deleteSync();
        return null;
      }
      final fresh = DateTime.now().difference(stat.modified) <= _diskCacheTtl;
      return _DiskImage(bytes, fresh);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeDiskCache(String key, Uint8List bytes) async {
    try {
      final file = await _diskEntry(key);
      final temp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsBytes(bytes, flush: true);
      if (file.existsSync()) file.deleteSync();
      await temp.rename(file.path);
    } catch (_) {
      // Disk cache is an acceleration layer and must never break rendering.
    }
  }

  static Future<File> _diskEntry(String key) async {
    final directory = await (_cacheDirectoryFuture ??= _resolveCacheDir());
    final name = sha1.convert(utf8.encode(key)).toString();
    return File(p.join(directory.path, name));
  }

  static Future<Directory> _resolveCacheDir() async {
    final override = cacheDirectoryOverride;
    if (override != null) {
      final directory = await override();
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      return directory;
    }
    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'hiker', 'image_cache'));
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    return directory;
  }
}

class _DiskImage {
  const _DiskImage(this.bytes, this.fresh);

  final Uint8List bytes;
  final bool fresh;
}
