import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/services/live_line_resolver.dart';

void main() {
  group('LiveLineResolver', () {
    test('当前线路可播时立即返回且不推进索引', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
      );
      final resolver = LiveLineResolver(
        probe: (url) async => url == 'http://a/1',
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(channel);

      expect(result?.url, 'http://a/1');
      expect(channel.currentUrlIndex, 0);
    });

    test('从当前线路向后尝试并停在首个可播线路', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1', 'http://c/1'],
        currentUrlIndex: 1,
      );
      final resolver = LiveLineResolver(
        probe: (url) async => url == 'http://c/1',
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(channel);

      expect(result?.url, 'http://c/1');
      expect(channel.currentUrlIndex, 2);
    });

    test('末条失败后不回头尝试首条', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
        currentUrlIndex: 1,
      );
      var probes = 0;
      final resolver = LiveLineResolver(
        probe: (url) async {
          probes++;
          return false;
        },
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(channel);

      expect(result, isNull);
      expect(probes, 1);
      expect(channel.currentUrlIndex, 1);
    });

    test('非 HTTP 地址直接交给播放器', () async {
      final channel = LiveChannel(name: 'RMTP', urls: ['rtmp://live/stream']);
      var probes = 0;
      final resolver = LiveLineResolver(
        probe: (url) async {
          probes++;
          return false;
        },
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(channel);

      expect(result?.url, 'rtmp://live/stream');
      expect(probes, 0);
    });

    test('显式嗅探地址命中后返回真实地址', () async {
      final channel = LiveChannel(
        name: '网页',
        urls: ['video://example.com/live'],
      );
      String? sniffedPage;
      final resolver = LiveLineResolver(
        probe: (url) async => false,
        sniff: (url, headers) async {
          sniffedPage = url;
          return 'http://media.example/live.m3u8';
        },
      );

      final result = await resolver.resolve(channel);

      expect(sniffedPage, 'https://example.com/live');
      expect(result?.url, 'http://media.example/live.m3u8');
    });

    test('显式嗅探失败后切换下一线路', () async {
      final channel = LiveChannel(
        name: '网页',
        urls: ['webview://example.com/page', 'http://b/1'],
      );
      final resolver = LiveLineResolver(
        probe: (url) async => url == 'http://b/1',
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(channel);

      expect(result?.url, 'http://b/1');
      expect(channel.currentUrlIndex, 1);
    });

    test('代次失效后停止继续尝试', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
      );
      var active = true;
      var probes = 0;
      final resolver = LiveLineResolver(
        probe: (url) async {
          probes++;
          active = false;
          return false;
        },
        sniff: (url, headers) async => null,
      );

      final result = await resolver.resolve(
        channel,
        isActive: () => active,
      );

      expect(result, isNull);
      expect(probes, 1);
      expect(channel.currentUrlIndex, 0);
    });
  });

  group('LiveLineStartupRunner', () {
    test('实际打开失败后切到下一条线路', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
      );
      final resolver = LiveLineResolver(
        probe: (url) async => true,
        sniff: (url, headers) async => null,
      );
      final opened = <String>[];
      final runner = LiveLineStartupRunner(resolver);

      final started = await runner.run(
        channel,
        open: (resolution) async {
          opened.add(resolution.url);
          return opened.length > 1;
        },
      );

      expect(started, isTrue);
      expect(opened, ['http://a/1', 'http://b/1']);
      expect(channel.currentUrlIndex, 1);
    });

    test('打开抛异常后切到下一条线路', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
      );
      final resolver = LiveLineResolver(
        probe: (url) async => true,
        sniff: (url, headers) async => null,
      );
      var attempts = 0;
      final runner = LiveLineStartupRunner(resolver);

      final started = await runner.run(
        channel,
        open: (resolution) async {
          attempts++;
          if (attempts == 1) throw StateError('open failed');
          return true;
        },
      );

      expect(started, isTrue);
      expect(attempts, 2);
      expect(channel.currentUrlIndex, 1);
    });

    test('末条线路实际打开失败后不回头', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
        currentUrlIndex: 1,
      );
      final resolver = LiveLineResolver(
        probe: (url) async => true,
        sniff: (url, headers) async => null,
      );
      var attempts = 0;
      final runner = LiveLineStartupRunner(resolver);

      final started = await runner.run(
        channel,
        open: (resolution) async {
          attempts++;
          return false;
        },
      );

      expect(started, isFalse);
      expect(attempts, 1);
      expect(channel.currentUrlIndex, 1);
    });

    test('播放代次失效后不再尝试下一线路', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1'],
      );
      final resolver = LiveLineResolver(
        probe: (url) async => true,
        sniff: (url, headers) async => null,
      );
      var active = true;
      var attempts = 0;
      final runner = LiveLineStartupRunner(resolver);

      final started = await runner.run(
        channel,
        isActive: () => active,
        open: (resolution) async {
          attempts++;
          active = false;
          return false;
        },
      );

      expect(started, isFalse);
      expect(attempts, 1);
    });
  });

  group('LiveStartupMonitor', () {
    test('首个 playing=true 判定起播成功', () async {
      final playing = StreamController<bool>();
      final errors = StreamController<String>();
      var started = 0;
      final monitor = LiveStartupMonitor(
        playing: playing.stream,
        errors: errors.stream,
        onStarted: () => started++,
      );

      playing.add(true);
      expect(await monitor.wait(const Duration(seconds: 1)), isTrue);
      expect(started, 1);
      monitor.dispose();
      await playing.close();
      await errors.close();
    });

    test('首个播放错误判定起播失败', () async {
      final playing = StreamController<bool>();
      final errors = StreamController<String>();
      final monitor = LiveStartupMonitor(
        playing: playing.stream,
        errors: errors.stream,
      );

      errors.add('decode failed');
      expect(await monitor.wait(const Duration(seconds: 1)), isFalse);
      monitor.dispose();
      await playing.close();
      await errors.close();
    });

    test('无播放信号时按超时失败', () async {
      final playing = StreamController<bool>();
      final errors = StreamController<String>();
      final monitor = LiveStartupMonitor(
        playing: playing.stream,
        errors: errors.stream,
      );

      expect(
        await monitor.wait(const Duration(milliseconds: 20)),
        isFalse,
      );
      monitor.dispose();
      await playing.close();
      await errors.close();
    });

    test('播放代次失效时提前结束等待', () async {
      final playing = StreamController<bool>();
      final errors = StreamController<String>();
      final monitor = LiveStartupMonitor(
        playing: playing.stream,
        errors: errors.stream,
      );
      final watch = Stopwatch()..start();

      expect(
        await monitor.wait(
          const Duration(seconds: 5),
          isActive: () => false,
        ),
        isFalse,
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      monitor.dispose();
      await playing.close();
      await errors.close();
    });
  });

  group('probeLiveStream', () {
    late HttpServer server;
    late Dio dio;
    late String base;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 2)));
      server.listen((request) async {
        switch (request.uri.path) {
          case '/head-ok':
            request.response.statusCode = 200;
            await request.response.close();
          case '/head-missing-get-ok':
            if (request.method == 'HEAD') {
              request.response.statusCode = 404;
            } else {
              request.response.statusCode = 200;
              request.response.write('ok');
            }
            await request.response.close();
          case '/redirect':
            request.response.statusCode = 302;
            request.response.headers.set('location', '$base/head-ok');
            await request.response.close();
          default:
            request.response.statusCode = 404;
            await request.response.close();
        }
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('HEAD 2xx 视为可播', () async {
      expect(await probeLiveStream('$base/head-ok', dio: dio), isTrue);
    });

    test('HEAD 失败后 GET 2xx 视为可播', () async {
      expect(
        await probeLiveStream('$base/head-missing-get-ok', dio: dio),
        isTrue,
      );
    });

    test('3xx 首跳视为上游可用', () async {
      expect(await probeLiveStream('$base/redirect', dio: dio), isTrue);
    });

    test('HEAD 与 GET 均失败视为不可播', () async {
      expect(await probeLiveStream('$base/not-found', dio: dio), isFalse);
    });
  });
}
