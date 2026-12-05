import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/services/live_line_resolver.dart';

void main() {
  group('LiveLineStartupRunner', () {
    test('连续多条线路失败后持续尝试直到成功', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1', 'http://c/1', 'http://d/1'],
      );
      var probes = 0;
      final resolver = LiveLineResolver(
        probe: (url) async {
          probes++;
          return false;
        },
        sniff: (url, headers) async => null,
      );
      final opened = <String>[];
      final runner = LiveLineStartupRunner(resolver);

      final started = await runner.run(
        channel,
        open: (resolution) async {
          opened.add(resolution.url);
          return resolution.url == 'http://d/1';
        },
      );

      expect(started, isTrue);
      expect(opened, [
        'http://a/1',
        'http://b/1',
        'http://c/1',
        'http://d/1',
      ]);
      expect(channel.currentUrlIndex, 3);
      expect(probes, 0, reason: '启动阶段应由实际播放器判断 HTTP 线路');
    });

    test('全部线路失败时按顺序尝试到底', () async {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1', 'http://c/1'],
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
          return false;
        },
      );

      expect(started, isFalse);
      expect(opened, ['http://a/1', 'http://b/1', 'http://c/1']);
      expect(channel.currentUrlIndex, 2);
    });

    test('打开抛异常后继续下一线路', () async {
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
  });

  group('LiveStartupMonitor', () {
    test('只有 playing=true 不算起播成功', () async {
      var started = 0;
      final harnessWithCallback = _MonitorHarness(
        settleDuration: const Duration(milliseconds: 30),
        onStarted: () => started++,
      );

      harnessWithCallback.monitor.arm();
      harnessWithCallback.playing.add(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(harnessWithCallback.monitor.result, isNull);
      expect(started, 0);
      harnessWithCallback.dispose();
    });

    test('playing、进度和稳定窗口都满足才算成功', () async {
      var started = 0;
      var playingReported = 0;
      final harness = _MonitorHarness(
        settleDuration: const Duration(milliseconds: 30),
        onPlaying: () => playingReported++,
        onStarted: () => started++,
      );

      harness.monitor.arm();
      harness.playing.add(true);
      harness.position.add(const Duration(milliseconds: 200));

      expect(
        await harness.monitor.wait(const Duration(seconds: 1)),
        isTrue,
      );
      expect(playingReported, 1);
      expect(started, 1);
      harness.dispose();
    });

    test('有效视频尺寸可替代进度作为就绪信号', () async {
      final harness = _MonitorHarness(
        settleDuration: const Duration(milliseconds: 30),
      );

      harness.monitor.arm();
      harness.playing.add(true);
      harness.width.add(1920);

      expect(
        await harness.monitor.wait(const Duration(seconds: 1)),
        isTrue,
      );
      harness.dispose();
    });

    test('arm 时已有播放器状态不会因漏事件误判失败', () async {
      final harness = _MonitorHarness(
        settleDuration: const Duration(milliseconds: 30),
      );

      harness.monitor.arm(
        playing: true,
        position: const Duration(milliseconds: 100),
        width: 1280,
        height: 720,
      );

      expect(
        await harness.monitor.wait(const Duration(seconds: 1)),
        isTrue,
      );
      harness.dispose();
    });

    test('无信号按超时失败', () async {
      final harness = _MonitorHarness();

      expect(
        await harness.monitor.wait(const Duration(milliseconds: 20)),
        isFalse,
      );
      harness.dispose();
    });

    test('播放代次失效后提前结束等待', () async {
      final harness = _MonitorHarness();
      final watch = Stopwatch()..start();

      expect(
        await harness.monitor.wait(
          const Duration(seconds: 5),
          isActive: () => false,
        ),
        isFalse,
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      harness.dispose();
    });
  });
}

class _MonitorHarness {
  final StreamController<bool> playing = StreamController<bool>();
  final StreamController<Duration> position = StreamController<Duration>();
  final StreamController<int?> width = StreamController<int?>();
  final StreamController<int?> height = StreamController<int?>();
  late final LiveStartupMonitor monitor;

  _MonitorHarness({
    Duration settleDuration = const Duration(milliseconds: 50),
    void Function()? onPlaying,
    void Function()? onStarted,
  }) {
    monitor = LiveStartupMonitor(
      playing: playing.stream,
      position: position.stream,
      width: width.stream,
      height: height.stream,
      settleDuration: settleDuration,
      onPlaying: onPlaying,
      onStarted: onStarted,
    );
  }

  void dispose() {
    monitor.dispose();
    unawaited(playing.close());
    unawaited(position.close());
    unawaited(width.close());
    unawaited(height.close());
  }
}
