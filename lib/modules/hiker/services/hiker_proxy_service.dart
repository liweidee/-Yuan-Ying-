import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:yuanying/http/init.dart';

typedef HikerProxyTransform = Future<Object?> Function(Uri requestUri);

class HikerProxyService {
  HikerProxyService._();

  static final instance = HikerProxyService._();

  HttpServer? _server;
  Future<void>? _starting;
  HikerProxyTransform? _transform;
  String _host = '127.0.0.1';

  Future<String> start({HikerProxyTransform? transform}) async {
    _transform = transform;
    if (_server != null) return _baseUrl;
    final starting = _starting;
    if (starting != null) {
      await starting;
      return _baseUrl;
    }
    final completer = Completer<void>();
    _starting = completer.future;
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server = server;
      _host = await _localIpv4();
      server.listen(_handleRequest);
      completer.complete();
      return _baseUrl;
    } catch (error, stackTrace) {
      completer.completeError(error, stackTrace);
      rethrow;
    } finally {
      _starting = null;
    }
  }

  String get _baseUrl {
    final server = _server;
    if (server == null) return '';
    final token = _token;
    return 'http://$_host:${server.port}/proxy/$token';
  }

  Future<String> _localIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            return address.address;
          }
        }
      }
    } on Object {
      // Use loopback below.
    }
    return '127.0.0.1';
  }

  final String _token = List<int>.generate(
    18,
    (_) => Random.secure().nextInt(256),
  ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();

  Future<void> _handleRequest(HttpRequest request) async {
    if (request.uri.path != '/proxy/$_token') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final transform = _transform;
    if (transform != null) {
      await _handleTransform(request, transform);
      return;
    }
    final target = request.uri.queryParameters['url'] ?? '';
    final uri = Uri.tryParse(target);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    try {
      final headers = _headers(request.uri.queryParameters['headers']);
      final response = await HttpClientFactory.http11Dio.get<List<int>>(
        target,
        options: Options(
          headers: headers,
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          followRedirects: true,
        ),
      );
      final status = response.statusCode ?? 200;
      final bytes = response.data ?? const <int>[];
      final contentType =
          response.headers.value(Headers.contentTypeHeader) ?? '';
      request.response.statusCode = status;
      if (contentType.isNotEmpty) {
        request.response.headers.set(
          HttpHeaders.contentTypeHeader,
          contentType,
        );
      }
      final isM3u8 =
          uri.path.toLowerCase().endsWith('.m3u8') ||
          contentType.contains('mpegurl');
      if (isM3u8) {
        final text = utf8.decode(bytes, allowMalformed: true);
        request.response.write(_rewriteM3u8(text, uri));
      } else {
        request.response.add(bytes);
      }
      await request.response.close();
    } catch (error) {
      request.response.statusCode = HttpStatus.badGateway;
      request.response.write(error);
      await request.response.close();
    }
  }

  Future<void> _handleTransform(
    HttpRequest request,
    HikerProxyTransform transform,
  ) async {
    try {
      final result = await transform(request.uri);
      if (result is Map) {
        final status = int.tryParse(result['statusCode']?.toString() ?? '');
        request.response.statusCode = status ?? HttpStatus.ok;
        final headers = result['headers'];
        if (headers is Map) {
          for (final entry in headers.entries) {
            if (entry.value != null) {
              request.response.headers.set(
                entry.key.toString(),
                entry.value.toString(),
              );
            }
          }
        }
        if (request.response.headers.value(HttpHeaders.contentTypeHeader) ==
            null) {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
        }
        request.response.add(
          utf8.encode(result['body']?.toString() ?? ''),
        );
      } else if (result == null) {
        request.response.statusCode = HttpStatus.badGateway;
        request.response.add(
          utf8.encode('Hiker proxy returned no response'),
        );
      } else {
        request.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        request.response.add(utf8.encode(result.toString()));
      }
      await request.response.close();
    } catch (error) {
      request.response.statusCode = HttpStatus.badGateway;
      request.response.add(utf8.encode(error.toString()));
      await request.response.close();
    }
  }

  Map<String, String> _headers(String? value) {
    if (value == null || value.isEmpty) return const {};
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.value != null) entry.key.toString(): entry.value.toString(),
      };
    } on FormatException {
      return const {};
    }
  }

  String _rewriteM3u8(String source, Uri base) {
    final lines = source.split('\n');
    final output = <String>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('#EXT-X-KEY:')) {
        output.add(
          line.replaceAllMapped(
            RegExp(r'URI="([^"]+)"'),
            (match) => 'URI="${_proxy(base.resolve(match[1]!))}"',
          ),
        );
      } else if (trimmed.isEmpty || trimmed.startsWith('#')) {
        output.add(line);
      } else {
        output.add(_proxy(base.resolve(trimmed)));
      }
    }
    return output.join('\n');
  }

  String _proxy(Uri target) {
    return '$_baseUrl?url=${Uri.encodeComponent(target.toString())}';
  }
}
