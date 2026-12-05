import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/ad_block_proxy.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';

void main() {
  test('adblock uses its dedicated route', () async {
    final proxy = AdBlockProxy(onLog: (_) {});
    await proxy.start();
    try {
      final wrapped = proxy.wrap(
        'https://example.com/live/index.m3u8',
        referer: 'https://example.com',
      );
      final uri = Uri.parse(wrapped);
      final target = utf8.decode(
        base64Url.decode(uri.queryParameters['url']!),
      );

      expect(uri.path, ProxyContract.adBlockPath);
      expect(target, 'https://example.com/live/index.m3u8');

      final client = HttpClient();
      final oldRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${proxy.port}/proxy'),
      );
      final oldResponse = await oldRequest.close();
      expect(oldResponse.statusCode, HttpStatus.notFound);

      final canonicalRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${proxy.port}/adblock'),
      );
      final canonicalResponse = await canonicalRequest.close();
      expect(canonicalResponse.statusCode, HttpStatus.badRequest);
      client.close(force: true);
    } finally {
      await proxy.stop();
    }
  });
}
