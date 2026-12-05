import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

class DebugLogEntry {
  final DateTime timestamp;
  final String method;
  final String url;
  final String? requestId;
  final Map<String, String>? headers;
  final Map<String, String>? responseHeaders;
  final String? requestBody;
  final int? statusCode;
  final String? responseBody;
  final int? responseSize;
  final int? durationMs;
  final String? error;
  final String source;

  DebugLogEntry({
    required this.timestamp,
    required this.method,
    required this.url,
    this.requestId,
    this.headers,
    this.responseHeaders,
    this.requestBody,
    this.statusCode,
    this.responseBody,
    this.responseSize,
    this.durationMs,
    this.error,
    required this.source,
  });

  Map<String, String>? get safeHeaders =>
      headers == null ? null : _sanitizeHeaders(headers!);

  Map<String, String>? get safeResponseHeaders =>
      responseHeaders == null ? null : _sanitizeHeaders(responseHeaders!);

  String get uniqueKey =>
      requestId ??
      '${timestamp.microsecondsSinceEpoch}|$method|$url|$statusCode';

  /// 内存实时列表只保留可展示预览；完整内容仍由 JSONL 落盘保存。
  DebugLogEntry forRecentPreview() {
    return DebugLogEntry(
      timestamp: timestamp,
      method: method,
      url: url,
      requestId: requestId,
      headers: safeHeaders,
      responseHeaders: safeResponseHeaders,
      requestBody: requestBody == null
          ? null
          : _truncate(requestBody!, 10 * 1024),
      statusCode: statusCode,
      responseBody: responseBody == null
          ? null
          : _truncate(responseBody!, 32 * 1024),
      responseSize: responseSize,
      durationMs: durationMs,
      error: error,
      source: source,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'timestamp': timestamp.millisecondsSinceEpoch,
      'time': timestamp.toIso8601String(),
      'method': method,
      'url': url,
      'source': source,
    };
    if (requestId != null && requestId!.isNotEmpty) {
      map['requestId'] = requestId;
    }
    if (headers != null && headers!.isNotEmpty) {
      map['headers'] = safeHeaders;
    }
    if (responseHeaders != null && responseHeaders!.isNotEmpty) {
      map['responseHeaders'] = safeResponseHeaders;
    }
    // 请求体：限制长度（防止超大请求体）
    if (requestBody != null && requestBody!.isNotEmpty) {
      map['requestBody'] = _truncate(requestBody!, 10240); // 提高到 10KB
    }
    if (statusCode != null) map['statusCode'] = statusCode;
    // 响应体：不再截断，保留完整
    if (responseBody != null && responseBody!.isNotEmpty) {
      map['responseBody'] = responseBody;
    }
    if (responseSize != null) map['responseSize'] = responseSize;
    if (durationMs != null) map['durationMs'] = durationMs;
    if (error != null && error!.isNotEmpty) map['error'] = error;
    return map;
  }

  static DebugLogEntry fromJson(Map<String, dynamic> json) {
    return DebugLogEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int),
      method: json['method'] as String? ?? 'GET',
      url: json['url'] as String? ?? '',
      requestId: json['requestId'] as String?,
      headers: (json['headers'] as Map?)?.cast<String, String>(),
      responseHeaders: (json['responseHeaders'] as Map?)
          ?.cast<String, String>(),
      requestBody: json['requestBody'] as String?,
      statusCode: json['statusCode'] as int?,
      responseBody: json['responseBody'] as String?,
      responseSize: json['responseSize'] as int?,
      durationMs: json['durationMs'] as int?,
      error: json['error'] as String?,
      source: json['source'] as String? ?? 'unknown',
    );
  }

  static Map<String, String> _sanitizeHeaders(Map<String, String> input) {
    final filtered = <String, String>{};
    for (final entry in input.entries) {
      final key = entry.key.toLowerCase();
      final sensitive =
          key == 'authorization' ||
          key == 'proxy-authorization' ||
          key == 'x-emby-authorization' ||
          key == 'cookie' ||
          key == 'set-cookie' ||
          key.contains('token') ||
          key.contains('api-key') ||
          key.contains('apikey') ||
          key.contains('secret');
      filtered[entry.key] = sensitive ? '***' : entry.value;
    }
    return filtered;
  }

  String _truncate(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    return '${text.substring(0, maxLen)}... (truncated, total ${text.length} chars)';
  }
}

class DebugLogService extends GetxService {
  static DebugLogService get instance => Get.find<DebugLogService>();

  final RxBool enabled = RxBool(false);
  final RxInt logCount = RxInt(0);
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static const int recentCapacity = 200;
  static const int maxPendingRequests = 500;
  final _logQueue = <DebugLogEntry>[];
  final Map<String, DebugLogEntry> _pendingRequests = {};
  final List<DebugLogEntry> _recentEntries = <DebugLogEntry>[];
  final _maxQueueSize = 50;
  Timer? _flushTimer;
  File? _logFile;
  IOSink? _sink;
  bool _isWriting = false;
  int _requestCounter = 0;

  /// 最近完成的请求/响应记录，旧 -> 新。供悬浮接口页实时展示。
  List<DebugLogEntry> get recentEntries =>
      List<DebugLogEntry>.unmodifiable(_recentEntries);

  @override
  void onInit() {
    super.onInit();
    try {
      enabled.value = SettingPref.enableDebugLog;
    } catch (_) {
      enabled.value = false;
    }
    _initLogFile();
    _flushTimer = Timer.periodic(const Duration(seconds: 5), (_) => _flush());
  }

  @override
  void onClose() {
    _flushTimer?.cancel();
    unawaited(flushPending().whenComplete(() => _sink?.close()));
    super.onClose();
  }

  Future<void> _initLogFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final logDir = Directory('${dir.path}/debug_logs');
      if (!await logDir.exists()) await logDir.create(recursive: true);
      final dateStr = DateTime.now().toIso8601String().substring(0, 10);
      _logFile = File('${logDir.path}/debug_$dateStr.jsonl');
      _sink = _logFile!.openWrite(mode: FileMode.append);
      await _countLogs();
    } catch (e) {
      debugPrint('[DebugLog] init error: $e');
    }
  }

  Future<void> _countLogs() async {
    try {
      if (_logFile == null || !await _logFile!.exists()) {
        logCount.value = 0;
        _revisionBump();
        return;
      }
      final lines = await _logFile!.readAsLines();
      logCount.value = lines.length;
      final start = (lines.length - recentCapacity)
          .clamp(0, lines.length)
          .toInt();
      final loaded = <DebugLogEntry>[];
      for (final line in lines.skip(start)) {
        try {
          final json = jsonDecode(line) as Map<String, dynamic>;
          loaded.add(DebugLogEntry.fromJson(json).forRecentPreview());
        } catch (_) {
          // 单条坏记录不影响其它历史记录。
        }
      }
      final live = List<DebugLogEntry>.of(_recentEntries);
      final keys = loaded.map(_recentKey).toSet();
      for (final entry in live) {
        if (keys.add(_recentKey(entry))) loaded.add(entry);
      }
      loaded.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      _recentEntries
        ..clear()
        ..addAll(
          loaded.length <= recentCapacity
              ? loaded
              : loaded.sublist(loaded.length - recentCapacity),
        );
      _revisionBump();
    } catch (_) {
      logCount.value = 0;
    }
  }

  void setEnabled(bool value) {
    enabled.value = value;
    SettingPref.enableDebugLog = value;
    if (!value) {
      _logQueue.clear();
      _pendingRequests.clear();
    }
  }

  String logRequest({
    required String method,
    required String url,
    Map<String, String>? headers,
    String? requestBody,
    required String source,
    String? requestId,
  }) {
    final id =
        requestId ??
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
            '${(_requestCounter++).toRadixString(36)}';
    if (!enabled.value) return id;
    final entry = DebugLogEntry(
      timestamp: DateTime.now(),
      method: method,
      url: url,
      requestId: id,
      headers: headers,
      requestBody: requestBody,
      source: source,
    );
    _pendingRequests[id] = entry;
    if (_pendingRequests.length > maxPendingRequests) {
      _pendingRequests.remove(_pendingRequests.keys.first);
    }
    return id;
  }

  void logResponse({
    required String url,
    required String method,
    String? requestId,
    Map<String, String>? responseHeaders,
    int? statusCode,
    String? responseBody,
    int? responseSize,
    int? durationMs,
    String? error,
    required String source,
  }) {
    if (!enabled.value) return;
    final now = DateTime.now();
    String? matchedId;
    if (requestId != null && _pendingRequests.containsKey(requestId)) {
      matchedId = requestId;
    } else {
      for (final candidate in _pendingRequests.entries.toList().reversed) {
        final entry = candidate.value;
        if (entry.method == method &&
            entry.url == url &&
            entry.source == source &&
            now.difference(entry.timestamp).inSeconds < 10) {
          matchedId = candidate.key;
          break;
        }
      }
    }
    if (matchedId != null) {
      final entry = _pendingRequests.remove(matchedId)!;
      final completed = DebugLogEntry(
        timestamp: entry.timestamp,
        method: entry.method,
        url: entry.url,
        requestId: entry.requestId,
        headers: entry.headers,
        responseHeaders: responseHeaders,
        requestBody: entry.requestBody,
        statusCode: statusCode,
        responseBody: responseBody,
        responseSize: responseSize,
        durationMs: durationMs,
        error: error,
        source: entry.source,
      );
      _logQueue.add(completed);
      _addRecent(completed);
      if (_logQueue.length >= _maxQueueSize) {
        _flush();
      }
    } else {
      final entry = DebugLogEntry(
        timestamp: now,
        method: method,
        url: url,
        requestId: requestId,
        responseHeaders: responseHeaders,
        statusCode: statusCode,
        responseBody: responseBody,
        responseSize: responseSize,
        durationMs: durationMs,
        error: error,
        source: source,
      );
      _logQueue.add(entry);
      _addRecent(entry);
      if (_logQueue.length >= _maxQueueSize) {
        _flush();
      }
    }
  }

  void _addRecent(DebugLogEntry entry) {
    _recentEntries.add(entry.forRecentPreview());
    if (_recentEntries.length > recentCapacity) {
      _recentEntries.removeRange(
        0,
        _recentEntries.length - recentCapacity,
      );
    }
    _revisionBump();
  }

  static String _recentKey(DebugLogEntry entry) => entry.uniqueKey;

  void _revisionBump() => revision.value++;

  Future<void> _flush() async {
    final sink = _sink;
    if (_logQueue.isEmpty || _isWriting || sink == null) return;
    _isWriting = true;
    final entries = List<DebugLogEntry>.from(_logQueue);
    try {
      for (final entry in entries) {
        sink.writeln(jsonEncode(entry.toJson()));
      }
      await sink.flush();
      _logQueue.removeRange(0, entries.length);
      logCount.value += entries.length;
    } catch (e) {
      debugPrint('[DebugLog] flush error: $e');
    } finally {
      _isWriting = false;
    }
  }

  /// 把已完成但仍在 5 秒合批队列中的记录写入 JSONL。
  ///
  /// 供读取首屏、复制和导出前调用，避免用户看到“刚发生的请求不在文件里”。
  Future<void> flushPending() async {
    var attempts = 0;
    while (_isWriting && attempts < 50) {
      attempts++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await _flush();
  }

  Future<List<DebugLogEntry>> readLogs({
    int page = 0,
    int pageSize = 50,
  }) async {
    try {
      await flushPending();
      if (_logFile == null || !await _logFile!.exists()) return [];
      final lines = await _logFile!.readAsLines();
      final reversed = lines.reversed.toList();
      final start = page * pageSize;
      final end = (start + pageSize).clamp(0, reversed.length);
      final result = <DebugLogEntry>[];
      for (int i = start; i < end; i++) {
        try {
          final json = jsonDecode(reversed[i]) as Map<String, dynamic>;
          result.add(DebugLogEntry.fromJson(json));
        } catch (_) {}
      }
      return result;
    } catch (e) {
      debugPrint('[DebugLog] read error: $e');
      return [];
    }
  }

  /// 修复：正确清除日志文件
  Future<void> clearLogs() async {
    _logQueue.clear();
    _pendingRequests.clear();
    _recentEntries.clear();
    _revisionBump();
    try {
      await flushPending();
      // 先关闭 sink
      await _sink?.close();
      _sink = null;

      if (_logFile != null && await _logFile!.exists()) {
        await _logFile!.delete();
      }
      logCount.value = 0;
      _revisionBump();
      // 重新初始化
      await _initLogFile();
    } catch (e) {
      debugPrint('[DebugLog] clear error: $e');
      _revisionBump();
      // 尝试恢复
      await _initLogFile();
    }
  }

  Future<String> exportLogs() async {
    try {
      await flushPending();
      if (_logFile == null || !await _logFile!.exists()) return '[]';
      final lines = await _logFile!.readAsLines();
      final entries = <Map<String, dynamic>>[];
      for (final line in lines) {
        try {
          entries.add(jsonDecode(line) as Map<String, dynamic>);
        } catch (_) {}
      }
      return jsonEncode({
        'exportTime': DateTime.now().toIso8601String(),
        'totalCount': entries.length,
        'logs': entries,
      });
    } catch (e) {
      debugPrint('[DebugLog] export error: $e');
      return '[]';
    }
  }
}
