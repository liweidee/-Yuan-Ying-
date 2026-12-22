import 'dart:convert';

import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';

class HikerImageSpec {
  const HikerImageSpec({
    required this.url,
    this.headers = const {},
  });

  final String url;
  final Map<String, String> headers;

  static HikerImageSpec parse(
    String value, {
    String fallbackReferer = '',
    String fallbackUserAgent = '',
  }) {
    var raw = value.trim();
    if (raw.isEmpty || raw == '*') {
      return HikerImageSpec(url: raw);
    }
    raw = raw.replaceAll('#originalSize#', '');
    final headers = <String, String>{};

    final compactStart = raw.indexOf(';{');
    final compactEnd = compactStart < 0 ? -1 : raw.indexOf('}', compactStart);
    if (compactStart >= 0 && compactEnd > compactStart) {
      final block = raw.substring(compactStart, compactEnd + 1);
      final compact = HikerUrlCodec.parseRequest(
        '${raw.substring(0, compactStart)}$block',
      );
      headers.addAll(compact.headers);
      raw =
          '${raw.substring(0, compactStart)}'
          '${raw.substring(compactEnd + 1)}';
    }

    final headerMarker = raw.indexOf('@headers=');
    if (headerMarker >= 0) {
      final start = raw.indexOf('{', headerMarker);
      final end = raw.indexOf('}', start);
      if (start >= 0 && end > start) {
        try {
          final decoded = jsonDecode(raw.substring(start, end + 1));
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              if (entry.value != null) {
                headers[entry.key.toString()] = entry.value.toString();
              }
            }
          }
        } on FormatException {
          // Invalid image header JSON is ignored like Hiker/Glide.
        }
        raw = raw.substring(0, headerMarker);
      }
    }

    final cookie = _cutModifier(raw, '@Cookie=');
    raw = cookie.rest;
    if (cookie.value.isNotEmpty) {
      headers['Cookie'] = cookie.value.replaceAll('；；', ';');
    }

    final referer = _cutModifier(raw, '@Referer=');
    raw = referer.rest;
    final userAgent = _cutModifier(raw, '@User-Agent=');
    raw = userAgent.rest;
    if (userAgent.found) {
      if (userAgent.value.isNotEmpty) {
        headers['User-Agent'] = userAgent.value;
      }
    } else if (fallbackUserAgent.trim().isNotEmpty) {
      headers['User-Agent'] = fallbackUserAgent.trim();
    }
    raw = _resolveRelativeUrl(raw, fallbackReferer);
    if (referer.value.isNotEmpty) {
      headers['Referer'] = referer.value;
    } else if (!referer.found) {
      final fallback = _sameOriginReferer(raw, fallbackReferer);
      if (fallback.isNotEmpty) headers['Referer'] = fallback;
    }

    final js = _cutModifier(raw, '@js=');
    raw = js.rest;
    final uri = Uri.tryParse(raw);
    var normalized = uri?.replace(fragment: '').toString() ?? raw;
    if (normalized.endsWith('#')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return HikerImageSpec(
      url: normalized,
      headers: headers,
    );
  }

  /// 海阔详情页会把规则解析出的图片地址交给 `GlideUtil.getGlideUrl`，
  /// 以规则/页面地址为基准补全 `/...`、`./...` 等相对路径。Flutter 图片
  /// 加载器只接受绝对 URI，因此必须在进入缓存层前完成同样解析。
  static String _resolveRelativeUrl(String raw, String pageUrl) {
    final value = raw.trim();
    if (value.isEmpty) return raw;
    final image = Uri.tryParse(value);
    if (image == null || image.hasScheme) return raw;
    final page = Uri.tryParse(pageUrl.trim());
    if (page == null ||
        !page.hasAuthority ||
        (page.scheme != 'http' && page.scheme != 'https')) {
      return raw;
    }
    try {
      return page.resolveUri(image).toString();
    } on FormatException {
      return raw;
    }
  }

  static String _sameOriginReferer(String imageUrl, String pageUrl) {
    final image = Uri.tryParse(imageUrl);
    final page = Uri.tryParse(pageUrl.trim());
    if (image == null ||
        page == null ||
        !image.hasAuthority ||
        !page.hasAuthority ||
        (page.scheme != 'http' && page.scheme != 'https')) {
      return '';
    }
    final imageHost = image.host.toLowerCase();
    final pageHost = page.host.toLowerCase();
    if (imageHost != pageHost &&
        !imageHost.endsWith('.$pageHost') &&
        !pageHost.endsWith('.$imageHost')) {
      return '';
    }
    return '${page.scheme}://${page.host}/';
  }

  static ({String rest, String value, bool found}) _cutModifier(
    String value,
    String marker,
  ) {
    final markerIndex = value.indexOf(marker);
    if (markerIndex < 0) {
      return (rest: value, value: '', found: false);
    }
    final next = _nextModifier(value, markerIndex + marker.length);
    return (
      rest:
          '${value.substring(0, markerIndex)}'
          '${next < 0 ? '' : value.substring(next)}',
      value: value
          .substring(
            markerIndex + marker.length,
            next < 0 ? value.length : next,
          )
          .trim(),
      found: true,
    );
  }

  static int _nextModifier(String value, int start) {
    var next = -1;
    for (final marker in const [
      '@Cookie=',
      '@Referer=',
      '@User-Agent=',
      '@headers=',
      '@js=',
    ]) {
      final index = value.indexOf(marker, start);
      if (index >= 0 && (next < 0 || index < next)) next = index;
    }
    return next;
  }
}
