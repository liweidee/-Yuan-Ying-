import 'dart:async';

typedef PlaybackRequestErrorHandler =
    void Function(Object error, StackTrace stackTrace);

/// 跟踪异步播放命令，但不把命令 Future 的完成当成“播放启动完成”。
///
/// just_audio 的 `play()` Future 在播放结束、暂停或停止时才完成；不同平台
/// 适配器的返回时机也不一致。这里只负责消费最终结果及异步错误。
class PlaybackRequestTracker {
  int _generation = 0;
  bool _disposed = false;

  void track(
    Future<void> Function() start, {
    required PlaybackRequestErrorHandler onError,
    bool Function(Object error)? shouldIgnore,
  }) {
    if (_disposed) return;

    final generation = ++_generation;
    Future<void> request;
    try {
      request = start();
    } catch (error, stackTrace) {
      _report(
        generation,
        error,
        stackTrace,
        onError: onError,
        shouldIgnore: shouldIgnore,
      );
      return;
    }

    unawaited(
      _observe(
        request,
        generation,
        onError: onError,
        shouldIgnore: shouldIgnore,
      ),
    );
  }

  /// 当前命令被暂停、停止或替换后，忽略它迟到的异常。
  void cancelOutstanding() {
    _generation++;
  }

  void dispose() {
    _disposed = true;
    _generation++;
  }

  Future<void> _observe(
    Future<void> request,
    int generation, {
    required PlaybackRequestErrorHandler onError,
    bool Function(Object error)? shouldIgnore,
  }) async {
    try {
      await request;
    } catch (error, stackTrace) {
      _report(
        generation,
        error,
        stackTrace,
        onError: onError,
        shouldIgnore: shouldIgnore,
      );
    }
  }

  void _report(
    int generation,
    Object error,
    StackTrace stackTrace, {
    required PlaybackRequestErrorHandler onError,
    bool Function(Object error)? shouldIgnore,
  }) {
    if (_disposed || generation != _generation) return;
    if (shouldIgnore?.call(error) ?? false) return;
    onError(error, stackTrace);
  }
}
