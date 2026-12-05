import 'dart:collection' show ListQueue;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show
        FlutterError,
        ValueListenable,
        ValueNotifier,
        VoidCallback,
        debugPrint,
        visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:yuanying/services/runtime_log/floating_log_settings.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_entry.dart';

/// 实时运行日志汇聚层。
///
/// 这是悬浮日志的独立内存数据面，不替代任何现有落盘日志服务。关闭悬浮
/// 日志时，[debugPrint] 仅原样转发；归一、脱敏和入队全部短路。
class RuntimeLogBuffer {
  RuntimeLogBuffer._();

  static final RuntimeLogBuffer instance = RuntimeLogBuffer._();

  static const capacityTiers = <int>[500, 1000, 3000, 10000];
  static const messageMax = 16 * 1024;
  static const detailMax = 48 * 1024;
  static const maxBufferedChars = 2 * 1024 * 1024;

  final ListQueue<RuntimeLogEntry> _buffer = ListQueue();
  int _capacity = 3000;
  int _bufferedChars = 0;
  int _seq = 0;
  int _traceCounter = 0;
  int dropped = 0;
  int unreadWarnError = 0;
  int unreadError = 0;
  bool collectPaused = false;
  String? currentTrace;

  final _CountedNotifier<int> _revision = _CountedNotifier<int>(0);
  bool _dirty = false;
  bool _flushScheduled = false;
  bool _installed = false;
  bool? _captureEnabledOverride;

  ValueListenable<int> get revision => _revision;
  int get totalCount => _buffer.length;
  int get capacity => _capacity;
  int get bufferedChars => _bufferedChars;
  bool get installed => _installed;
  bool get collecting =>
      (_captureEnabledOverride ?? FloatingLogSettings.enabled.value) &&
      !collectPaused;

  /// 应用启动后调用一次。必须晚于存储初始化和 Flutter Binding 初始化。
  void install() {
    if (_installed) return;
    _installed = true;

    final originalPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      originalPrint(message, wrapWidth: wrapWidth);
      try {
        ingestPrint(message);
      } catch (_) {
        // 日志管道不能反向影响业务调用点。
      }
    };

    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      log(
        RuntimeLogLevel.error,
        'flutter',
        details.exceptionAsString(),
        detail: details.stack?.toString(),
      );
      previousFlutterHandler?.call(details);
    };

    final previousAsyncHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      log(
        RuntimeLogLevel.error,
        'crash',
        '未捕获异步错误: $error',
        detail: stack.toString(),
      );
      return previousAsyncHandler?.call(error, stack) ?? false;
    };
  }

  /// 接管无结构化级别的旧 [debugPrint] 输出。
  void ingestPrint(String? raw) {
    if (raw == null || raw.isEmpty || !collecting) return;
    final (source, body) = normalizePrefix(raw);
    final level = inferLevel(body);
    final redacted = redact(_truncate(body, messageMax + detailMax));
    final message = redacted.length > messageMax
        ? redacted.substring(0, messageMax)
        : redacted;
    final detail = redacted.length > messageMax
        ? redacted.substring(messageMax)
        : null;
    _push(level, source, message, detail: detail);
  }

  /// 显式写入实时日志。
  void log(
    RuntimeLogLevel level,
    String source,
    String message, {
    String? detail,
  }) {
    if (!collecting) return;
    _push(
      level,
      source.trim().isEmpty ? 'app' : source.trim(),
      _truncate(redact(message), messageMax),
      detail: detail == null || detail.isEmpty
          ? null
          : _truncate(redact(detail), detailMax),
    );
  }

  void _push(
    RuntimeLogLevel level,
    String source,
    String message, {
    String? detail,
  }) {
    if (!collecting) return;
    while (_buffer.isNotEmpty &&
        (_buffer.length >= _capacity ||
            _bufferedChars + message.length + (detail?.length ?? 0) >
                maxBufferedChars)) {
      _removeOldest();
    }
    if (_buffer.length >= _capacity ||
        _bufferedChars + message.length + (detail?.length ?? 0) >
            maxBufferedChars) {
      dropped++;
      return;
    }
    _buffer.add(
      RuntimeLogEntry(
        seq: ++_seq,
        timestamp: DateTime.now(),
        level: level,
        source: source,
        message: message,
        detail: detail,
        traceId: currentTrace,
      ),
    );
    _bufferedChars += message.length + (detail?.length ?? 0);
    if (level == RuntimeLogLevel.warn || level == RuntimeLogLevel.error) {
      unreadWarnError++;
      if (level == RuntimeLogLevel.error) unreadError++;
    }
    _dirty = true;
    _scheduleFlush();
  }

  List<RuntimeLogEntry> snapshot() => List<RuntimeLogEntry>.of(_buffer);

  Map<String, int> sourceCounts() {
    final counts = <String, int>{};
    for (final entry in _buffer) {
      counts[entry.source] = (counts[entry.source] ?? 0) + 1;
    }
    return counts;
  }

  void clear() {
    _buffer.clear();
    _bufferedChars = 0;
    dropped = 0;
    unreadWarnError = 0;
    unreadError = 0;
    _dirty = true;
    _flushNow();
  }

  void clearUnread() {
    unreadWarnError = 0;
    unreadError = 0;
    _flushNow();
  }

  /// 悬浮层重新出现时补发一次挂起更新。
  ///
  /// 全屏/PiP 过滤期间可能没有 revision 消费者，补发保证角标和窗口拿到的
  /// 是最新快照，而不是等下一行日志才刷新。
  void notifyConsumersAttached() {
    if (!_dirty) return;
    _dirty = false;
    _revision.value++;
  }

  void setCapacity(int value) {
    _capacity = capacityTiers.reduce(
      (current, next) =>
          (next - value).abs() < (current - value).abs() ? next : current,
    );
    while (_buffer.length > _capacity) {
      _removeOldest();
    }
    _dirty = true;
    _flushNow();
  }

  String beginTrace() {
    final now = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final tail = now.length <= 5 ? now : now.substring(now.length - 5);
    final id = '$tail${(_traceCounter++).toRadixString(36).padLeft(3, '0')}';
    currentTrace = id;
    return id;
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    if (_revision.listenerCount == 0) {
      _flushScheduled = false;
      return;
    }
    try {
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => _flushNow())
        ..ensureVisualUpdate();
    } catch (_) {
      _flushNow();
    }
  }

  void _flushNow() {
    _flushScheduled = false;
    if (!_dirty) return;
    _dirty = false;
    _revision.value++;
  }

  void _removeOldest() {
    final removed = _buffer.removeFirst();
    _bufferedChars -= removed.message.length + (removed.detail?.length ?? 0);
    if (_bufferedChars < 0) _bufferedChars = 0;
    dropped++;
  }

  static String _truncate(String text, int max) {
    if (text.length <= max) return text;
    return '${text.substring(0, max)}…[截断 ${text.length - max} 字符]';
  }

  static const _prefixTags = <String, String>{
    'action': 'action',
    'actionrenderer': 'action',
    'detailcontroller': 'player',
    'plvideoplayer': 'player',
    'mpdparser': 'player',
    'videoplayerengine': 'player',
    'fvpengine': 'player',
    'externalplayer': 'player',
    'mediaproxy': 'proxy',
    'mediaproxybackend': 'proxy',
    'adblockproxyservice': 'proxy',
    'adblock': 'proxy',
    'catvod': 'catvod',
    'catvodspider': 'catvod',
    'spiderservice': 'catvod',
    'catvodopen': 'catvod',
    'sourcemanager': 'catvod',
    'catjs': 'catvod',
    'catpaw': 'catvod',
    'node': 'catvod',
    'nodeerr': 'catvod',
    'dm': 'danmaku',
    'danmaku': 'danmaku',
    'danmakusearch': 'danmaku',
    'drpy2': 'drpy2',
    'drpy3': 'drpy3',
    'drpy3worker': 'drpy3',
    'qjs': 'qjs',
    'debuglog': 'log',
    'update': 'update',
    'browser': 'browser',
    'homeweb': 'browser',
    'downloader': 'download',
    'homecontroller': 'home',
    'homepage': 'home',
    'jellyfin': 'jellyfin',
    'jellyfinhomecontroller': 'jellyfin',
    'jellyfinlibrarycontroller': 'jellyfin',
    'jellyfinfavoritecontroller': 'jellyfin',
    'emby': 'emby',
    'embyhomecontroller': 'emby',
    'embylibrarycontroller': 'emby',
    'embyfavoritecontroller': 'emby',
    'magnet': 'magnet',
    'magnetplugin': 'magnet',
    'marketmanager': 'plugin',
    'installmanager': 'plugin',
    'importpackagedialog': 'plugin',
    'agent': 'agent',
    'agentruntime': 'agent',
    'agenttoolregistry': 'agent',
    'agentllmserver': 'agent',
    'agentuigateway': 'agent',
    'agentuipage': 'agent',
  };

  static final _prefixPattern = RegExp(r'^\[([^\]]+)\]\s*');

  static (String, String) normalizePrefix(String text) {
    final match = _prefixPattern.firstMatch(text);
    if (match == null) return ('app', text);
    final raw = match.group(1)!.trim();
    final normalized = raw.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9_]+'),
      '',
    );
    final source = normalized.isEmpty ? raw : normalized;
    return (_prefixTags[source] ?? source, text.substring(match.end));
  }

  static final _errorPattern = RegExp(
    r'(^|[^a-z0-9_])(error|exception|failed|failure)',
    caseSensitive: false,
  );
  static final _warningPattern = RegExp(
    r'(^|[^a-z0-9_])(warn|warning)',
    caseSensitive: false,
  );

  static RuntimeLogLevel inferLevel(String message) {
    if (_errorPattern.hasMatch(message) ||
        message.contains('失败') ||
        message.contains('异常')) {
      return RuntimeLogLevel.error;
    }
    if (_warningPattern.hasMatch(message) ||
        message.contains('警告') ||
        message.contains('⚠')) {
      return RuntimeLogLevel.warn;
    }
    return RuntimeLogLevel.debug;
  }

  static final _querySecretPattern = RegExp(
    r'([?&;](?:pwd|password|passwd|token|key|authorization|auth|cookie|secret|session)=)[^&;\s]+',
    caseSensitive: false,
  );
  static final _headerLikeSecretPattern = RegExp(
    r'((?:authorization|x-emby-authorization|cookie|set-cookie|proxy-authorization)\s*[:=]\s*)(.+)$',
    caseSensitive: false,
    multiLine: true,
  );
  static final _jsonSecretPattern = RegExp(
    r'''(["']?(?:pwd|password|passwd|token|key|authorization|auth|cookie|secret|session|access_token|api_key)["']?\s*:\s*["']?)([^"',}\s]+)''',
    caseSensitive: false,
  );

  static String redact(String text) {
    var result = text.replaceAllMapped(
      _querySecretPattern,
      (match) => '${match.group(1)}***',
    );
    result = result.replaceAllMapped(
      _headerLikeSecretPattern,
      (match) => '${match.group(1)}***',
    );
    return result.replaceAllMapped(
      _jsonSecretPattern,
      (match) => '${match.group(1)}***',
    );
  }

  @visibleForTesting
  void debugSetCaptureEnabled(bool? value) {
    _captureEnabledOverride = value;
  }

  @visibleForTesting
  void debugFlushNow() => _flushNow();
}

class _CountedNotifier<T> extends ValueNotifier<T> {
  _CountedNotifier(super.value);

  int listenerCount = 0;

  @override
  void addListener(VoidCallback listener) {
    listenerCount++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (listenerCount > 0) listenerCount--;
    super.removeListener(listener);
  }
}
