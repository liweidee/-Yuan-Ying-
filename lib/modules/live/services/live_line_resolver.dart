import 'dart:async';

import 'package:dio/dio.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/services/live_parser_service.dart';
import 'package:yuanying/services/resource_sniffer.dart';

typedef LiveStreamProbe = Future<bool> Function(String url);
typedef LiveStreamSniff =
    Future<String?> Function(
      String url,
      Map<String, String> headers,
    );

class LiveLineResolution {
  final String url;
  final Map<String, String> headers;

  const LiveLineResolution({required this.url, required this.headers});
}

typedef LiveLineOpenAttempt =
    Future<bool> Function(LiveLineResolution resolution);

/// 按 DSPLayer 的备线语义选择可播放地址：
/// 从当前线路开始向后尝试，失败后推进索引，不循环回头。
class LiveLineResolver {
  final LiveStreamProbe probe;
  final LiveStreamSniff sniff;
  final Duration probeTimeout;

  const LiveLineResolver({
    this.probe = probeLiveStream,
    this.sniff = sniffLivePage,
    this.probeTimeout = const Duration(seconds: 5),
  });

  Future<LiveLineResolution?> resolve(
    LiveChannel channel, {
    Map<String, String> headers = const {},
    bool Function()? isActive,
    bool probeHttp = true,
  }) async {
    bool active() => isActive?.call() ?? true;

    while (active()) {
      final candidate = channel.currentUrl;
      if (candidate.isEmpty) return null;

      if (LiveParserService.isSniffUrl(candidate)) {
        final pageUrl = LiveParserService.stripSniffScheme(candidate);
        String? sniffed;
        try {
          sniffed = await sniff(pageUrl, headers);
        } catch (_) {
          sniffed = null;
        }
        if (!active()) return null;
        if (sniffed != null && sniffed.isNotEmpty) {
          return LiveLineResolution(url: sniffed, headers: headers);
        }
      } else {
        if (!candidate.startsWith('http') || !probeHttp) {
          return LiveLineResolution(url: candidate, headers: headers);
        }
        var playable = false;
        try {
          playable = await probe(candidate).timeout(
            probeTimeout,
            onTimeout: () => false,
          );
        } catch (_) {
          playable = false;
        }
        if (!active()) return null;
        if (playable) {
          return LiveLineResolution(url: candidate, headers: headers);
        }
      }

      if (!channel.rotateUrl()) return null;
    }
    return null;
  }
}

/// 首次起播阶段的有界线路回退：
/// 探测失败由 [LiveLineResolver] 推进；探测通过但实际打开/起播失败时，
/// 再向下一线路推进。每条线路最多尝试一次，不循环回头。
class LiveLineStartupRunner {
  final LiveLineResolver resolver;

  const LiveLineStartupRunner(this.resolver);

  Future<bool> run(
    LiveChannel channel, {
    required LiveLineOpenAttempt open,
    Map<String, String> headers = const {},
    bool Function()? isActive,
    void Function(int zeroBasedLine, int totalLines)? onLineAttempt,
  }) async {
    bool active() => isActive?.call() ?? true;

    while (active()) {
      final resolution = await resolver.resolve(
        channel,
        headers: headers,
        isActive: isActive,
        probeHttp: false,
      );
      if (!active() || resolution == null) return false;
      onLineAttempt?.call(channel.currentUrlIndex, channel.urls.length);

      var started = false;
      try {
        started = await open(resolution);
      } catch (_) {
        started = false;
      }
      if (!active()) return false;
      if (started) return true;
      if (!channel.rotateUrl()) return false;
    }
    return false;
  }
}

/// 监听首次起播结果。
///
/// 仅出现 `playing=true` 不能说明媒体真的可播放。必须同时观察到播放进度
/// 或有效视频尺寸，并保持 [settleDuration] 的稳定就绪状态，才判定成功。
///
/// `stream.error` 可能来自旧媒体、瞬时重连或非致命错误，因此不能单独作为
/// 换线依据。只有实际打开失败，或超时仍无法获得就绪信号，才判定线路失败。
/// 调用方负责 dispose，使用完即释放全部流订阅和计时器。
class LiveStartupMonitor {
  final Completer<bool> _completer = Completer<bool>();
  final Duration settleDuration;
  bool? _result;
  bool _armed = false;
  bool _playing = false;
  bool _playingReported = false;
  bool _hasProgress = false;
  bool _hasVideo = false;
  Timer? _settleTimer;
  late final StreamSubscription<bool> _playingSubscription;
  late final StreamSubscription<Duration> _positionSubscription;
  late final StreamSubscription<int?> _widthSubscription;
  late final StreamSubscription<int?> _heightSubscription;

  LiveStartupMonitor({
    required Stream<bool> playing,
    required Stream<Duration> position,
    required Stream<int?> width,
    required Stream<int?> height,
    this.onPlaying,
    this.onStarted,
    this.settleDuration = const Duration(milliseconds: 1500),
  }) {
    _playingSubscription = playing.listen((value) {
      if (!_armed || _completer.isCompleted) return;
      _playing = value;
      if (value && !_playingReported) {
        _playingReported = true;
        onPlaying?.call();
      }
      if (!value) {
        _settleTimer?.cancel();
        _settleTimer = null;
      }
      _maybeConfirm();
    });
    _positionSubscription = position.listen((value) {
      if (!_armed || value <= Duration.zero) return;
      _hasProgress = true;
      _maybeConfirm();
    });
    _widthSubscription = width.listen((value) {
      if (!_armed || value == null || value <= 0) return;
      _hasVideo = true;
      _maybeConfirm();
    });
    _heightSubscription = height.listen((value) {
      if (!_armed || value == null || value <= 0) return;
      _hasVideo = true;
      _maybeConfirm();
    });
  }

  final void Function()? onPlaying;
  final void Function()? onStarted;

  /// open 完成、调用 play 前启用就绪判定。
  void arm({
    bool? playing,
    Duration? position,
    int? width,
    int? height,
  }) {
    if (_completer.isCompleted) return;
    _armed = true;
    if (playing == true) {
      _playing = true;
      if (!_playingReported) {
        _playingReported = true;
        onPlaying?.call();
      }
    }
    if (position != null && position > Duration.zero) {
      _hasProgress = true;
    }
    if ((width != null && width > 0) || (height != null && height > 0)) {
      _hasVideo = true;
    }
    _maybeConfirm();
  }

  bool? get result => _result;

  Future<bool> wait(
    Duration timeout, {
    bool Function()? isActive,
    Duration poll = const Duration(milliseconds: 100),
  }) async {
    final watch = Stopwatch()..start();
    while (isActive?.call() ?? true) {
      final remaining = timeout - watch.elapsed;
      if (remaining <= Duration.zero) return false;
      final slice = remaining < poll ? remaining : poll;
      try {
        return await _completer.future.timeout(slice);
      } on TimeoutException {
        // 分片等待，允许换台/刷新后尽快结束旧起播监控。
      }
    }
    return false;
  }

  void dispose() {
    _settleTimer?.cancel();
    unawaited(_playingSubscription.cancel());
    unawaited(_positionSubscription.cancel());
    unawaited(_widthSubscription.cancel());
    unawaited(_heightSubscription.cancel());
  }

  void _maybeConfirm() {
    if (_completer.isCompleted ||
        !_armed ||
        !_playing ||
        (!_hasProgress && !_hasVideo) ||
        _settleTimer != null) {
      return;
    }
    _settleTimer = Timer(settleDuration, () => _finish(true));
  }

  void _finish(bool success) {
    if (_completer.isCompleted) return;
    _settleTimer?.cancel();
    _settleTimer = null;
    _result = success;
    _completer.complete(success);
    if (success) onStarted?.call();
  }
}

Future<String?> sniffLivePage(
  String url,
  Map<String, String> headers,
) => ResourceSniffer.sniff(url: url, headers: headers);

/// HTTP 首跳可用性探测。3xx 视为上游存活，与 DSPLayer 电视选线一致。
Future<bool> probeLiveStream(String url, {Dio? dio}) async {
  final client = dio ?? HttpClientFactory.http11Dio;
  final options = Options(
    followRedirects: false,
    validateStatus: _acceptAllStatus,
    sendTimeout: const Duration(seconds: 3),
    receiveTimeout: const Duration(seconds: 3),
  );

  try {
    final response = await client.head<void>(url, options: options);
    if (response.statusCode != null && response.statusCode! < 400) return true;
  } catch (_) {
    // HEAD 常被中转服务拒绝，继续用 GET 复核。
  }

  try {
    final response = await client.get<ResponseBody>(
      url,
      options: options.copyWith(responseType: ResponseType.stream),
    );
    await _cancelResponseStream(response.data);
    return response.statusCode != null && response.statusCode! < 400;
  } catch (_) {
    return false;
  }
}

bool _acceptAllStatus(int? _) => true;

Future<void> _cancelResponseStream(ResponseBody? body) async {
  if (body == null) return;
  final subscription = body.stream.listen((_) {});
  await subscription.cancel();
}
