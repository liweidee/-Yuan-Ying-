import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/services/live_channel_state.dart';

void main() {
  test('静默刷新保留仍存在的当前线路', () {
    final previous = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
      currentUrlIndex: 1,
    );
    final refreshed = [
      LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1', 'http://b/1', 'http://c/1'],
      ),
    ];

    final restored = LiveChannelState.restoreAfterRefresh(previous, refreshed);

    expect(restored, same(refreshed.single));
    expect(restored?.currentUrlIndex, 1);
  });

  test('当前线路消失时回退到首条', () {
    final previous = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
      currentUrlIndex: 1,
    );
    final refreshed = [
      LiveChannel(name: 'CCTV1', urls: ['http://a/1', 'http://c/1']),
    ];

    final restored = LiveChannelState.restoreAfterRefresh(previous, refreshed);

    expect(restored?.currentUrlIndex, 0);
    expect(restored?.currentUrl, 'http://a/1');
  });

  test('频道不在新列表时不误切到首个频道', () {
    final previous = LiveChannel(name: 'CCTV1', urls: ['http://a/1']);
    final refreshed = [
      LiveChannel(name: 'CCTV2', urls: ['http://b/1']),
    ];

    expect(LiveChannelState.restoreAfterRefresh(previous, refreshed), isNull);
  });

  test('刷新后空线路安全回到零索引', () {
    final previous = LiveChannel(name: 'CCTV1', urls: ['http://a/1']);
    final refreshed = [LiveChannel(name: 'CCTV1', urls: const [])];

    final restored = LiveChannelState.restoreAfterRefresh(previous, refreshed);

    expect(restored?.currentUrlIndex, 0);
    expect(restored?.currentUrl, isEmpty);
  });

  test('播放中当前线路被删除时需要从新线路重开', () {
    final previous = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
      currentUrlIndex: 1,
    );
    final refreshed = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://c/1'],
    );

    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        refreshed,
        wasPlaying: true,
        userPaused: false,
      ),
      isTrue,
    );
  });

  test('当前线路仍存在时不打断播放', () {
    final previous = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
      currentUrlIndex: 1,
    );
    final refreshed = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1', 'http://c/1'],
    );

    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        refreshed,
        wasPlaying: true,
        userPaused: false,
      ),
      isFalse,
    );
  });

  test('暂停或未播放时不自动重启', () {
    final previous = LiveChannel(name: 'CCTV1', urls: ['http://b/1']);
    final refreshed = LiveChannel(name: 'CCTV1', urls: ['http://a/1']);

    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        refreshed,
        wasPlaying: false,
        userPaused: false,
      ),
      isFalse,
    );
    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        refreshed,
        wasPlaying: true,
        userPaused: true,
      ),
      isFalse,
    );
  });

  test('刷新后无频道或无线路时不自动重启', () {
    final previous = LiveChannel(name: 'CCTV1', urls: ['http://b/1']);

    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        null,
        wasPlaying: true,
        userPaused: false,
      ),
      isFalse,
    );
    expect(
      LiveChannelState.shouldRestartAfterRefresh(
        previous,
        LiveChannel(name: 'CCTV1', urls: const []),
        wasPlaying: true,
        userPaused: false,
      ),
      isFalse,
    );
  });
}
