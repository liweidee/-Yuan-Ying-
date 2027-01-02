import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_paths.dart';
import 'package:yuanying/modules/plugin_center/services/service_manager.dart';

class PanDriverException implements Exception {
  const PanDriverException({
    required this.code,
    required this.message,
    this.retryable = false,
    this.statusCode,
    this.web,
  });

  final String code;
  final String message;
  final bool retryable;
  final int? statusCode;
  final Map<String, dynamic>? web;

  @override
  String toString() => message;
}

/// pan-driver 的本机传输层。这里不解释账号字段，只负责鉴权与协议信封。
class PanDriverClient {
  PanDriverClient({Uri? baseUri, Future<String?> Function()? tokenProvider})
    : this._(baseUri, tokenProvider);

  PanDriverClient._(this._baseUri, this._tokenProvider);

  static final PanDriverClient instance = PanDriverClient();
  static const String serviceId = 'svc-mkt-pan-driver';
  static const int defaultPort = 5870;

  Uri? _baseUri;
  final Future<String?> Function()? _tokenProvider;

  Future<Uri> _endpoint() async {
    final configured = _baseUri;
    if (configured != null) return configured;
    final port = ServiceManager.instance.find(serviceId)?.port ?? defaultPort;
    final value = Uri.parse('http://127.0.0.1:$port');
    _baseUri = value;
    return value;
  }

  Future<String?> _token() async {
    final provider = _tokenProvider;
    if (provider != null) return provider();
    try {
      final root = await PluginPaths.dataRoot();
      final file = File(p.join(root.path, 'pan-driver', 'token'));
      if (!file.existsSync()) return null;
      final value = (await file.readAsString()).trim();
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> health() =>
      _request('GET', '/health', authenticated: false);

  Future<List<Map<String, dynamic>>> drives() async {
    final payload = await _request('GET', '/drives');
    return _maps(payload['data'], 'drives');
  }

  Future<Map<String, dynamic>> loginStart(
    String provider,
    String mode, {
    Map<String, dynamic> input = const {},
  }) => _data(
    'POST',
    '/drives/$provider/login/start',
    body: {'mode': mode, 'input': input},
  );

  Future<Map<String, dynamic>> loginPoll(
    String provider,
    String flowId, {
    Map<String, dynamic> input = const {},
  }) => _data(
    'POST',
    '/drives/$provider/login/poll',
    body: {'flowId': flowId, 'input': input},
  );

  Future<Map<String, dynamic>> probe(
    String provider,
    Map<String, dynamic> auth,
  ) => _data('POST', '/drives/$provider/probe', body: {'auth': auth});

  Future<Map<String, dynamic>> personalList(
    String provider, {
    String parent = '0',
    required Map<String, dynamic> auth,
  }) => _data(
    'POST',
    '/drives/$provider/list',
    body: {'parent': parent, 'auth': auth},
  );

  Future<Map<String, dynamic>> personalFileUrl(
    String provider, {
    required Map<String, dynamic> file,
    required Map<String, dynamic> auth,
    bool forPlayback = true,
  }) => _data(
    'POST',
    '/drives/$provider/file_url',
    body: {'file': file, 'auth': auth, 'forPlayback': forPlayback},
  );

  Future<Map<String, dynamic>> check(List<Map<String, dynamic>> items) =>
      _data('POST', '/pan/check', body: {'items': items});

  Future<Map<String, dynamic>> resolveShare({
    required String provider,
    required String url,
    String password = '',
    Map<String, dynamic>? auth,
  }) => _data(
    'POST',
    '/pan/share/resolve',
    body: {
      'type': provider,
      'url': url,
      'password': password,
      'auth': ?auth,
    },
  );

  Future<Map<String, dynamic>> shareList({
    required String provider,
    required Map<String, dynamic> share,
    required String parent,
    Map<String, dynamic>? auth,
  }) => _data(
    'POST',
    '/pan/share/list',
    body: {
      'type': provider,
      'share': share,
      'parent': parent,
      'auth': ?auth,
    },
  );

  Future<Map<String, dynamic>> shareFileUrl({
    required String provider,
    required Map<String, dynamic> share,
    required Map<String, dynamic> file,
    Map<String, dynamic>? auth,
    bool forPlayback = true,
  }) => _data(
    'POST',
    '/pan/share/file_url',
    body: {
      'type': provider,
      'share': share,
      'file': file,
      'auth': ?auth,
      'forPlayback': forPlayback,
    },
  );

  Future<Map<String, dynamic>> cleanup(
    String token, {
    Map<String, dynamic>? auth,
  }) => _data(
    'POST',
    '/pan/cleanup',
    body: {'token': token, 'auth': ?auth},
  );

  Future<Map<String, dynamic>> _data(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final payload = await _request(method, path, body: body);
    final data = payload['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return const <String, dynamic>{};
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final endpoint = await _endpoint();
    final headers = <String, dynamic>{};
    if (authenticated) {
      final token = await _token();
      if (token == null || token.isEmpty) {
        throw const PanDriverException(
          code: 'token_unavailable',
          message: '本地网盘驱动尚未就绪，请查看服务状态',
        );
      }
      headers['Authorization'] = 'Bearer $token';
    }

    Response<dynamic> response;
    try {
      response = await HttpClientFactory.dio.request<dynamic>(
        endpoint.resolve(path).toString(),
        data: body,
        options: Options(
          method: method,
          headers: headers,
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 600,
          receiveTimeout: const Duration(minutes: 20),
        ),
      );
    } on DioException catch (error) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        throw const PanDriverException(
          code: 'client_timeout',
          message: '本地网盘驱动响应超时，请稍后重试',
          retryable: true,
        );
      }
      throw const PanDriverException(
        code: 'local_service_unreachable',
        message: '无法连接本地网盘驱动，请确认服务已启动',
        retryable: true,
      );
    }

    dynamic decoded;
    try {
      final text = response.data?.toString().trim() ?? '';
      decoded = text.isEmpty ? const {} : jsonDecode(text);
    } catch (_) {
      throw PanDriverException(
        code: 'invalid_response',
        message: '本地网盘驱动返回了无法识别的数据',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw PanDriverException(
        code: 'invalid_response',
        message: '本地网盘驱动返回了无法识别的数据',
        statusCode: response.statusCode,
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    if (response.statusCode == 200 && map['ok'] == true) return map;

    final rawError = map['error'];
    final error = rawError is Map ? rawError : const <dynamic, dynamic>{};
    final rawWeb = map['web'];
    throw PanDriverException(
      code: error['code']?.toString() ?? 'http_${response.statusCode ?? 0}',
      message: error['message']?.toString() ?? '本地网盘驱动请求失败',
      retryable: error['retryable'] == true,
      statusCode: response.statusCode,
      web: rawWeb is Map ? Map<String, dynamic>.from(rawWeb) : null,
    );
  }

  static List<Map<String, dynamic>> _maps(dynamic value, String label) {
    if (value is! List) {
      throw PanDriverException(
        code: 'invalid_response',
        message: '本地网盘驱动返回的$label列表格式无效',
      );
    }
    final result = <Map<String, dynamic>>[];
    for (final item in value) {
      if (item is! Map) continue;
      result.add(Map<String, dynamic>.from(item));
    }
    return result;
  }
}
