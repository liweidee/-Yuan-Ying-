import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/phone_push_inbox.dart';

/// 源影手机推送服务。
///
/// 只承担 HTTP 传输和静态面板伺服；所有页面导航和输入框操作都交给
/// [PhonePushInbox]，避免网络服务直接耦合 GetX/UI 生命周期。
class PhonePushServer with WidgetsBindingObserver {
  PhonePushServer._();

  static final PhonePushServer instance = PhonePushServer._();

  static const int preferredPort = 12347;
  static const int maxPort = 12360;
  static const int maxActionBodyBytes = 32 * 1024;
  static const String panelAsset = 'assets/web/phone_push/index.html';

  HttpServer? _server;
  int? _port;
  String? _token;
  List<String> _addresses = const [];
  Uint8List? _panelCache;
  bool _observerAttached = false;

  bool get running => _server != null;
  int? get port => _port;
  String? get token => _token;
  List<String> get addresses => List<String>.unmodifiable(_addresses);
  String? get primaryAddress => _addresses.isEmpty ? null : _addresses.first;

  String? urlFor(String address) {
    final currentPort = _port;
    final currentToken = _token;
    if (currentPort == null || currentToken == null) return null;
    return Uri(
      scheme: 'http',
      host: address,
      port: currentPort,
      path: '/push',
      queryParameters: {'token': currentToken},
    ).toString();
  }

  String? get primaryUrl {
    final address = primaryAddress;
    return address == null ? null : urlFor(address);
  }

  Future<void> start() async {
    if (_server != null) return;
    _addresses = await _lanAddresses();
    if (_addresses.isEmpty) {
      throw const SocketException('未找到可用的局域网地址');
    }
    _token = _newToken();

    HttpServer? server;
    Object? lastError;
    for (var candidate = preferredPort; candidate <= maxPort; candidate++) {
      try {
        server = await HttpServer.bind(InternetAddress.anyIPv4, candidate);
        _port = candidate;
        break;
      } catch (error) {
        lastError = error;
      }
    }
    if (server == null) {
      throw lastError ?? const SocketException('手机推送端口绑定失败');
    }

    _server = server;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object error) {
        debugPrint('[PhonePushServer] session error: $error');
      },
    );
    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
    debugPrint('[PhonePushServer] listening on 0.0.0.0:$_port');
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _port = null;
    _token = null;
    _addresses = const [];
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
    if (server != null) {
      await server.close(force: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(stop());
    }
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (request.method == 'OPTIONS') {
        request.response.statusCode = HttpStatus.noContent;
        _setCors(request);
        return;
      }
      if (request.method != 'GET' && request.method != 'POST') {
        await _writeJson(
          request,
          HttpStatus.methodNotAllowed,
          'method_not_allowed',
          '仅支持 GET 和 POST',
        );
        return;
      }

      final path = request.uri.path;
      if (path == '/ping') {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.text;
        request.response.write('yuanying phone push');
        return;
      }
      if (path == '/push' || path == '/') {
        await _servePanel(request);
        return;
      }
      if (path == '/action') {
        await _handleAction(request);
        return;
      }

      await _writeJson(
        request,
        HttpStatus.notFound,
        'not_found',
        'not found',
      );
    } catch (error) {
      debugPrint('[PhonePushServer] request failed: $error');
      try {
        await _writeJson(
          request,
          HttpStatus.internalServerError,
          'server_error',
          '手机推送服务异常：$error',
        );
      } catch (_) {}
    } finally {
      await request.response.close();
    }
  }

  Future<void> _servePanel(HttpRequest request) async {
    final providedToken =
        request.uri.queryParameters['token'] ??
        request.headers.value('x-phone-push-token');
    if (providedToken == null || providedToken != _token) {
      await _writeJson(
        request,
        HttpStatus.unauthorized,
        'unauthorized',
        '推送令牌无效，请重新扫码',
      );
      return;
    }
    _panelCache ??= await _loadPanel();
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType(
      'text',
      'html',
      charset: 'utf-8',
    );
    request.response.headers.set('Cache-Control', 'no-store');
    _setCors(request);
    request.response.add(_panelCache!);
  }

  Future<void> _handleAction(HttpRequest request) async {
    final params = <String, String>{...request.uri.queryParameters};
    if (request.method == 'POST') {
      final contentLength = request.contentLength;
      if (contentLength > maxActionBodyBytes) {
        await _writeJson(
          request,
          HttpStatus.requestEntityTooLarge,
          'body_too_large',
          '请求内容过大',
        );
        return;
      }
      final body = await _readBody(
        request,
        maxBytes: maxActionBodyBytes,
      );
      if (body == null) {
        await _writeJson(
          request,
          HttpStatus.requestEntityTooLarge,
          'body_too_large',
          '请求内容过大',
        );
        return;
      }
      if (body.isNotEmpty) {
        try {
          params.addAll(Uri.splitQueryString(body));
        } catch (_) {
          await _writeJson(
            request,
            HttpStatus.badRequest,
            'bad_form_body',
            '请求表单格式错误',
          );
          return;
        }
      }
    }

    final providedToken =
        params['token'] ?? request.headers.value('x-phone-push-token') ?? '';
    if (_token == null || providedToken != _token) {
      await _writeJson(
        request,
        HttpStatus.unauthorized,
        'unauthorized',
        '推送令牌无效，请重新扫码',
      );
      return;
    }

    final parsed = PhonePushProtocol.parse(params);
    if (!parsed.isSuccess) {
      await _writeJson(
        request,
        HttpStatus.badRequest,
        parsed.errorCode ?? 'bad_request',
        parsed.errorMessage ?? '请求参数错误',
      );
      return;
    }

    final result = await PhonePushInbox.instance.handle(parsed.command!);
    await _writeJson(request, result.statusCode, result.code, result.message);
  }

  Future<Uint8List> _loadPanel() async {
    final data = await rootBundle.load(panelAsset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<String?> _readBody(
    HttpRequest request, {
    required int maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > maxBytes) return null;
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }

  Future<void> _writeJson(
    HttpRequest request,
    int statusCode,
    String code,
    String message,
  ) async {
    request.response.statusCode = statusCode;
    request.response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    request.response.headers.set('Cache-Control', 'no-store');
    _setCors(request);
    request.response.write(
      jsonEncode({
        'ok': statusCode >= 200 && statusCode < 300,
        'code': code,
        'msg': message,
      }),
    );
  }

  void _setCors(HttpRequest request) {
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    request.response.headers.set(
      'Access-Control-Allow-Methods',
      'GET, POST, OPTIONS',
    );
    request.response.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, X-Phone-Push-Token',
    );
  }

  Future<List<String>> _lanAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final candidates = <({String address, String name})>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            candidates.add((address: address.address, name: interface.name));
          }
        }
      }
      candidates.sort((a, b) {
        final score = _addressScore(b.address, b.name).compareTo(
          _addressScore(a.address, a.name),
        );
        if (score != 0) return score;
        return a.address.compareTo(b.address);
      });
      return candidates
          .map((candidate) => candidate.address)
          .toSet()
          .toList(growable: false);
    } catch (error) {
      debugPrint('[PhonePushServer] lan address failed: $error');
      return const [];
    }
  }

  int _addressScore(String address, String interfaceName) {
    var score = 0;
    final name = interfaceName.toLowerCase();
    if (name.contains('wlan') ||
        name.contains('wi-fi') ||
        name.contains('wifi') ||
        name.contains('ethernet') ||
        name.contains('以太网')) {
      score += 20;
    }
    if (name.contains('docker') ||
        name.contains('veth') ||
        name.contains('vmware') ||
        name.contains('virtual') ||
        name.contains('wsl') ||
        name.contains('vethernet')) {
      score -= 40;
    }
    if (address.startsWith('192.168.') || address.startsWith('10.')) {
      score += 10;
    } else if (RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(address)) {
      score += 8;
    }
    return score;
  }

  String _newToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(18, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
