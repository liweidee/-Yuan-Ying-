import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/media_proxy/media_proxy_server.dart';

void main() {
  test('local media proxy URL receives current auth without losing target', () {
    const source =
        'http://127.0.0.1:5575/proxy?thread=6&chunkSize=256'
        '&url=https%3A%2F%2Fexample.com%2Fvideo%3Fx%3D1%26y%3D2&auth=old';

    final result = MediaProxyBackend.authorizeLocalProxyUrl(
      source,
      port: 5575,
      auth: 'current-token',
    );
    final uri = Uri.parse(result);

    expect(uri.queryParameters['auth'], 'current-token');
    expect(uri.queryParameters['thread'], '6');
    expect(uri.queryParameters['url'], 'https://example.com/video?x=1&y=2');
  });

  test('media proxy auth rewrite ignores remote and ad-block URLs', () {
    const remoteM3u8 =
        'https://cdn.example.com/live/index.m3u8?token=remote-token';
    const adBlockUrl =
        'http://127.0.0.1:49152/adblock?url=aHR0cHM6Ly9leGFtcGxlLmNvbQ==';

    expect(
      MediaProxyBackend.authorizeLocalProxyUrl(
        remoteM3u8,
        port: 5575,
        auth: 'current-token',
      ),
      remoteM3u8,
    );
    expect(
      MediaProxyBackend.authorizeLocalProxyUrl(
        adBlockUrl,
        port: 5575,
        auth: 'current-token',
      ),
      adBlockUrl,
    );
  });

  test('legacy local proxy port is rewritten to the active backend port', () {
    const source =
        'http://127.0.0.1:5575/proxy?thread=6&chunkSize=256'
        '&url=https%3A%2F%2Fexample.com%2Fvideo.mp4'
        '&header=%7B%22Cookie%22%3A%22a%3Db%22%7D';

    final result = MediaProxyBackend.authorizeLocalProxyUrl(
      source,
      port: 5576,
      auth: 'current-token',
    );
    final uri = Uri.parse(result);

    expect(uri.port, 5576);
    expect(uri.path, '/mediaProxy');
    expect(uri.queryParameters['auth'], 'current-token');
  });

  test('active backend port is recognized without legacy query markers', () {
    const source =
        'http://localhost:5576/proxy?url=https%3A%2F%2Fexample.com%2Fa.mp4';

    final result = MediaProxyBackend.authorizeLocalProxyUrl(
      source,
      port: 5576,
      auth: 'current-token',
    );
    final uri = Uri.parse(result);

    expect(uri.port, 5576);
    expect(uri.path, '/mediaProxy');
    expect(uri.queryParameters['auth'], 'current-token');
  });

  test(
    'builtin media proxy supports canonical and legacy media URLs',
    () async {
      String? forwardedHeader;
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        forwardedHeader = request.headers.value('x-test');
        final body = utf8.encode('proxy-ok');
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.text;
        request.response.contentLength = body.length;
        request.response.add(body);
        await request.response.close();
      });

      final proxy = MediaProxyServer(port: 0, log: (_) {});
      await proxy.start();
      final headers = Uri.encodeQueryComponent(
        jsonEncode({'X-Test': 'canonical'}),
      );
      final target = Uri.encodeQueryComponent(
        'http://127.0.0.1:${upstream.port}/media',
      );

      try {
        final client = HttpClient();
        final request = await client.getUrl(
          Uri.parse(
            'http://127.0.0.1:${proxy.actualPort}/mediaProxy'
            '?url=$target&headers=$headers&auth=builtin-ignores-auth',
          ),
        );
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();

        expect(response.statusCode, HttpStatus.ok);
        expect(body, 'proxy-ok');
        expect(forwardedHeader, 'canonical');

        final legacyHeaders = Uri.encodeQueryComponent(
          jsonEncode({'X-Test': 'legacy-proxy'}),
        );
        final legacySource =
            'http://127.0.0.1:59999/proxy?thread=6&chunkSize=256'
            '&url=$target&header=$legacyHeaders';
        final rewritten = MediaProxyBackend.authorizeLocalProxyUrl(
          legacySource,
          port: proxy.actualPort,
          auth: 'builtin-ignores-auth',
        );
        final legacyRequest = await client.getUrl(Uri.parse(rewritten));
        final legacyResponse = await legacyRequest.close();
        final legacyBody = await legacyResponse.transform(utf8.decoder).join();
        client.close(force: true);

        expect(legacyResponse.statusCode, HttpStatus.ok);
        expect(legacyBody, 'proxy-ok');
        expect(forwardedHeader, 'legacy-proxy');
      } finally {
        await proxy.stop();
        await upstream.close(force: true);
      }
    },
  );
}
