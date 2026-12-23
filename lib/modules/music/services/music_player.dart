// lib/modules/music/services/music_player.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:yuanying/modules/music/services/playback_request_tracker.dart';
import 'package:yuanying/services/playback_audio_session.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/core/constants/storage_keys.dart';

class MusicPlayer {
  // 暴露内部 AudioPlayer 给 AudioPlayerHandler 使用
  AudioPlayer get audio => _audio;
  AudioPlayer _audio = _createAudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSubscription;
  ProcessingState _lastProcessingState = ProcessingState.idle;

  static AudioPlayer _createAudioPlayer() {
    return AudioPlayer(
      androidApplyAudioAttributes: false,
    );
  }

  Episode? current;
  bool isLoading = false;

  /// 播放命令已发出后发生的异步错误。
  ///
  /// 正常停止、暂停或播放完成也会让 just_audio 的 play() Future 返回，因此
  /// 只有真正的异常才会回调，调用方不能通过等待该 Future 判断启动成功。
  PlaybackRequestErrorHandler? onPlaybackRequestFailed;

  final PlaybackRequestTracker _playbackRequests = PlaybackRequestTracker();
  int _operationGeneration = 0;
  bool _disposed = false;

  // ===== 播放状态流 =====
  final _playingController = StreamController<bool>.broadcast();
  Stream<bool> get playingStream => _playingController.stream;

  // ===== 播放完成回调 =====
  VoidCallback? onPlayCompleted;

  // ===== 公共属性 =====
  bool get isPlaying => _audio.playing;
  Duration get position => _audio.position;
  Duration get duration => _audio.duration ?? Duration.zero;
  Stream<Duration> get positionStream => _audio.positionStream;

  MusicPlayer() {
    _attachPlayerStateListener();
  }

  void _attachPlayerStateListener() {
    _lastProcessingState = ProcessingState.idle;
    // 记录上一次的 processingState——用于过滤重复的 completed 事件
    // just_audio 在歌曲播完后 playerStateStream 会持续发出相同的
    // completed 状态，如果不加过滤，onPlayCompleted 会被触发多次，
    // 导致"播放完当前曲目"定时被消耗掉多次。
    _playerStateSubscription?.cancel();
    _playerStateSubscription = _audio.playerStateStream.listen((state) {
      _playingController.add(_audio.playing);

      // 只在「从非 completed 变成 completed」时触发一次
      final isCompleted = state.processingState == ProcessingState.completed;
      final wasCompleted = _lastProcessingState == ProcessingState.completed;
      if (isCompleted && !wasCompleted) {
        onPlayCompleted?.call();
      }
      _lastProcessingState = state.processingState;
    });
  }

  /// 重建底层播放器。
  ///
  /// just_audio_media_kit 在加载失败时可能遗留未完成的加载 Future，
  /// 仅 stop() 无法恢复，必须替换平台播放器实例。
  Future<void> recreate() async {
    _operationGeneration++;
    _playbackRequests.cancelOutstanding();
    isLoading = false;
    await _playerStateSubscription?.cancel();
    _playerStateSubscription = null;

    final previous = _audio;
    _audio = _createAudioPlayer();
    _attachPlayerStateListener();

    try {
      await previous.dispose().timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  // ===== 初始化 =====
  Future<void> init() async {
    final pos = StorageManager.getSetting<int>(SettingBoxKey.musicPlayerPosition) ?? 0;
    if (pos > 0) {
      await _audio.seek(Duration(milliseconds: pos));
    }
  }

  // ===== 播放 =====
  Future<void> play({Episode? music, String? url, Map<String, String>? headers}) async {
    if (music == null) {
      _invalidatePendingPlayback();
      _dispatchPlayback();
      return;
    }

    current = music;
    isLoading = true;
    final audio = _audio;
    final operation = ++_operationGeneration;
    _playbackRequests.cancelOutstanding();

    try {
      await audio.stop();
      if (!_isCurrentOperation(audio, operation)) return;
      final playUrl = url ?? music.url;
      await audio.setUrl(playUrl, headers: headers ?? {});
      if (!_isCurrentOperation(audio, operation)) return;
      await PlaybackAudioSession.instance.activateForPlayback();
      if (!_isCurrentOperation(audio, operation)) return;
      _dispatchPlayback(audio);
    } finally {
      if (_isCurrentOperation(audio, operation)) {
        isLoading = false;
      }
    }
  }

  // ===== 暂停 =====
  Future<void> pause() async {
    _invalidatePendingPlayback();
    await _audio.pause();
  }

  // ===== 恢复 =====
  Future<void> resume() async {
    _invalidatePendingPlayback();
    _dispatchPlayback();
  }

  // ===== 停止 =====
  Future<void> stop() async {
    _invalidatePendingPlayback();
    await _audio.stop();
  }

  // ===== 跳转 =====
  Future<void> seek(Duration position) async {
    await _audio.seek(position);
  }

  // ===== 上一首/下一首（供 AudioPlayerHandler 调用） =====
  Future<void> prev() async {
    // 由 MusicPlayerController 处理，这里空实现
  }

  Future<void> next() async {
    // 由 MusicPlayerController 处理，这里空实现
  }

  // ===== 重置 =====
  Future<void> reset() async {
    try {
      await stop();
      await _audio.seek(Duration.zero);
    } catch (_) {}
  }

  // ===== 销毁 =====
  void dispose() {
    _disposed = true;
    _operationGeneration++;
    _playbackRequests.dispose();
    _playerStateSubscription?.cancel();
    _playerStateSubscription = null;
    _audio.dispose();
    _playingController.close();
  }

  bool _isCurrentOperation(AudioPlayer audio, int operation) {
    return !_disposed &&
        identical(audio, _audio) &&
        operation == _operationGeneration;
  }

  void _invalidatePendingPlayback() {
    _operationGeneration++;
    _playbackRequests.cancelOutstanding();
    isLoading = false;
  }

  void _dispatchPlayback([AudioPlayer? audio]) {
    if (_disposed) return;
    final target = audio ?? _audio;
    _playbackRequests.track(
      target.play,
      shouldIgnore: (error) => error is PlayerInterruptedException,
      onError: (error, stackTrace) {
        if (_disposed || !identical(target, _audio)) return;
        onPlaybackRequestFailed?.call(error, stackTrace);
      },
    );
  }
}
