import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

abstract final class HikerWebBridgeHost {
  static Dio? _fallbackClient;

  static Dio get _client {
    try {
      return HttpClientFactory.http11Dio;
    } catch (_) {
      return _fallbackClient ??= Dio(
        BaseOptions(validateStatus: (_) => true),
      );
    }
  }

  static Future<String> fetch(String url, String rawOptions) async {
    final options = _jsonMap(rawOptions);
    final headers = _headers(options['headers']);
    final method = (options['method']?.toString() ?? 'GET').toUpperCase();
    final body = options['body'] ?? options['data'];
    final withHeaders = options['withHeaders'] == true;
    final withStatusCode = options['withStatusCode'] == true;
    final responseType = options['responseType']?.toString() ?? '';
    final timeoutMs = int.tryParse(options['timeout']?.toString() ?? '');
    try {
      final response = await _client.request<String>(
        url,
        data: body,
        options: Options(
          method: method,
          headers: headers,
          responseType: ResponseType.plain,
          followRedirects: options['redirect'] != false,
          receiveTimeout: timeoutMs == null
              ? null
              : Duration(milliseconds: timeoutMs),
          validateStatus: (_) => true,
        ),
      );
      var result = response.data ?? '';
      if (responseType == 'json') return result;
      if (responseType == 'arraybuffer') {
        result = base64Encode(utf8.encode(result));
      }
      if (!withHeaders && !withStatusCode) return result;
      return jsonEncode({
        'body': result,
        'headers': _responseHeaders(response.headers),
        'url': response.realUri.toString(),
        'statusCode': response.statusCode ?? 0,
      });
    } catch (error) {
      if (!withHeaders && !withStatusCode) {
        return 'error:$error';
      }
      return jsonEncode({
        'body': '',
        'headers': const <String, String>{},
        'url': url,
        'statusCode': 0,
        'error': error.toString(),
      });
    }
  }

  static Future<bool> writeFile(
    String target,
    String content, {
    Directory? root,
  }) async {
    final value = target.trim();
    if (value.isEmpty) return false;
    final paths = await HikerPaths.open(root: root);
    final String candidate;
    if (value.startsWith('hiker://files/')) {
      candidate = path.join(
        paths.root.path,
        value.substring('hiker://files/'.length),
      );
    } else if (value.startsWith('file://')) {
      candidate = File.fromUri(Uri.parse(value)).path;
    } else {
      candidate = value;
    }
    final normalized = path.normalize(path.absolute(candidate));
    if (!HikerPaths.isWithin(paths.root, normalized)) return false;
    final file = File(normalized);
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
    return true;
  }

  static Map<String, dynamic> _jsonMap(String value) {
    final text = value.trim();
    if (text.isEmpty) return const {};
    try {
      final decoded = jsonDecode(text);
      return decoded is Map
          ? decoded.map((key, value) => MapEntry(key.toString(), value))
          : const {};
    } on FormatException {
      return const {};
    }
  }

  static Map<String, String> _headers(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  static Map<String, String> _responseHeaders(Headers headers) {
    return {
      for (final entry in headers.map.entries)
        entry.key: entry.value.join(', '),
    };
  }
}
