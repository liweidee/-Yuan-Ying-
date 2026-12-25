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
    // @rule/@lazyRule 后面是可执行 JavaScript，里面经常包含
    // "#isVideo=true#"、"#noLoading#" 等字符串。这些标记属于脚本返回值，
    // 不是当前点击链接的页面标记。海阔先拆出规则正文再交给媒体分发器，
    // 因而只能清理修饰符前面的路由部分；若对整段做 replaceAll，会把规则
    // 生成的播放标记一起删掉，最终把直链误送到 WebView。
    final modifierIndex = _ruleModifierIndex(source);
    var route = modifierIndex < 0 ? source : source.substring(0, modifierIndex);
    final scriptSuffix = modifierIndex < 0
        ? ''
        : source.substring(modifierIndex);
    final found = <String>{};
    for (final tag in clearableTags) {
      if (!route.contains(tag)) continue;
      found.add(tag);
      route = route.replaceAll(tag, '');
    }
    // Hiker 允许在链接任意位置插入成对的 #展示标识#（关键词、旧缓存标记
    // 等）。它们用于展示和分组，不参与真正的导航；路由前统一剥离，避免
    // 历史/收藏恢复时把标识误当成 URL fragment。
    route = route.replaceAllMapped(
      RegExp(
        r'#(?:page=[^#\s]+|noCache|[^#\s]*[\u3400-\u9fff][^#\s]*)#',
      ),
      (match) {
        final marker = match.group(0)!;
        found.add(marker);
        return '';
      },
    );
    int? threads;
    route = route.replaceAllMapped(_threadsTag, (match) {
      found.add(match.group(0)!);
      threads = int.tryParse(match.group(1) ?? '');
      return '';
    });
    final clean = '$route$scriptSuffix';
    return HikerUrlFlags(
      source: source,
      cleanUrl: clean,
      tags: Set.unmodifiable(found),
      threads: threads,
    );
  }

  static int _ruleModifierIndex(String value) {
    final indexes = [
      value.indexOf('@rule='),
      value.indexOf('@lazyRule='),
    ].where((index) => index >= 0);
    return indexes.isEmpty
        ? -1
        : indexes.reduce((left, right) => left < right ? left : right);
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
  /// 判断规则地址里是否有真正参与翻页的 `fypage` 模板。
  ///
  /// 海阔的列表页用 `?pg=fypage` 或路径 `/fypage.html` 接收页码；
  /// `hiker://empty##fypage` 只是在空地址的展示片段里放了标记，执行时不会
  /// 生成下一页请求。工具型单页小程序常用这种占位地址，不能仅凭全串包含
  /// `fypage` 就把它当成无限列表。
  static bool hasMeaningfulPaginationMarker(String input) {
    final clean = HikerUrlFlags.parse(input).cleanUrl.trim();
    if (clean.isEmpty) return false;
    final route = clean.split('#').first;
    return route.contains('fypage');
  }

  /// 复刻海阔 883 `StringUtil.getHomeUrl`：取出规则/页面地址中的 HTTP(S)
  /// 来源并折算为网站根地址。
  static String? websiteHomeUrl(String input) {
    var value = HikerUrlFlags.parse(input).cleanUrl.trim();
    if (value.isEmpty) return null;

    final lazyIndex = value.indexOf('@lazyRule=');
    final ruleIndex = value.indexOf('@rule=');
    final modifierIndex =
        [
              lazyIndex,
              ruleIndex,
            ]
            .where((index) => index >= 0)
            .fold<int?>(
              null,
              (current, index) =>
                  current == null || index < current ? index : current,
            );
    if (modifierIndex != null) value = value.substring(0, modifierIndex);

    final firstPage = RegExp(r'\[firstPage=([^\]]+)\]').firstMatch(value);
    if (firstPage != null) value = firstPage.group(1)!.trim();

    value = value.split(';').first.trim();
    if (value.isEmpty) return null;

    final lowerValue = value.toLowerCase();
    final encodedMarker = lowerValue.indexOf(
      'hiker://empty##https%3a%2f%2f',
    );
    if (encodedMarker >= 0 ||
        lowerValue.contains('hiker://empty##http%3a%2f%2f')) {
      final encoded = value
          .substring('hiker://empty##'.length)
          .split(';')
          .first
          .trim();
      try {
        value = Uri.decodeFull(encoded);
      } on ArgumentError {
        return null;
      }
    } else {
      final lower = value.toLowerCase();
      final httpIndex = lower.indexOf('http://');
      final httpsIndex = lower.indexOf('https://');
      final index = switch ((httpIndex, httpsIndex)) {
        (-1, -1) => -1,
        (-1, final https) => https,
        (final http, -1) => http,
        (final http, final https) => http < https ? http : https,
      };
      if (index < 0) return null;
      value = value.substring(index);
    }

    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return '$scheme://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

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
