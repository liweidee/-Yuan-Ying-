import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:yuanying/modules/music/services/music_player.dart';
import 'package:yuanying/services/playback_audio_session.dart';
import 'package:yuanying/t4/models/video_detail.dart';

class AudioPlayerHandler extends BaseAudioHandler {
  final MusicPlayer player = MusicPlayer();
  PlaybackEvent? _audioEvent;
  final List<StreamSubscription?> _subscriptions = [];

  /// 系统控制栏切歌回调（由 MusicPlayerController 注入）
  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;

  String? _coverUrl;
  String? _artist;
  String? _album;
  DateTime _lastPositionBroadcast = DateTime.fromMillisecondsSinceEpoch(0);
  bool _recoveringPlaybackFailure = false;
  bool _disposed = false;

  /// 播放命令已下发后发生的异步错误，供控制器回滚播放成功状态。
  void Function(Object error)? onPlaybackFailed;

  /// 是否正在切歌
  ///
  /// 切歌期间主音频停止/加载，若无此标志，audio_service 会向 iOS 上报
  /// playing=false，导致锁屏控制栏被系统移除。
  bool isSwitchingTrack = false;

  double get _speed => player.audio.speed;
  Episode? get current => player.current;

  set current(Episode? value) {
    player.current = value;
    _updateMediaItem();
  }

  AudioPlayerHandler() {
    player.onPlaybackRequestFailed = _handlePlaybackRequestFailure;
    _bindPlayerStreams();
    _updateMediaItem();
  }

  void _bindPlayerStreams() {
    _subscriptions.add(player.audio.playbackEventStream.listen((event) {
      _audioEvent = event;
    }));
    
    // ===== 核心修改：严格监听 playingStream =====
    // 只有当 player.audio.playing 实际发生变化时，才触发状态广播。
    // 这确保了上报给 iOS 的 playing 状态永远与播放器真实状态一致。
    _subscriptions.add(player.audio.playingStream.listen((isPlaying) {
      _broadcastState();
    }));
    _subscriptions.add(player.audio.processingStateStream.listen((_) {
      _broadcastState();
    }));

    _subscriptions.add(player.audio.positionStream.listen((_) {
      _updatePosition();
      final now = DateTime.now();
      if (now.difference(_lastPositionBroadcast) >= const Duration(seconds: 1)) {
        _lastPositionBroadcast = now;
        _broadcastState();
      }
    }));
    _subscriptions.add(player.audio.durationStream.listen((duration) {
      if (mediaItem.value != null && duration != null) {
        mediaItem.add(mediaItem.value!.copyWith(duration: duration));
      }
    }));
  }

  Future<void> _recreatePlayer() async {
    for (final subscription in _subscriptions) {
      await subscription?.cancel();
    }
    _subscriptions.clear();
    _audioEvent = null;

    await player.recreate();
    _bindPlayerStreams();
    _updateMediaItem();
    _broadcastState();
  }

  void _handlePlaybackRequestFailure(Object error, StackTrace stackTrace) {
    debugPrint('[AudioPlayerHandler] 播放命令失败: $error');
    onPlaybackFailed?.call(error);
    if (_recoveringPlaybackFailure) return;
    _recoveringPlaybackFailure = true;
    unawaited(
      _recoverFromPlaybackFailure().whenComplete(() {
        _recoveringPlaybackFailure = false;
      }),
    );
  }

  Future<void> _recoverFromPlaybackFailure() async {
    try {
      await PlaybackAudioSession.instance.deactivateAndNotifyOthers();
      if (_disposed) return;
      await _recreatePlayer();
    } catch (error) {
      debugPrint('[AudioPlayerHandler] 播放失败恢复异常: $error');
    }
  }

  Future<void> disposeHandler() async {
    _disposed = true;
    player.onPlaybackRequestFailed = null;
    onPlaybackFailed = null;
    for (var sub in _subscriptions) {
      sub?.cancel();
    }
    player.dispose();
  }

  /// 外部触发状态广播（由 MusicPlayerController 在切歌前后调用）
  void notifyStateChanged() {
    _broadcastState();
  }

  void updateMetadata({String? cover, String? artist, String? album}) {
    bool changed = false;
    if (cover != null && cover != _coverUrl) {
      _coverUrl = cover;
      changed = true;
    }
    if (artist != null && artist != _artist) {
      _artist = artist;
      changed = true;
    }
    if (album != null && album != _album) {
      _album = album;
      changed = true;
    }
    if (changed) {
      _updateMediaItem();
    }
  }

  @override
  Future<void> play({Episode? music, String? url, Map<String, String>? headers}) async {
    if (music != null) {
      // 先设置 current 并刷新 mediaItem，再启动播放。
      // 避免 playingStream 先触发广播时 mediaItem 仍为 null，
      // 导致 Android MediaSession 收到 "playing=true + 无元数据" 而拒绝创建通知。
      final previous = player.current;
      player.current = music;
      _updateMediaItem();

      try {
        await player
            .play(music: music, url: url, headers: headers)
            .timeout(const Duration(seconds: 20));
      } catch (error) {
        player.current = previous;
        _updateMediaItem();
        if (error is! PlayerInterruptedException) {
          await _recreatePlayer();
        }
        await PlaybackAudioSession.instance.deactivateAndNotifyOthers();
        rethrow;
      }
    } else {
      if (player.current == null) return;
      await PlaybackAudioSession.instance.activateForPlayback();
      await player.resume();
    }
    _updatePosition();
    _broadcastState();
  }

  @override
  Future<void> pause() async {
    await player.pause();
    await PlaybackAudioSession.instance.keepForPause();
    _updatePosition();
    _broadcastState();
  }

  @override
  Future<void> stop() async {
    await player.stop();
    await PlaybackAudioSession.instance.deactivateAndNotifyOthers();
    _updatePosition();
    _broadcastState();
  }

  @override
  Future<void> seek(Duration position) async {
    await player.audio.seek(position);
    _updatePosition();
    _broadcastState();
  }

  @override
  Future<void> skipToPrevious() async {
    if (onSkipToPrevious != null) {
      await onSkipToPrevious!();
      return;
    }
    await player.prev();
    _updateMediaItem();
  }

  @override
  Future<void> skipToNext() async {
    if (onSkipToNext != null) {
      await onSkipToNext!();
      return;
    }
    await player.next();
    _updateMediaItem();
  }

  void _updateMediaItem() {
    if (player.current != null) {
      final newItem = episode2MediaItem(
        player.current!,
        coverUrl: _coverUrl,
        artist: _artist,
        album: _album,
      );
      mediaItem.add(newItem.copyWith(
        duration: player.audio.duration ?? newItem.duration,
      ));
    }
  }

  void _updatePosition() {
    final event = _audioEvent;
    if (event == null) return;
    _audioEvent = event.copyWith(
      updatePosition: player.audio.position,
      bufferedPosition: player.audio.bufferedPosition,
      updateTime: DateTime.now(),
    );
  }

  void _broadcastState() {
    // 移除 isSwitchingTrack 对 playing 的强制干预
    // playing 严格反映播放器的真实状态，避免控制栏按钮闪烁
    final bool effectivePlaying = player.audio.playing;

    // 使用 audio_service 预置的常量，自带默认 Android 图标
    final List<MediaControl> controls = [
      MediaControl.skipToPrevious, // 使用默认图标
      effectivePlaying ? MediaControl.pause : MediaControl.play,
      MediaControl.skipToNext,
    ];
    
    // processingState 保留 isSwitchingTrack 逻辑：
    // 切歌期间上报 buffering，让 iOS 认为 App 仍在活跃，保持控制栏
    AudioProcessingState processingState;
    if (isSwitchingTrack) {
        processingState = AudioProcessingState.buffering;
    } else {
        processingState = {
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
        }[player.audio.processingState] ?? AudioProcessingState.ready;
    }

    playbackState.add(playbackState.value.copyWith(
        controls: controls,
        systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
        },
        processingState: processingState,
        playing: effectivePlaying,  // ← 使用真实播放状态
        updatePosition: player.audio.position,
        bufferedPosition: player.audio.bufferedPosition,
        speed: _speed,
        queueIndex:
            player.audio.currentIndex ?? _audioEvent?.currentIndex ?? 0,
    ));
  }
}

MediaItem episode2MediaItem(
  Episode episode, {
  String? coverUrl,
  String? artist,
  String? album,
}) {
  Uri? artUri;
  if (coverUrl != null && coverUrl.isNotEmpty) {
    artUri = Uri.tryParse(coverUrl);
  }
  return MediaItem(
    id: episode.url,
    title: episode.name,
    artist: (artist != null && artist.isNotEmpty) ? artist : '未知歌手',
    album: (album != null && album.isNotEmpty) ? album : '',
    artUri: artUri,
  );
}
