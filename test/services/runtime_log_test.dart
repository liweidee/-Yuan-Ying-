import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/catvod_log_service.dart';
import 'package:yuanying/services/system_log_service.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';

void main() {
  setUp(() {
    RuntimeLogBuffer.instance
      ..debugSetCaptureEnabled(true)
      ..collectPaused = false
      ..setCapacity(3000)
      ..clear();
  });

  tearDown(() {
    RuntimeLogBuffer.instance
      ..debugSetCaptureEnabled(null)
      ..clear();
  });

  group('RuntimeLogBuffer', () {
    test('环形缓冲只保留最新记录并统计丢弃数量', () {
      RuntimeLogBuffer.instance.setCapacity(500);
      for (var index = 0; index < 520; index++) {
        RuntimeLogBuffer.instance.log(
          RuntimeLogLevel.info,
          'test',
          'message-$index',
        );
      }

      expect(RuntimeLogBuffer.instance.totalCount, 500);
      expect(RuntimeLogBuffer.instance.dropped, 20);
      expect(
        RuntimeLogBuffer.instance.snapshot().first.message,
        'message-20',
      );
      expect(
        RuntimeLogBuffer.instance.snapshot().last.message,
        'message-519',
      );
    });

    test('前缀归一覆盖源影模块并保留未知来源', () {
      expect(
        RuntimeLogBuffer.normalizePrefix('[DetailController] 播放失败'),
        ('player', '播放失败'),
      );
      expect(
        RuntimeLogBuffer.normalizePrefix('[MediaProxy] started'),
        ('proxy', 'started'),
      );
      expect(
        RuntimeLogBuffer.normalizePrefix('[CatVodSpider] switch'),
        ('catvod', 'switch'),
      );
      expect(
        RuntimeLogBuffer.normalizePrefix('[UnknownModule] hello'),
        ('unknownmodule', 'hello'),
      );
    });

    test('旧 debugPrint 的级别推断保留错误与警告语义', () {
      expect(
        RuntimeLogBuffer.inferLevel('请求失败: timeout'),
        RuntimeLogLevel.error,
      );
      expect(
        RuntimeLogBuffer.inferLevel('Warning: slow response'),
        RuntimeLogLevel.warn,
      );
      expect(
        RuntimeLogBuffer.inferLevel('GL_KHR_no_error extension'),
        RuntimeLogLevel.debug,
      );
    });

    test('敏感 URL 和 JSON 字段在入队前脱敏', () {
      RuntimeLogBuffer.instance.ingestPrint(
        'http://example.com/api?token=secret-token&page=2 '
        '{"password":"secret-pass","name":"demo"}',
      );
      final record = RuntimeLogBuffer.instance.snapshot().single;
      expect(record.message, contains('token=***'));
      expect(record.message, contains('"password":"***"'));
      expect(record.message, contains('page=2'));
      expect(record.message, isNot(contains('secret-token')));
      expect(record.message, isNot(contains('secret-pass')));
    });

    test('开关关闭时完全不采集', () {
      RuntimeLogBuffer.instance.debugSetCaptureEnabled(false);
      RuntimeLogBuffer.instance
        ..log(RuntimeLogLevel.info, 'test', 'hidden')
        ..ingestPrint('also hidden');
      expect(RuntimeLogBuffer.instance.totalCount, 0);
    });

    test('长内容拆分到 detail，复制行保持完整', () {
      final longMessage = 'x' * 20000;
      RuntimeLogBuffer.instance.ingestPrint(longMessage);
      final record = RuntimeLogBuffer.instance.snapshot().single;
      expect(record.message.length, RuntimeLogBuffer.messageMax);
      expect(record.detail, isNotNull);
      expect(record.oneLine().length, greaterThan(19000));
    });

    test('超长日志风暴受总字符预算约束', () {
      RuntimeLogBuffer.instance.setCapacity(10000);
      for (var index = 0; index < 40; index++) {
        RuntimeLogBuffer.instance.ingestPrint('x' * 80000);
      }
      expect(
        RuntimeLogBuffer.instance.bufferedChars,
        lessThanOrEqualTo(RuntimeLogBuffer.maxBufferedChars),
      );
      expect(RuntimeLogBuffer.instance.dropped, greaterThan(0));
    });

    test('猫影视独有路径镜像到实时日志且来源稳定', () async {
      final catVod = CatVodLogService();
      await catVod.addLog('SpiderService init success');
      var record = RuntimeLogBuffer.instance.snapshot().single;
      expect(record.source, 'catvod');
      expect(record.message, 'SpiderService init success');

      RuntimeLogBuffer.instance.clear();
      await catVod.addLog(
        '已由 debugPrint 记录的同一行',
        mirrorToRuntime: false,
      );
      expect(RuntimeLogBuffer.instance.totalCount, 0);
    });

    test('系统日志独有路径镜像到实时日志且不重复', () async {
      final system = SystemLogService();
      await system.info('MediaProxyBackend started');
      var record = RuntimeLogBuffer.instance.snapshot().single;
      expect(record.source, 'system');
      expect(record.level, RuntimeLogLevel.info);

      RuntimeLogBuffer.instance.clear();
      await system.info(
        '已由 debugPrint 记录的同一行',
        mirrorToRuntime: false,
      );
      expect(RuntimeLogBuffer.instance.totalCount, 0);
    });

    testWidgets('同一帧内批量写日志只广播一次 revision', (tester) async {
      var revisions = 0;
      void listener() => revisions++;
      RuntimeLogBuffer.instance.revision.addListener(listener);
      addTearDown(
        () => RuntimeLogBuffer.instance.revision.removeListener(listener),
      );

      for (var index = 0; index < 1000; index++) {
        RuntimeLogBuffer.instance.log(
          RuntimeLogLevel.info,
          'burst',
          'message-$index',
        );
      }
      expect(revisions, 0);
      await tester.pump();
      expect(revisions, 1);
      expect(RuntimeLogBuffer.instance.totalCount, 1000);
    });

    test('无消费者期间的脏更新在重新挂载时补发', () {
      RuntimeLogBuffer.instance
        ..clear()
        ..log(RuntimeLogLevel.info, 'test', 'buffered-without-consumer');
      var revisions = 0;
      void listener() => revisions++;
      RuntimeLogBuffer.instance.revision.addListener(listener);
      addTearDown(
        () => RuntimeLogBuffer.instance.revision.removeListener(listener),
      );

      RuntimeLogBuffer.instance.notifyConsumersAttached();
      expect(revisions, 1);
    });
  });
}
