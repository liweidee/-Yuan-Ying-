import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/push/services/phone_push_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('手机推送服务可启动、校验令牌并伺服面板', () async {
    final server = PhonePushServer.instance;
    await server.start();
    addTearDown(server.stop);

    expect(server.running, isTrue);
    expect(server.port, isNotNull);
    expect(server.token, isNotEmpty);

    final ping = await _get(
      server.port!,
      '/ping',
    );
    expect(ping.statusCode, HttpStatus.ok);
    expect(ping.body, contains('yuanying phone push'));

    final unauthorized = await _get(
      server.port!,
      '/push',
    );
    expect(unauthorized.statusCode, HttpStatus.unauthorized);

    final panel = await _get(
      server.port!,
      '/push?token=${server.token}',
    );
    expect(panel.statusCode, HttpStatus.ok);
    expect(panel.contentType, contains('text/html'));
    expect(panel.body, contains('源影手机推送'));
    expect(panel.body, contains('data-do="push"'));
    expect(panel.body, contains('添加直播源'));
    expect(panel.body, contains('data-do="live"'));

    final rejectedAction = await _request(
      server.port!,
      method: 'POST',
      path: '/action',
      body: 'do=push&url=https%3A%2F%2Fexample.com%2Fvideo.mp4&token=wrong',
    );
    expect(rejectedAction.statusCode, HttpStatus.unauthorized);

    final unavailableAction = await _request(
      server.port!,
      method: 'POST',
      path: '/action',
      body:
          'do=push&url=https%3A%2F%2Fexample.com%2Fvideo.mp4'
          '&token=${server.token}',
    );
    expect(unavailableAction.statusCode, HttpStatus.serviceUnavailable);

    final invalidAction = await _request(
      server.port!,
      method: 'POST',
      path: '/action',
      body:
          'do=push&url=file%3A%2F%2F%2Fvideo.mp4'
          '&token=${server.token}',
    );
    expect(invalidAction.statusCode, HttpStatus.badRequest);

    final unavailableLiveAction = await _request(
      server.port!,
      method: 'POST',
      path: '/action',
      body:
          'do=live&url=https%3A%2F%2Fexample.com%2Flive.txt'
          '&token=${server.token}',
    );
    expect(unavailableLiveAction.statusCode, HttpStatus.serviceUnavailable);
  });
}

Future<({int statusCode, String contentType, String body})> _get(
  int port,
  String path,
) {
  return _request(port, method: 'GET', path: path);
}

Future<({int statusCode, String contentType, String body})> _request(
  int port, {
  required String method,
  required String path,
  String body = '',
}) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  final bodyBytes = utf8.encode(body);
  final requestHeaders = <String>[
    '$method $path HTTP/1.1',
    'Host: 127.0.0.1:$port',
    if (body.isNotEmpty) 'Content-Type: application/x-www-form-urlencoded',
    if (body.isNotEmpty) 'Content-Length: ${bodyBytes.length}',
    'Connection: close',
  ];
  socket.write('${requestHeaders.join('\r\n')}\r\n\r\n');
  if (bodyBytes.isNotEmpty) socket.add(bodyBytes);
  await socket.flush();
  final response = await utf8.decoder.bind(socket).join();
  final separator = response.indexOf('\r\n\r\n');
  final responseHeaders = separator < 0
      ? response
      : response.substring(0, separator);
  final responseBody = separator < 0 ? '' : response.substring(separator + 4);
  final statusLine = responseHeaders.split('\r\n').first;
  final statusCode = int.parse(statusLine.split(' ')[1]);
  final contentType =
      RegExp(
        r'^content-type:\s*([^;\r\n]+)',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch(responseHeaders)?.group(1)?.trim() ??
      '';
  return (
    statusCode: statusCode,
    contentType: contentType,
    body: responseBody,
  );
}
