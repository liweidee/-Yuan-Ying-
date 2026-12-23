import 'dart:async';

// 测试替身直接实现 just_audio 的平台接口；该包已由 just_audio 固定为同版本传递依赖。
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/music/services/music_player.dart';
import 'package:yuanying/t4/models/video_detail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeJustAudioPlatform platform;
  late JustAudioPlatform originalPlatform;

  setUpAll(() {
    originalPlatform = JustAudioPlatform.instance;
    platform = _FakeJustAudioPlatform();
    JustAudioPlatform.instance = platform;
  });

  tearDownAll(() {
    JustAudioPlatform.instance = originalPlatform;
  });

  test('平台 play Future 未完成时 MusicPlayer 已完成启动请求', () async {
    final errors = <Object>[];
    final player = MusicPlayer()
      ..onPlaybackRequestFailed = (error, _) => errors.add(error);

    await player
        .play(
          music: Episode(name: '测试歌曲', url: 'https://example.com/song.mp3'),
        )
        .timeout(const Duration(seconds: 1));

    final platformPlayer = platform.latestPlayer;
    await platformPlayer.playCalled.future.timeout(const Duration(seconds: 1));
    expect(platformPlayer.playCallCount, 1);
    expect(platformPlayer.playCompletion.isCompleted, isFalse);
    expect(player.isLoading, isFalse);
    expect(errors, isEmpty);

    // Android 正常播放结束、暂停或停止时，平台 Future 才会成功返回。
    platformPlayer.playCompletion.complete(PlayResponse());
    await Future<void>.delayed(Duration.zero);
    expect(errors, isEmpty);

    player.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('平台 play Future 的异步异常仍会通知业务层', () async {
    final failureReported = Completer<Object>();
    final player = MusicPlayer()
      ..onPlaybackRequestFailed = (error, _) {
        failureReported.complete(error);
      };

    await player
        .play(
          music: Episode(name: '测试歌曲', url: 'https://example.com/song.mp3'),
        )
        .timeout(const Duration(seconds: 1));

    final platformPlayer = platform.latestPlayer;
    await platformPlayer.playCalled.future.timeout(const Duration(seconds: 1));
    platformPlayer.playCompletion.completeError(StateError('decoder failed'));
    final error = await failureReported.future.timeout(
      const Duration(seconds: 1),
    );

    expect(error.toString(), contains('decoder failed'));
    expect(player.isLoading, isFalse);

    player.dispose();
    await Future<void>.delayed(Duration.zero);
  });
}

class _FakeJustAudioPlatform extends JustAudioPlatform {
  final List<_FakeAudioPlayerPlatform> players = [];

  _FakeAudioPlayerPlatform get latestPlayer => players.last;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final player = _FakeAudioPlayerPlatform(request.id);
    players.add(player);
    return player;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    for (final player in players) {
      if (player.id == request.id) {
        player.release();
      }
    }
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async {
    for (final player in players) {
      player.release();
    }
    return DisposeAllPlayersResponse();
  }
}

class _FakeAudioPlayerPlatform extends AudioPlayerPlatform {
  _FakeAudioPlayerPlatform(super.id);

  final playbackEvents = StreamController<PlaybackEventMessage>.broadcast();
  final playCalled = Completer<void>();
  Completer<PlayResponse> playCompletion = Completer<PlayResponse>();
  int playCallCount = 0;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream =>
      playbackEvents.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    playbackEvents.add(
      PlaybackEventMessage(
        processingState: ProcessingStateMessage.ready,
        updateTime: DateTime.now(),
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
        duration: const Duration(minutes: 3),
        icyMetadata: null,
        currentIndex: 0,
        androidAudioSessionId: null,
      ),
    );
    return LoadResponse(duration: const Duration(minutes: 3));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) {
    playCallCount++;
    if (!playCalled.isCompleted) {
      playCalled.complete();
    }
    return playCompletion.future;
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async => SeekResponse();

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async =>
      SetVolumeResponse();

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async =>
      SetSpeedResponse();

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async =>
      SetPitchResponse();

  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest request,
  ) async => SetSkipSilenceResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();

  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse>
  setAutomaticallyWaitsToMinimizeStalling(
    SetAutomaticallyWaitsToMinimizeStallingRequest request,
  ) async => SetAutomaticallyWaitsToMinimizeStallingResponse();

  @override
  Future<SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse>
  setCanUseNetworkResourcesForLiveStreamingWhilePaused(
    SetCanUseNetworkResourcesForLiveStreamingWhilePausedRequest request,
  ) async => SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse();

  @override
  Future<SetPreferredPeakBitRateResponse> setPreferredPeakBitRate(
    SetPreferredPeakBitRateRequest request,
  ) async => SetPreferredPeakBitRateResponse();

  @override
  Future<SetAllowsExternalPlaybackResponse> setAllowsExternalPlayback(
    SetAllowsExternalPlaybackRequest request,
  ) async => SetAllowsExternalPlaybackResponse();

  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest request,
  ) async => SetAndroidAudioAttributesResponse();

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    if (!playCompletion.isCompleted) {
      playCompletion.complete(PlayResponse());
    }
    return PauseResponse();
  }

  void release() {
    if (!playCompletion.isCompleted) {
      playCompletion.complete(PlayResponse());
    }
    playbackEvents.close();
  }
}
