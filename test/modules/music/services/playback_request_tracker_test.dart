import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/music/services/playback_request_tracker.dart';

void main() {
  group('PlaybackRequestTracker', () {
    test('播放 Future 尚未完成时不会阻塞命令发起方', () async {
      final playRequest = Completer<void>();
      final errors = <Object>[];
      final tracker = PlaybackRequestTracker();

      var requested = false;
      tracker.track(
        () {
          requested = true;
          return playRequest.future;
        },
        onError: (error, _) => errors.add(error),
      );

      expect(requested, isTrue);
      expect(errors, isEmpty);

      // 正常暂停、停止或播放结束都会让 just_audio.play() 成功返回。
      playRequest.complete();
      await Future<void>.delayed(Duration.zero);
      expect(errors, isEmpty);

      tracker.dispose();
    });

    test('当前播放命令的异步错误会回调一次', () async {
      final playRequest = Completer<void>();
      final reported = Completer<(Object, StackTrace)>();
      final tracker = PlaybackRequestTracker();
      final failure = StateError('decoder failed');

      tracker.track(
        () => playRequest.future,
        onError: (error, stackTrace) {
          reported.complete((error, stackTrace));
        },
      );

      playRequest.completeError(failure);
      final result = await reported.future.timeout(const Duration(seconds: 1));

      expect(result.$1, same(failure));
      expect(result.$2.toString(), isNotEmpty);
      tracker.dispose();
    });

    test('被新播放命令替换后忽略旧命令迟到的错误', () async {
      final oldRequest = Completer<void>();
      final newRequest = Completer<void>();
      final newFailureReported = Completer<Object>();
      final errors = <Object>[];
      final tracker = PlaybackRequestTracker();
      final newFailure = StateError('new request failed');

      tracker
        ..track(
          () => oldRequest.future,
          onError: (error, _) => errors.add(error),
        )
        ..track(
          () => newRequest.future,
          onError: (error, _) {
            errors.add(error);
            newFailureReported.complete(error);
          },
        );

      oldRequest.completeError(StateError('stale request failed'));
      newRequest.completeError(newFailure);

      expect(
        await newFailureReported.future.timeout(const Duration(seconds: 1)),
        same(newFailure),
      );
      expect(errors, [newFailure]);
      tracker.dispose();
    });

    test('明确的预期中断不会上报为播放故障', () async {
      final interruptedRequest = Completer<void>();
      final secondRequest = Completer<void>();
      final errors = <Object>[];
      final nextFailureReported = Completer<void>();
      final tracker = PlaybackRequestTracker();
      final expectedInterruption = Exception('interrupted');
      final actualFailure = StateError('platform error');

      tracker.track(
        () => interruptedRequest.future,
        shouldIgnore: (error) => identical(error, expectedInterruption),
        onError: (error, _) => errors.add(error),
      );
      interruptedRequest.completeError(expectedInterruption);

      tracker.track(
        () => secondRequest.future,
        onError: (error, _) {
          errors.add(error);
          nextFailureReported.complete();
        },
      );
      secondRequest.completeError(actualFailure);

      await nextFailureReported.future.timeout(const Duration(seconds: 1));
      expect(errors, [actualFailure]);
      tracker.dispose();
    });
  });
}
