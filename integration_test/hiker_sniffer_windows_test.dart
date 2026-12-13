import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/webview/views/webview_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows Hiker lazy 播放可由隐藏 WebView 嗅探直链',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final mediaUrl =
          'http://127.0.0.1:${server.port}/media/index.m3u8?token=hiker';
      server.listen((request) async {
        if (request.uri.path == '/page') {
          request.response.headers.contentType = ContentType.html;
          request.response.write('''
<!doctype html>
<html><body>
<script>
setTimeout(function() {
  var video = document.createElement('video');
  video.src = '/media/index.m3u8?token=hiker';
  document.body.appendChild(video);
}, 250);
</script>
</body></html>
''');
        } else if (request.uri.path == '/media/index.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-TARGETDURATION:2\n'
            '#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final pageUrl = 'http://127.0.0.1:${server.port}/page';
      final sniffed = await HikerWebViewRunner.sniffMedia(
        pageUrl,
        timeout: const Duration(seconds: 20),
      );

      expect(sniffed, isNotNull);
      expect(sniffed!.url, mediaUrl);
      expect(
        sniffed.headers.entries
            .firstWhere(
              (entry) => entry.key.toLowerCase() == 'referer',
              orElse: () => const MapEntry('', ''),
            )
            .value,
        pageUrl,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 嗅探会扫描 Fetch 响应正文中的转义媒体地址',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final mediaUrl =
          'http://127.0.0.1:${server.port}/media/body.m3u8?token=body';
      server.listen((request) async {
        if (request.uri.path == '/page') {
          request.response.headers.contentType = ContentType.html;
          request.response.write('''
<!doctype html>
<html><body>
<script>
setTimeout(function() {
  fetch('/api').then(function(response) { return response.text(); });
}, 250);
</script>
</body></html>
''');
        } else if (request.uri.path == '/api') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            r'{"url":"http:\/\/127.0.0.1:'
            '${server.port}'
            r'\/media\/body.m3u8?token=body"}',
          );
        } else if (request.uri.path == '/media/body.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-TARGETDURATION:2\n'
            '#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final sniffed = await HikerWebViewRunner.sniffMedia(
        'http://127.0.0.1:${server.port}/page',
        timeout: const Duration(seconds: 20),
      );

      expect(sniffed, isNotNull);
      expect(sniffed!.url, mediaUrl);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 兜底网页会继续嗅探并自动进入播放器',
    (tester) async {
      addTearDown(Get.reset);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/page') {
          request.response.headers.contentType = ContentType.html;
          request.response.write('''
<!doctype html>
<html><body>
<script>
setTimeout(function() {
  var video = document.createElement('video');
  video.src = '/media/fallback.m3u8?token=visible';
  document.body.appendChild(video);
}, 250);
</script>
</body></html>
''');
        } else if (request.uri.path == '/media/fallback.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-TARGETDURATION:2\n'
            '#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      await tester.pumpWidget(
        GetMaterialApp(
          home: WebviewPage(
            url: 'http://127.0.0.1:${server.port}/page',
            title: '网页嗅探真机测试',
            autoSniffMedia: true,
          ),
          builder: FlutterSmartDialog.init(),
          getPages: [
            GetPage(
              name: AppPages.detail,
              page: () => const Scaffold(body: Text('AUTO_SNIFF_PLAYER')),
            ),
          ],
        ),
      );
      for (var attempt = 0; attempt < 120; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('AUTO_SNIFF_PLAYER').evaluate().isNotEmpty) break;
      }

      expect(find.text('AUTO_SNIFF_PLAYER'), findsOneWidget);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 内嵌 WebView 资源头注册表与网页桥贯通',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final serverOrigin = 'http://127.0.0.1:${server.port}';
      final mediaUrl = '$serverOrigin/media/registry.m3u8?token=bridge';
      final bridgeResult = Completer<Map<String, dynamic>>();
      final playbackPayload = Completer<String>();
      final diagnostics = <String>[];
      var pageRequested = false;

      server.listen((request) async {
        if (request.uri.path == '/page') {
          pageRequested = true;
          request.response.headers.contentType = ContentType.html;
          request.response.write('''
<!doctype html>
<html><body>
<script>
var mediaUrl = '$mediaUrl';
function bridgeDebug(step, value) {
  fetch('/bridge-debug', {
    method: 'POST',
    body: JSON.stringify({step: step, value: String(value || '')})
  });
}
window.onerror = function(message, source, line, column, error) {
  bridgeDebug('window-error', message + '|' + (error && error.stack || ''));
};
setTimeout(function() {
  bridgeDebug('bridge-ready', typeof fba + '|' + typeof fba.requestAsync);
}, 100);
setTimeout(function() {
  var video = document.createElement('video');
  video.src = mediaUrl;
  document.body.appendChild(video);
  fetch(mediaUrl, {headers: {'X-Hiker-Media': 'media-request'}});
  fetch('/api', {headers: {'X-Hiker-Resource': 'page-request'}});
}, 250);
setTimeout(function() {
  try {
    if (!fba || typeof fba.requestAsync !== 'function') {
      bridgeDebug('requestAsync-missing', typeof fba);
      return;
    }
    fba.requestAsync('/api', {
      headers: {'X-Hiker-Bridge': 'request-async'},
      withHeaders: true,
      withStatusCode: true
    }, 'bridge-key', function(key, result) {
      try {
        var response = JSON.parse(result);
        var headers = JSON.parse(fba.getRequestHeaders0());
        fetch('/bridge-result', {
          method: 'POST',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({
            key: key,
            statusCode: response.statusCode,
            body: response.body,
            headerUrl: fba.getHeaderUrl(mediaUrl),
            urls: JSON.parse(fba.getUrls()),
            requestHeaders: headers,
            networkRecords: JSON.parse(fba.getNetworkRecords())
          })
        });
      } catch (error) {
        bridgeDebug('callback-error', error && error.stack || error);
      }
    });
  } catch (error) {
    bridgeDebug('request-call-error', error && error.stack || error);
  }
}, 1600);
</script>
</body></html>
''');
        } else if (request.uri.path == '/api') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'media': mediaUrl,
              'xHikerResource': request.headers.value('x-hiker-resource'),
              'xHikerBridge': request.headers.value('x-hiker-bridge'),
            }),
          );
        } else if (request.uri.path == '/media/registry.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-TARGETDURATION:2\n#EXTINF:2,\nsegment.ts\n'
            '#EXT-X-ENDLIST\n',
          );
        } else if (request.uri.path == '/bridge-result') {
          final body = await utf8.decoder.bind(request).join();
          if (!bridgeResult.isCompleted) {
            bridgeResult.complete(
              (jsonDecode(body) as Map).cast<String, dynamic>(),
            );
          }
          request.response.statusCode = HttpStatus.noContent;
        } else if (request.uri.path == '/bridge-debug') {
          diagnostics.add(await utf8.decoder.bind(request).join());
          request.response.statusCode = HttpStatus.noContent;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HikerListRenderer(
              items: [
                HikerItem(
                  raw: {
                    'title': '网页桥请求头测试',
                    'url': '$serverOrigin/page',
                    'col_type': 'x5_webview_single',
                    'extra': {
                      'floatVideo': true,
                      'videoRules': ['.m3u8'],
                      'showProgress': false,
                    },
                  },
                ),
              ],
              onOpen: _noopHikerItem,
              onInput: _noopHikerInput,
              onLoadMore: () {},
              onLongAction: _noopHikerLongAction,
              onOpenUrl: (_) async {},
              onWebPlayback: (payload) async {
                if (!playbackPayload.isCompleted) {
                  playbackPayload.complete(payload);
                }
              },
              onWebRule: (_) async {},
            ),
          ),
        ),
      );

      for (var attempt = 0; attempt < 180; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (bridgeResult.isCompleted) break;
      }
      if (!bridgeResult.isCompleted) {
        // ignore: avoid_print
        print('Hiker WebView bridge diagnostics: $diagnostics');
        // ignore: avoid_print
        print(
          'Hiker WebView pageRequested=$pageRequested '
          'loaded=${find.byKey(const ValueKey('hiker-webview-loaded')).evaluate().length} '
          'error=${find.byKey(const ValueKey('hiker-webview-error')).evaluate().length}',
        );
      }
      expect(bridgeResult.isCompleted, isTrue);
      final result = await bridgeResult.future;
      expect(result['key'], 'bridge-key');
      expect(result['statusCode'], HttpStatus.ok);
      expect(
        (jsonDecode(result['body'] as String) as Map)['xHikerBridge'],
        'request-async',
      );
      expect((result['urls'] as List).contains(mediaUrl), isTrue);
      final headerUrl = result['headerUrl'] as String;
      expect(headerUrl, startsWith('$mediaUrl;{'));
      expect(headerUrl, contains('Referer@$serverOrigin/page'));
      final allRequestHeaders = (result['requestHeaders'] as Map)
          .cast<String, dynamic>();
      String? mediaHeaderKey;
      for (final key in allRequestHeaders.keys) {
        if (key.contains('/media/registry.m3u8')) {
          mediaHeaderKey = key;
          break;
        }
      }
      expect(
        mediaHeaderKey,
        isNotNull,
        reason: '请求头注册表缺少媒体资源：${allRequestHeaders.keys}',
      );
      final requestHeaders = allRequestHeaders[mediaHeaderKey] as Map;
      expect(
        requestHeaders.keys
            .map((key) => key.toString().toLowerCase())
            .contains('referer'),
        isTrue,
      );
      expect(
        requestHeaders.keys
            .map((key) => key.toString().toLowerCase())
            .contains('x-hiker-media'),
        isTrue,
      );
      expect(result['networkRecords'], isA<List>());

      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (playbackPayload.isCompleted) break;
      }
      expect(playbackPayload.isCompleted, isTrue);
      final playback = jsonDecode(await playbackPayload.future) as List;
      final firstLine = playback.first as Map;
      expect(firstLine['url'], mediaUrl);
      final playbackHeaders = firstLine['headers'] as Map;
      expect(
        playbackHeaders.keys
            .map((key) => key.toString().toLowerCase())
            .contains('referer'),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

void _noopHikerItem(HikerItem _) {}

void _noopHikerInput(HikerItem _, String _) {}

void _noopHikerLongAction(HikerItem _, Map<String, dynamic> _) {}
