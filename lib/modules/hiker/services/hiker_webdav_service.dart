import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

typedef HikerWebDavPathResolver = String Function(String value);

class HikerWebDavService {
  HikerWebDavService({
    required this.dio,
    required this.resolvePath,
  });

  final Dio dio;
  final HikerWebDavPathResolver resolvePath;

  Future<String> list(String url, String user, String password) async {
    final target = _httpUrl(url);
    final response = await dio.request<String>(
      target,
      data: _propfindBody,
      options: Options(
        method: 'PROPFIND',
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {
          'Depth': '1',
          'Content-Type': 'application/xml; charset=utf-8',
          ..._authHeaders(user, password),
        },
      ),
    );
    _ensureSuccess(response, target);
    final xml = response.data ?? '';
    if (xml.trim().isEmpty) return '[]';
    final document = XmlDocument.parse(xml);
    final base = Uri.parse(target.endsWith('/') ? target : '$target/');
    final basePath = _normalizedPath(base.path);
    final auth = _authorization(user, password);
    final items = <Map<String, Object?>>[];
    for (final responseElement in document.descendantElements.where(
      (element) => element.name.local.toLowerCase() == 'response',
    )) {
      final href = _childText(responseElement, 'href').trim();
      if (href.isEmpty) continue;
      final hrefUri = Uri.parse(href);
      final resolved = hrefUri.hasScheme ? hrefUri : base.resolveUri(hrefUri);
      if (_normalizedPath(resolved.path) == basePath) continue;
      final isDirectory = responseElement.descendantElements.any(
        (element) => element.name.local.toLowerCase() == 'collection',
      );
      final pathSegments = resolved.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList(growable: false);
      if (pathSegments.isEmpty) continue;
      final encodedName = pathSegments.last;
      final name = Uri.decodeComponent(encodedName);
      final displayName = _childText(responseElement, 'displayname').trim();
      final modifyTime = _childText(
        responseElement,
        'getlastmodified',
      ).trim();
      final modified = _parseHttpDate(modifyTime);
      final childUrl = _childUrl(target, encodedName);
      items.add({
        'url': childUrl,
        'name': displayName.isEmpty ? name : displayName,
        'displayName': displayName.isEmpty ? name : displayName,
        'fileName': name,
        'urlName': href,
        'playUrl': isDirectory
            ? childUrl
            : auth.isEmpty
            ? childUrl
            : '$childUrl;{Authorization@$auth}',
        'modifyTime': modifyTime,
        'isDirectory': isDirectory,
        'time': modified?.millisecondsSinceEpoch ?? 0,
        'timeText': modified == null ? '' : _formatTime(modified),
      });
    }
    return jsonEncode(items);
  }

  Future<bool> download(
    String url,
    String user,
    String password,
    String name,
    String localPath,
  ) async {
    final target = _childUrl(_httpUrl(url), name);
    final response = await dio.get<List<int>>(
      target,
      options: Options(
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        headers: _authHeaders(user, password),
      ),
    );
    _ensureSuccess(response, target);
    final file = File(resolvePath(localPath));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(response.data ?? const [], flush: true);
    return true;
  }

  Future<bool> upload(
    String url,
    String user,
    String password,
    String name,
    String localPath,
  ) async {
    final file = File(resolvePath(localPath));
    if (!file.existsSync()) return false;
    final target = _childUrl(_httpUrl(url), name);
    final response = await dio.put<dynamic>(
      target,
      data: await file.readAsBytes(),
      options: Options(
        validateStatus: (_) => true,
        headers: _authHeaders(user, password),
      ),
    );
    _ensureSuccess(response, target);
    return true;
  }

  Future<bool> delete(
    String url,
    String user,
    String password,
    String name,
  ) async {
    final target = _childUrl(_httpUrl(url), name);
    final response = await dio.delete<dynamic>(
      target,
      options: Options(
        validateStatus: (_) => true,
        headers: _authHeaders(user, password),
      ),
    );
    _ensureSuccess(response, target);
    return true;
  }

  Future<bool> makeDir(
    String url,
    String user,
    String password,
    String name,
  ) async {
    final target = _childUrl(_httpUrl(url), name);
    final response = await dio.request<dynamic>(
      target,
      options: Options(
        method: 'MKCOL',
        validateStatus: (_) => true,
        headers: _authHeaders(user, password),
      ),
    );
    _ensureSuccess(response, target);
    return true;
  }

  static const _propfindBody =
      '<?xml version="1.0"?>'
      '<a:propfind xmlns:a="DAV:"><a:prop>'
      '<a:displayname/><a:resourcetype/><a:getcontentlength/>'
      '<a:getlastmodified/>'
      '</a:prop></a:propfind>';

  static String _httpUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.startsWith('davs://')) {
      return trimmed.replaceFirst('davs://', 'https://');
    }
    if (trimmed.startsWith('dav://')) {
      return trimmed.replaceFirst('dav://', 'http://');
    }
    return trimmed;
  }

  static String _childUrl(String base, String name) {
    final root = base.endsWith('/') ? base : '$base/';
    return '$root${Uri.encodeComponent(name)}';
  }

  static String _childText(XmlElement element, String name) {
    for (final child in element.descendantElements) {
      if (child.name.local.toLowerCase() == name.toLowerCase()) {
        return child.innerText;
      }
    }
    return '';
  }

  static String _authorization(String user, String password) {
    if (user.isEmpty) return '';
    return 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
  }

  static Map<String, String> _authHeaders(String user, String password) {
    final auth = _authorization(user, password);
    return auth.isEmpty ? const {} : {'Authorization': auth};
  }

  static String _normalizedPath(String value) {
    final normalized = value.endsWith('/') && value.length > 1
        ? value.substring(0, value.length - 1)
        : value;
    return Uri.decodeComponent(normalized);
  }

  static DateTime? _parseHttpDate(String value) {
    if (value.isEmpty) return null;
    try {
      return HttpDate.parse(value);
    } on FormatException {
      return DateTime.tryParse(value);
    }
  }

  static String _formatTime(DateTime value) {
    final local = value.toLocal();
    String two(int part) => part.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  static void _ensureSuccess(Response<dynamic> response, String url) {
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    throw StateError('WebDAV 请求失败：HTTP $status ($url)');
  }
}
