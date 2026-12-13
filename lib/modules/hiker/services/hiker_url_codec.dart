import 'dart:convert';

class HikerRequestSpec {
  const HikerRequestSpec({
    required this.url,
    required this.method,
    required this.charset,
    required this.headers,
  });

  final String url;
  final String method;
  final String charset;
  final Map<String, String> headers;
}

class HikerPostBody {
  const HikerPostBody({required this.value, required this.contentType});

  final Object? value;
  final String? contentType;
}

abstract final class HikerRequestBodyCodec {
  /// Hiker 883 `HttpHelper.generatePostOps` treats an object body as form
  /// fields while arrays/other values remain JSON.
  static HikerPostBody encodePost(Object? body) {
    if (body is Map) {
      final fields = <String>[];
      for (final entry in body.entries) {
        final rawValue = entry.value;
        final value = rawValue is String
            ? rawValue
            : rawValue == null
            ? 'null'
            : jsonEncode(rawValue);
        fields.add('${entry.key}=${value.replaceAll('&', '＆＆')}');
      }
      return HikerPostBody(
        value: fields.join('&'),
        contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
      );
    }
    if (body is List) {
      return HikerPostBody(
        value: jsonEncode(body),
        contentType: 'application/json; charset=UTF-8',
      );
    }
    return HikerPostBody(value: body, contentType: null);
  }
}

class HikerUrlFlags {
  const HikerUrlFlags({
    required this.source,
    required this.cleanUrl,
    required this.tags,
    required this.threads,
  });

  final String source;
  final String cleanUrl;
  final Set<String> tags;
  final int? threads;

  static const clearableTags = <String>{
    '#ignoreVideo=true#',
    '#isVideo=true#',
    '#ignoreImg=true#',
    '#immersiveTheme#',
    '#noRecordHistory#',
    '#noHistory#',
    '#noLoading#',
    '#isMusic=true#',
    '#ignoreMusic=true#',
    '#autoPage#',
    '#autoReader#',
    '#pre#',
    '#noPre#',
    '#fullTheme#',
    '#readTheme#',
    '#gameTheme#',
    '#noRefresh#',
    '#background#',
    '#autoCache#',
    '#cacheOnly#',
    '#originalSize#',
    '#memoryPage#',
    '#fastPlayMode#',
    '#checkMetadata=false#',
  };

  static final _threadsTag = RegExp(r'#threads=(\d{1,2})#');

  static HikerUrlFlags parse(String input) {
    final source = input.trim();
    var clean = source;
    final found = <String>{};
    for (final tag in clearableTags) {
      if (!clean.contains(tag)) continue;
      found.add(tag);
      clean = clean.replaceAll(tag, '');
    }
    int? threads;
    clean = clean.replaceAllMapped(_threadsTag, (match) {
      found.add(match.group(0)!);
      threads = int.tryParse(match.group(1) ?? '');
      return '';
    });
    return HikerUrlFlags(
      source: source,
      cleanUrl: clean,
      tags: Set.unmodifiable(found),
      threads: threads,
    );
  }

  bool has(String tag) => tags.contains(tag);

  bool get immersiveTheme => has('#immersiveTheme#');
  bool get fullTheme => has('#fullTheme#');
  bool get gameTheme => has('#gameTheme#');
  bool get readTheme => has('#readTheme#');
  bool get immersivePage => immersiveTheme || fullTheme || gameTheme;
  bool get usesOverlayToolbar =>
      immersiveTheme && !fullTheme && !readTheme && !autoReader && !gameTheme;
  bool get usesFullBleed => fullTheme || readTheme || autoReader || gameTheme;
  bool get usesGameCloseButton => gameTheme;
  bool get noLoading => has('#noLoading#');
  bool get noRefresh => has('#noRefresh#');
  bool get noHistory => has('#noHistory#');
  bool get noRecordHistory => has('#noRecordHistory#');
  bool get ignoreImage => has('#ignoreImg=true#');
  bool get ignoreVideo => has('#ignoreVideo=true#');
  bool get ignoreMusic => has('#ignoreMusic=true#');
  bool get forceVideo => has('#isVideo=true#');
  bool get forceMusic => has('#isMusic=true#');
  bool get autoPage => has('#autoPage#');
  bool get autoReader => has('#autoReader#');
  bool get autoCache => has('#autoCache#');
  bool get cacheOnly => has('#cacheOnly#');
  bool get background => has('#background#');
  bool get noPreload => has('#noPre#');
  bool get forcePreload => has('#pre#');
  bool get originalSize => has('#originalSize#');
  bool get memoryPage => has('#memoryPage#');
  bool get fastPlayMode => has('#fastPlayMode#');
  bool get skipMetadata => has('#checkMetadata=false#');
  bool get ignoreM3u8 => source.contains('#ignoreM3U8#');
  bool get forceM3u8 => source.contains('#isM3u8#');
  bool get treatAsM3u8 => source.contains('#m3u8#');
  bool get memoryPositionFull => source.contains('#memoryPosition=full#');

  /// 内联搜索、筛选等操作生成新的结果页时，不应继承上一页的页面布局标记。
  HikerUrlFlags withoutPageLayout() {
    var value = source;
    for (final tag in const {
      '#immersiveTheme#',
      '#fullTheme#',
      '#readTheme#',
      '#gameTheme#',
    }) {
      value = value.replaceAll(tag, '');
    }
    return parse(value);
  }
}

abstract final class HikerUrlCodec {
  static String resolveTemplate(
    String value, {
    required int page,
    String className = '',
    String classUrl = '',
    String areaUrl = '',
    String yearUrl = '',
    String sortUrl = '',
    String firstHeader = '',
  }) {
    if (value.isEmpty) return value;
    final separator = value.indexOf(';');
    final template = separator < 0 ? value : value.substring(0, separator);
    final suffix = separator < 0 ? '' : value.substring(separator);
    var resolved = _resolveFirstPage(template, page);
    final classTarget = _firstValue(classUrl);
    final defaultTarget = switch (firstHeader) {
      'area' => _firstValue(areaUrl),
      'year' => _firstValue(yearUrl),
      'sort' => _firstValue(sortUrl),
      _ => classTarget,
    };
    resolved = resolved
        .replaceAllMapped(_pagePlaceholder, (match) {
          final start = int.tryParse(match.group(1) ?? '') ?? 0;
          final step = int.tryParse(match.group(2) ?? '') ?? 1;
          return '${start + 1 + (page - 1) * step}';
        })
        .replaceAll('fyclass', classTarget)
        .replaceAll('fyyear', _firstValue(yearUrl))
        .replaceAll('fyarea', _firstValue(areaUrl))
        .replaceAll('fysort', _firstValue(sortUrl))
        .replaceAll('fyAll', defaultTarget);
    return '$resolved$suffix';
  }

  static HikerRequestSpec parseRequest(String value) {
    final segments = value.split(';');
    final url = segments.isEmpty ? value : segments.first.trim();
    var method = 'GET';
    var charset = 'UTF-8';
    if (segments.length > 1) {
      final mode = segments[1].trim().toLowerCase();
      if (mode == 'post') method = 'POST';
      if (mode.isNotEmpty &&
          mode != 'get' &&
          mode != 'post' &&
          mode != '*' &&
          !mode.startsWith('{')) {
        charset = segments[1].trim();
      } else if (segments.length > 2) {
        final candidate = segments[2].trim();
        if (candidate.isNotEmpty &&
            candidate.toLowerCase() != 'post' &&
            !candidate.startsWith('{')) {
          charset = candidate;
        }
      }
    }
    final headers = <String, String>{};
    for (var index = segments.length - 1; index > 0; index--) {
      final candidate = segments[index].trim();
      if (candidate.startsWith('{') && candidate.endsWith('}')) {
        headers.addAll(_parseHeaders(candidate));
        break;
      }
    }
    return HikerRequestSpec(
      url: url,
      method: method,
      charset: charset,
      headers: headers,
    );
  }

  static bool hasHeader(String value, String name) {
    final target = name.toLowerCase();
    return parseRequest(value).headers.keys.any(
      (key) => key.toLowerCase() == target,
    );
  }

  static String requestUrlWithoutFragment(String value) {
    final uri = Uri.tryParse(HikerUrlFlags.parse(value).cleanUrl);
    if (uri == null) return value;
    final normalized = uri.replace(fragment: '').toString();
    return normalized.endsWith('#')
        ? normalized.substring(0, normalized.length - 1)
        : normalized;
  }

  static String _resolveFirstPage(String value, int page) {
    final marker = value.indexOf('[firstPage=');
    if (marker < 0) return value;
    final end = value.indexOf(']', marker);
    if (end < 0) return value;
    final firstPage = value.substring(marker + '[firstPage='.length, end);
    if (page == 1) return firstPage;
    return '${value.substring(0, marker)}${value.substring(end + 1)}';
  }

  static final _pagePlaceholder = RegExp(
    r'fypage(?:@(-?\d+)@)?(?:\*(\d+)@)?',
  );

  static String _firstValue(String value) {
    return value
        .replaceAll('&amp;', '&')
        .split('&')
        .map((entry) => entry.trim())
        .firstWhere((entry) => entry.isNotEmpty, orElse: () => '');
  }

  static Map<String, String> _parseHeaders(String value) {
    final content = value.substring(1, value.length - 1).trim();
    if (content.isEmpty) return const {};
    try {
      final decoded = jsonDecode(content);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.value != null)
              entry.key.toString(): _decodeConflict(
                entry.value.toString(),
              ),
        };
      }
    } on FormatException {
      // Hiker's compact header syntax is not JSON.
    }
    final headers = <String, String>{};
    for (final entry in content.split('&&')) {
      final separator = entry.indexOf('@');
      if (separator <= 0) continue;
      final name = entry.substring(0, separator).trim();
      var headerValue = entry.substring(separator + 1).trim();
      if (name.isEmpty) continue;
      if (headerValue == 'getTimeStamp()') {
        headerValue = DateTime.now().millisecondsSinceEpoch.toString();
      }
      headers[name] = _decodeConflict(headerValue);
    }
    return headers;
  }

  static String _decodeConflict(String value) {
    return value.replaceAll('；；', ';');
  }
}
