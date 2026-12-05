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
        if (!candidate.startsWith('http')) {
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
  }) async {
    bool active() => isActive?.call() ?? true;

    while (active()) {
      final resolution = await resolver.resolve(
        channel,
        headers: headers,
        isActive: isActive,
      );
      if (!active() || resolution == null) return false;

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

/// 监听首次起播结果：首个 playing=true 为成功，首个 error 为失败。
/// 调用方负责 dispose，使用完即释放两个流订阅。
class LiveStartupMonitor {
  final Completer<bool> _completer = Completer<bool>();
  bool? _result;
  late final StreamSubscription<bool> _playingSubscription;
  late final StreamSubscription<String> _errorSubscription;

  LiveStartupMonitor({
    required Stream<bool> playing,
    required Stream<String> errors,
    void Function()? onStarted,
  }) {
    _playingSubscription = playing.listen((value) {
      if (value && !_completer.isCompleted) {
        _result = true;
        _completer.complete(true);
        onStarted?.call();
      }
    });
    _errorSubscription = errors.listen((_) {
      if (!_completer.isCompleted) {
        _result = false;
        _completer.complete(false);
      }
    });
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
    unawaited(_playingSubscription.cancel());
    unawaited(_errorSubscription.cancel());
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
