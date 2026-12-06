import 'dart:convert';

/// 本地代理的唯一路由契约。
///
/// 所有调用方必须通过本类生成或识别代理 URL，避免 `/proxy` 在不同
/// 代理之间复用。
abstract final class ProxyContract {
  static const mediaProxyPath = '/mediaProxy';
  static const webResourcePath = '/webResource';
  static const adBlockPath = '/adblock';

  static bool isLoopbackHost(String host) =>
      host == '127.0.0.1' || host == 'localhost' || host == '::1';

  static Uri? parseLocalMediaProxyInput(String url, {int? activePort}) {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme != 'http' || !isLoopbackHost(uri.host)) return null;

      if (uri.path == mediaProxyPath || uri.path == webResourcePath) {
        return uri;
      }
      if (uri.path != '/proxy') return null;

      // `/proxy` 只作为盘源生成 URL 的输入别名。AdBlock 使用 /adblock，
      // 不再依赖端口或参数猜测。
      final query = uri.queryParameters;
      final hasMediaProxyMarker =
          uri.port == activePort ||
          const {
            'thread',
            'chunkSize',
            'size',
            'header',
            'headers',
            'auth',
          }.any(query.containsKey);
      return hasMediaProxyMarker ? uri : null;
    } catch (_) {
      return null;
    }
  }

  static bool isMediaProxyUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.scheme == 'http' &&
          isLoopbackHost(uri.host) &&
          (uri.path == mediaProxyPath || uri.path == webResourcePath);
    } catch (_) {
      return false;
    }
  }

  static bool isAdBlockUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.scheme == 'http' &&
          isLoopbackHost(uri.host) &&
          uri.path == adBlockPath;
    } catch (_) {
      return false;
    }
  }

  static bool isSourceProxyUrl(String url) {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme != 'http' || !isLoopbackHost(uri.host)) return false;
      if (uri.path == '/proxy' || uri.path.startsWith('/proxy/')) return true;
      return uri.path.startsWith('/api/') && uri.path.endsWith('/proxy');
    } catch (_) {
      return false;
    }
  }

  static String normalizeMediaProxyUrl(
    String url, {
    required int port,
    required String auth,
  }) {
    final uri = parseLocalMediaProxyInput(url, activePort: port);
    if (uri == null) return url;

    final query = Map<String, String>.from(uri.queryParameters);
    final legacyHeaders = query.remove('header');
    if (legacyHeaders != null && !query.containsKey('headers')) {
      query['headers'] = legacyHeaders;
    }
    if (auth.isNotEmpty) query['auth'] = auth;

    return uri
        .replace(
          scheme: 'http',
          host: '127.0.0.1',
          port: port,
          path: mediaProxyPath,
          queryParameters: query,
        )
        .toString();
  }

  static String buildMediaProxyUrl({
    required int port,
    required String targetUrl,
    Map<String, String>? headers,
    int? thread,
    int? chunkSize,
    String? auth,
  }) {
    final query = <String, String>{'url': targetUrl};
    if (headers != null && headers.isNotEmpty) {
      query['headers'] = jsonEncode(headers);
    }
    if (thread != null) query['thread'] = '$thread';
    if (chunkSize != null) query['chunkSize'] = '$chunkSize';
    if (auth != null && auth.isNotEmpty) query['auth'] = auth;
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      path: mediaProxyPath,
      queryParameters: query,
    ).toString();
  }

  static String buildAdBlockUrl({
    required int port,
    required String targetUrl,
    String? referer,
  }) {
    final query = <String, String>{
      'url': base64Url.encode(utf8.encode(targetUrl)),
    };
    if (referer != null && referer.isNotEmpty) {
      query['referer'] = base64Url.encode(utf8.encode(referer));
    }
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      path: adBlockPath,
      queryParameters: query,
    ).toString();
  }
}
