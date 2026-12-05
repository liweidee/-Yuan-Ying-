import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/web_tab/models/ds_env.dart';
import 'package:yuanying/modules/web_tab/services/ds_bridge_service.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';

void main() {
  test('media proxy input is normalized to the canonical route', () {
    const input =
        'http://127.0.0.1:5575/proxy?thread=6&chunkSize=256'
        '&url=https%3A%2F%2Fexample.com%2Fvideo.mp4'
        '&header=%7B%22Cookie%22%3A%22a%3Db%22%7D';

    final normalized = ProxyContract.normalizeMediaProxyUrl(
      input,
      port: 18080,
      auth: 'token',
    );
    final uri = Uri.parse(normalized);

    expect(uri.path, ProxyContract.mediaProxyPath);
    expect(uri.port, 18080);
    expect(uri.queryParameters['auth'], 'token');
    expect(uri.queryParameters['headers'], '{"Cookie":"a=b"}');
    expect(uri.queryParameters.containsKey('header'), isFalse);
  });

  test('adblock and media URLs cannot be confused by path', () {
    final adBlock = ProxyContract.buildAdBlockUrl(
      port: 40000,
      targetUrl: 'https://example.com/live.m3u8',
      referer: 'https://example.com',
    );
    final media = ProxyContract.buildMediaProxyUrl(
      port: 5575,
      targetUrl: 'https://example.com/video.mp4',
      thread: 6,
      chunkSize: 256,
      auth: 'token',
    );

    expect(ProxyContract.isAdBlockUrl(adBlock), isTrue);
    expect(ProxyContract.isMediaProxyUrl(adBlock), isFalse);
    expect(ProxyContract.isMediaProxyUrl(media), isTrue);
    expect(ProxyContract.isAdBlockUrl(media), isFalse);
    expect(
      utf8.decode(
        base64Url.decode(Uri.parse(adBlock).queryParameters['url']!),
      ),
      'https://example.com/live.m3u8',
    );
  });

  test('web tab bridge receives the canonical media proxy path', () {
    final env = DsEnv(
      version: 'test',
      platform: 'windows',
      isTv: false,
      isMobile: false,
      gwPort: 5575,
      gwAuth: 'token',
      safeInsets: const {'top': 0, 'bottom': 0, 'left': 0, 'right': 0},
    );
    final script = DsBridgeService.buildSkeleton(env);

    expect(script, contains(ProxyContract.mediaProxyPath));
    expect(script, isNot(contains('__MEDIA_PROXY_PATH__')));
  });

  test('crawler source proxies are isolated from AdBlock', () {
    const engineProxy =
        'http://127.0.0.1:10702/proxy?do=js'
        '&url=https%3A%2F%2Fexample.com%2Flive.m3u8&_type=m3u8';
    const moduleProxy = 'http://127.0.0.1:10702/proxy/module/?do=h5e&u=target';
    const sourceGateway = 'http://127.0.0.1:9978/api/siteKey/proxy?do=py';

    expect(ProxyContract.isSourceProxyUrl(engineProxy), isTrue);
    expect(ProxyContract.isSourceProxyUrl(moduleProxy), isTrue);
    expect(ProxyContract.isSourceProxyUrl(sourceGateway), isTrue);
    expect(
      ProxyContract.isSourceProxyUrl(
        'https://example.com/live.m3u8',
      ),
      isFalse,
    );
    expect(
      ProxyContract.isSourceProxyUrl(
        'http://127.0.0.1:5575/mediaProxy?url=target',
      ),
      isFalse,
    );
  });
}
