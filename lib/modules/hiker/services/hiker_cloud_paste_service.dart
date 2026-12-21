import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:yuanying/http/init.dart';

class HikerCloudPasteProvider {
  const HikerCloudPasteProvider({
    required this.name,
    required this.kind,
  });

  final String name;
  final HikerCloudPasteKind kind;
}

enum HikerCloudPasteKind { netCut, bailan, cmd }

class HikerCloudPasteEntry {
  const HikerCloudPasteEntry({
    required this.token,
    this.title,
  });

  final String token;
  final String? title;

  String get displayTitle {
    final value = title?.trim() ?? '';
    return value.isEmpty ? token : value;
  }
}

class HikerCloudPasteService {
  HikerCloudPasteService({Dio? dio})
    : _dio = dio ?? HttpClientFactory.http11Dio;

  final Dio _dio;

  static const defaultProviderName = '云剪贴板6';

  static final RegExp _cloudTokenPattern = RegExp(
    r'(?:云(?:2|5|6|7|9|10)oooole/[^\s]+|'
    r'https?://(?:netcut\.cn|pasteme\.tyrantg\.com|cmd\.im|'
    r'note\.ms|txtpbbd\.cn|hassdtebin\.com)/[^\s]+)',
    caseSensitive: false,
  );
  static final RegExp _titlePattern = RegExp(
    r'^(?:小程序|插件)\s*[：:]\s*(.+)$',
  );

  static const providers = <HikerCloudPasteProvider>[
    HikerCloudPasteProvider(name: '云剪贴板6', kind: HikerCloudPasteKind.bailan),
    HikerCloudPasteProvider(name: '云剪贴板2', kind: HikerCloudPasteKind.netCut),
    HikerCloudPasteProvider(name: '云剪贴板5', kind: HikerCloudPasteKind.cmd),
  ];

  static List<String> getPastes() => [
    for (final provider in providers) provider.name,
  ];

  static List<HikerCloudPasteEntry> extractEntries(String input) {
    final lines = input.split(RegExp(r'[\r\n]+'));
    final entries = <HikerCloudPasteEntry>[];
    final seen = <String>{};
    for (var index = 0; index < lines.length; index++) {
      final match = _cloudTokenPattern.firstMatch(lines[index]);
      if (match == null) continue;
      final token = _normalizeToken(match.group(0)!);
      if (token.isEmpty) continue;

      String? title;
      for (
        var next = index + 1;
        next < lines.length && next <= index + 4;
        next++
      ) {
        final line = lines[next].trim();
        if (line.isEmpty) continue;
        if (_cloudTokenPattern.hasMatch(line)) break;
        final titleMatch = _titlePattern.firstMatch(line);
        if (titleMatch != null) {
          title = titleMatch.group(1)?.trim();
        }
        break;
      }
      final key = '$token\u0000${title ?? ''}';
      if (!seen.add(key)) continue;
      entries.add(HikerCloudPasteEntry(token: token, title: title));
    }
    return entries;
  }

  static bool containsCloudToken(String input) =>
      _cloudTokenPattern.hasMatch(input);

  Future<String> sharePaste(
    String content, {
    String provider = defaultProviderName,
    String? title,
    String label = '小程序',
  }) async {
    if (content.trim().isEmpty) return 'error:分享内容不能为空';
    final selected = providers
        .where((item) => item.name == provider)
        .firstOrNull;
    if (selected == null) return 'error:找不到对应的云剪贴板';
    try {
      final String token;
      switch (selected.kind) {
        case HikerCloudPasteKind.netCut:
          token = await _shareNetCut(content);
        case HikerCloudPasteKind.bailan:
          token = await _shareBailan(content);
        case HikerCloudPasteKind.cmd:
          token = await _shareCmd(content);
      }
      if (token.startsWith('error:')) return token;
      return formatSharedToken(token, title: title, label: label);
    } catch (error) {
      return 'error:$error';
    }
  }

  static String formatSharedToken(
    String token, {
    String? title,
    String label = '小程序',
  }) {
    final normalizedTitle = title?.trim() ?? '';
    if (normalizedTitle.isEmpty) return token;
    return '$token\n\n${label.trim().isEmpty ? '小程序' : label.trim()}：'
        '$normalizedTitle';
  }

  Future<String> parsePaste(String value) async {
    final entries = extractEntries(value);
    final text = entries.isNotEmpty
        ? entries.first.token
        : value
              .replaceAll(RegExp(r'\s+'), '')
              .split('小程序：')
              .first
              .split('插件：')
              .first
              .trim();
    if (text.isEmpty) return 'error:云剪贴板地址不能为空';
    try {
      if (_isNetCut(text)) return await _parseNetCut(text);
      if (_isBailan(text)) return await _parseBailan(text);
      if (_isCmd(text)) return await _parseCmd(text);
      return 'error:找不到可解析的云剪贴板';
    } catch (error) {
      return 'error:$error';
    }
  }

  Future<String> _shareNetCut(String content) async {
    final key = '1r2z${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final response = await _dio.post<String>(
      'https://api.textdb.online/update/',
      data: {
        'key': key,
        'value': _safeBase64(content),
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
      ),
    );
    final json = _jsonMap(response.data);
    if (json?['status'] != 1 || json?['data'] is! Map) {
      return 'error:${json?['error'] ?? 'NetCut 上传失败'}';
    }
    final returnedKey = (json!['data'] as Map)['key']?.toString() ?? '';
    if (returnedKey.isEmpty) return 'error:response.key is empty';
    return '云2oooole/apidb/$returnedKey';
  }

  Future<String> _shareBailan(String content) async {
    final response = await _dio.post<String>(
      'https://pasteme.tyrantg.com/api/create',
      data: {'lang': 'plain', 'content': content},
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        headers: const {'Referer': 'https://pasteme.tyrantg.com/'},
      ),
    );
    final json = _jsonMap(response.data);
    final data = json?['data'];
    final path = data is Map ? data['path']?.toString() : null;
    if (json?['return_code'] != 0 || path == null || path.isEmpty) {
      return 'error:${json?['message'] ?? 'Bailan 上传失败'}';
    }
    return '云6oooole/xxxxxx/$path';
  }

  Future<String> _shareCmd(String content) async {
    final response = await _dio.post<String>(
      'https://cmd.im/',
      data: {'txt': content},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        followRedirects: false,
        validateStatus: (status) => status != null && status < 500,
        headers: const {
          'Host': 'cmd.im',
          'Origin': 'https://cmd.im',
          'Referer': 'https://cmd.im/',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36',
        },
      ),
    );
    final location = response.headers.value('location') ?? '';
    if (location.isEmpty) return 'error:cmd.im 没有返回分享路径';
    return '云5oooole${location.startsWith('/') ? location : '/$location'}';
  }

  Future<String> _parseNetCut(String value) async {
    if (value.contains('/apidb/')) {
      final key = value.split('/apidb/').last.split('\n').first;
      final response = await _dio.get<String>(
        'https://textdb.online/$key',
        options: Options(responseType: ResponseType.plain),
      );
      return _safeBase64Decode(
        response.data ?? '',
        orError: 'error:NetCut 内容为空',
      );
    }
    final id = value.split('/p/').last.split('\n').first;
    final response = await _dio.post<String>(
      'http://netcut.cn/api/note2/info/?note_id=$id',
      options: Options(responseType: ResponseType.plain),
    );
    final json = _jsonMap(response.data);
    final data = json?['data'];
    return data is Map
        ? (data['note_content']?.toString() ?? 'error:')
        : 'error:';
  }

  Future<String> _parseBailan(String value) async {
    final url = value
        .replaceFirst('云6oooole', 'https://pasteme.tyrantg.com')
        .replaceFirst('/xxxxxx/', '/api/getContent/')
        .split('\n')
        .first;
    final response = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Referer': 'https://pasteme.tyrantg.com/'},
      ),
    );
    final json = _jsonMap(response.data);
    final data = json?['data']?.toString() ?? '';
    return data.isEmpty ? 'error:' : data;
  }

  Future<String> _parseCmd(String value) async {
    final url = value
        .replaceFirst('云5oooole', 'https://cmd.im')
        .split('\n')
        .first;
    final response = await _dio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain),
    );
    final document = html_parser.parse(response.data ?? '');
    final element = document.querySelector('.test_box');
    final data = element?.text.trim() ?? '';
    return data.isEmpty ? 'error:' : data;
  }

  static bool _isNetCut(String value) =>
      value.startsWith('云2oooole/') ||
      value.startsWith('https://netcut.cn/') ||
      value.startsWith('http://netcut.cn/');

  static bool _isBailan(String value) =>
      value.startsWith('云6oooole/') ||
      value.startsWith('https://pasteme.tyrantg.com/');

  static bool _isCmd(String value) =>
      value.startsWith('云5oooole/') || value.startsWith('https://cmd.im/');

  static String _normalizeToken(String value) {
    return value.trim().replaceAll(RegExp(r'[\\，。,；;：:！？!?）)\]}】]+$'), '');
  }

  static Map<String, dynamic>? _jsonMap(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map
          ? decoded.map((key, value) => MapEntry(key.toString(), value))
          : null;
    } on FormatException {
      return null;
    }
  }

  static String _safeBase64(String value) {
    return base64Url.encode(utf8.encode(value)).replaceAll('=', '');
  }

  static String _safeBase64Decode(String value, {required String orError}) {
    var text = value.trim().replaceAll(RegExp(r'\s+'), '');
    if (text.isEmpty) return orError;
    text = text.replaceAll('-', '+').replaceAll('_', '/');
    final padding = (4 - text.length % 4) % 4;
    text += '=' * padding;
    try {
      return utf8.decode(base64Decode(text));
    } on FormatException {
      return orError;
    }
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
