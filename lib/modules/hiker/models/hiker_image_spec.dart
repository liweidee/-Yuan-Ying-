import 'dart:convert';

import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';

class HikerImageSpec {
  const HikerImageSpec({
    required this.url,
    this.headers = const {},
  });

  final String url;
  final Map<String, String> headers;

  static HikerImageSpec parse(String value, {String fallbackReferer = ''}) {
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
    if (userAgent.value.isNotEmpty) {
      headers['User-Agent'] = userAgent.value;
    }
    if (referer.value.isNotEmpty) {
      headers['Referer'] = referer.value;
    } else if (referer.found) {
      final fallback = _httpReferer(fallbackReferer);
      if (fallback.isNotEmpty) {
        headers['Referer'] = fallback;
      } else {
        final uri = Uri.tryParse(raw);
        if (uri != null && uri.hasAuthority) {
          headers['Referer'] = '${uri.scheme}://${uri.authority}/';
        }
      }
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

  static String _httpReferer(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority) {
      return '';
    }
    return value.trim();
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
