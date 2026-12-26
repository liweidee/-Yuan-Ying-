import 'package:json5/json5.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';

class HikerPlaybackEntry {
  const HikerPlaybackEntry({
    required this.name,
    required this.url,
    this.headers = const {},
    this.isMusic = false,
    this.isVideo = false,
  });

  final String name;
  final String url;
  final Map<String, String> headers;
  final bool isMusic;
  final bool isVideo;
}

/// Hiker 视频播放前的地址规范化。
///
/// 播放器内核支持随数据源传递完整请求头，因此普通远端地址应保持直链，
/// 请求头由 Episode/DataSource 一路传递。只有规则本身已经返回本地媒体代理
/// 地址时，才在这里补齐插件代理要求的鉴权。
abstract final class HikerPlaybackUrlRouter {
  static String resolve(
    HikerPlaybackEntry entry, {
    required int proxyPort,
    required String proxyAuth,
  }) {
    final uri = Uri.tryParse(entry.url);
    if (uri != null && uri.scheme.toLowerCase() == 'file') {
      return entry.url;
    }

    final localProxy = ProxyContract.parseLocalMediaProxyInput(
      entry.url,
      activePort: proxyPort,
    );
    if (localProxy != null) {
      return ProxyContract.normalizeMediaProxyUrl(
        entry.url,
        port: proxyPort,
        auth: proxyAuth,
      );
    }
    if (ProxyContract.isSourceProxyUrl(entry.url)) {
      return entry.url;
    }
    return entry.url;
  }
}

class HikerPlaybackTarget {
  const HikerPlaybackTarget(this.entries);

  final List<HikerPlaybackEntry> entries;

  bool get isEmpty => entries.isEmpty;

  static HikerPlaybackTarget parse(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return const HikerPlaybackTarget([]);
    final payload = value.startsWith('x5Play://')
        ? value.substring('x5Play://'.length)
        : value;
    if (!payload.startsWith('{') && !payload.startsWith('[')) {
      return const HikerPlaybackTarget([]);
    }
    try {
      final decoded = JSON5.parse(payload);
      if (decoded is List) {
        return HikerPlaybackTarget(_fromList(decoded));
      }
      if (decoded is! Map) return const HikerPlaybackTarget([]);
      final urls = decoded['urls'] ?? decoded['url'];
      final names = decoded['names'] ?? decoded['name'];
      final headers = decoded['headers'];
      final urlList = urls is List ? urls : [urls];
      final nameList = names is List ? names : [names];
      final headerList = headers is List ? headers : [headers];
      final entries = <HikerPlaybackEntry>[];
      for (var index = 0; index < urlList.length; index++) {
        final entry = _entry(
          url: urlList[index],
          name: index < nameList.length ? nameList[index] : '',
          headers: index < headerList.length ? headerList[index] : null,
          index: index,
        );
        if (entry != null) entries.add(entry);
      }
      return HikerPlaybackTarget(entries);
    } on FormatException {
      return const HikerPlaybackTarget([]);
    }
  }

  static HikerPlaybackEntry? parseMediaEntry(String raw) {
    final rawFlags = raw.toLowerCase();
    var value = HikerUrlFlags.parse(raw).cleanUrl.trim();
    if (value.isEmpty) return null;
    if (value.startsWith('video://')) {
      value = value.substring('video://'.length);
    }
    final request = HikerUrlCodec.parseRequest(value);
    final headers = <String, String>{...request.headers};
    value = request.url;
    for (final marker in const ['@headers=', '#headers=']) {
      final start = value.indexOf(marker);
      if (start < 0) continue;
      final jsonStart = value.indexOf('{', start);
      final jsonEnd = value.lastIndexOf('}');
      if (jsonStart < 0 || jsonEnd <= jsonStart) continue;
      try {
        final decoded = JSON5.parse(value.substring(jsonStart, jsonEnd + 1));
        if (decoded is Map) {
          headers.addAll(_headers(decoded));
        }
      } on FormatException {
        continue;
      }
      value =
          '${value.substring(0, start)}'
          '${value.substring(jsonEnd + 1)}';
    }
    value = HikerUrlFlags.parse(value).cleanUrl.trim();
    if (value.isEmpty) return null;
    return HikerPlaybackEntry(
      name: '',
      url: value,
      headers: headers,
      isMusic: rawFlags.contains('#ismusic=true#'),
      isVideo: rawFlags.contains('#isvideo=true#'),
    );
  }

  static List<HikerPlaybackEntry> _fromList(List<dynamic> values) {
    final entries = <HikerPlaybackEntry>[];
    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      if (value is! Map) continue;
      final entry = _entry(
        url: value['url'],
        name: value['name'] ?? value['title'],
        headers: value['headers'],
        index: index,
      );
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  static HikerPlaybackEntry? _entry({
    required Object? url,
    required Object? name,
    required Object? headers,
    required int index,
  }) {
    final rawUrl = url?.toString().trim() ?? '';
    if (rawUrl.isEmpty) return null;
    final parsed = _parseMediaUrl(rawUrl);
    if (parsed.url.isEmpty) return null;
    final entryName = name?.toString().trim() ?? '';
    return HikerPlaybackEntry(
      name: entryName.isEmpty ? '线路 ${index + 1}' : entryName,
      url: parsed.url,
      headers: {..._headers(headers), ...parsed.headers},
      isMusic: parsed.isMusic,
      isVideo: parsed.isVideo,
    );
  }

  static ({
    String url,
    Map<String, String> headers,
    bool isMusic,
    bool isVideo,
  })
  _parseMediaUrl(
    String value,
  ) {
    var target = value.trim();
    if (target.startsWith('video://')) {
      target = target.substring('video://'.length);
    }
    final request = HikerUrlCodec.parseRequest(target);
    final uri = Uri.tryParse(request.url);
    var url = uri?.replace(fragment: '').toString() ?? request.url;
    if (url.endsWith('#')) {
      url = url.substring(0, url.length - 1);
    }
    final lower = value.toLowerCase();
    return (
      url: url,
      headers: request.headers,
      isMusic: lower.contains('#ismusic=true#'),
      isVideo: lower.contains('#isvideo=true#'),
    );
  }

  static Map<String, String> _headers(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }
}
