import 'dart:collection';
import 'dart:convert';

class HikerWebResourceRecord {
  const HikerWebResourceRecord({
    required this.url,
    required this.headers,
    required this.method,
    required this.pageUrl,
    required this.detectedAt,
  });

  final String url;
  final Map<String, String> headers;
  final String method;
  final String pageUrl;
  final DateTime detectedAt;

  Map<String, Object?> toJson() => {
    'url': url,
    'headers': headers,
    'method': method,
    'pageUrl': pageUrl,
    'detectedAt': detectedAt.millisecondsSinceEpoch,
  };
}

/// Session-scoped resource registry for one embedded Hiker WebView.
///
/// It intentionally lives only in memory. Page cache, resume state, history
/// and bookmarks belong to the future page-state layer and must not leak into
/// this network/resource contract.
class HikerWebResourceRegistry {
  HikerWebResourceRegistry({this.maxEntries = 512});

  final int maxEntries;
  final LinkedHashMap<String, HikerWebResourceRecord> _records =
      LinkedHashMap<String, HikerWebResourceRecord>();

  List<String> get urls => List.unmodifiable(_records.keys);

  bool get isEmpty => _records.isEmpty;

  int get length => _records.length;

  void record({
    required String url,
    Map<String, String> headers = const {},
    String method = 'GET',
    String pageUrl = '',
    DateTime? detectedAt,
  }) {
    final target = url.trim();
    if (target.isEmpty) return;
    final normalizedHeaders = normalizeHeaders(headers);
    final existing = _records[target];
    _records[target] = HikerWebResourceRecord(
      url: target,
      headers: {
        ...?existing?.headers,
        ...normalizedHeaders,
      },
      method: method.trim().isEmpty
          ? (existing?.method ?? 'GET')
          : method.trim().toUpperCase(),
      pageUrl: pageUrl.trim().isEmpty
          ? (existing?.pageUrl ?? '')
          : pageUrl.trim(),
      detectedAt: detectedAt ?? DateTime.now(),
    );
    while (_records.length > maxEntries) {
      _records.remove(_records.keys.first);
    }
  }

  void recordUrl(String url, {String pageUrl = ''}) {
    record(url: url, pageUrl: pageUrl);
  }

  HikerWebResourceRecord? find(String url) {
    final target = url.trim();
    if (target.isEmpty) return null;
    final exact = _records[target];
    if (exact != null) return exact;
    final normalized = _withoutFragment(target);
    if (normalized == target) return null;
    return _records[normalized];
  }

  Map<String, String> rawHeadersFor(String url) {
    return Map.unmodifiable(find(url)?.headers ?? const <String, String>{});
  }

  Map<String, String> headersForPlayback(
    String url, {
    String? pageUrl,
    String? cookie,
  }) {
    final record = find(url);
    final headers = <String, String>{};
    for (final entry in (record?.headers ?? const <String, String>{}).entries) {
      final lower = entry.key.toLowerCase();
      if (lower == 'accept' ||
          lower == 'range' ||
          lower == 'upgrade-insecure-requests') {
        continue;
      }
      headers[entry.key] = entry.value;
    }
    if (cookie != null &&
        cookie.trim().isNotEmpty &&
        !_hasHeader(headers, 'cookie')) {
      headers['Cookie'] = cookie.trim();
    }
    if (!_hasHeader(headers, 'referer')) {
      final referer = record?.pageUrl.trim().isNotEmpty == true
          ? record!.pageUrl.trim()
          : pageUrl?.trim() ?? '';
      if (referer.isNotEmpty) headers['Referer'] = referer;
    }
    return Map.unmodifiable(headers);
  }

  String headerUrl(
    String url, {
    String? pageUrl,
    String? cookie,
  }) {
    final target = url.trim();
    if (target.isEmpty) return target;
    return '$target;${_headersString(headersForPlayback(target, pageUrl: pageUrl, cookie: cookie))}';
  }

  Map<String, Map<String, String>> get requestHeadersByUrl {
    return Map<String, Map<String, String>>.unmodifiable({
      for (final entry in _records.entries)
        entry.key: Map<String, String>.unmodifiable(entry.value.headers),
    });
  }

  String requestHeadersJson() => jsonEncode(requestHeadersByUrl);

  String requestHeadersJsonFor(String url) {
    return jsonEncode(rawHeadersFor(url));
  }

  List<Map<String, Object?>> get networkRecords {
    return List.unmodifiable([
      for (final record in _records.values) record.toJson(),
    ]);
  }

  String networkRecordsJson() => jsonEncode(networkRecords);

  void clear() => _records.clear();

  static Map<String, String> normalizeHeaders(Map<String, String> headers) {
    final normalized = <String, String>{};
    for (final entry in headers.entries) {
      final name = entry.key.replaceAll(RegExp(r'[\r\n]'), '').trim();
      final value = entry.value
          .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
          .trim();
      if (name.isEmpty || value.isEmpty) continue;
      normalized[name] = value;
    }
    return normalized;
  }

  static bool _hasHeader(Map<String, String> headers, String name) {
    final target = name.toLowerCase();
    return headers.keys.any((key) => key.toLowerCase() == target);
  }

  static String _withoutFragment(String value) {
    final index = value.indexOf('#');
    return index < 0 ? value : value.substring(0, index);
  }

  static String _headersString(Map<String, String> headers) {
    if (headers.isEmpty) return '{}';
    return '{${headers.entries.map((entry) => '${entry.key}@${entry.value.replaceAll(';', '；；')}').join('&&')}}';
  }
}
