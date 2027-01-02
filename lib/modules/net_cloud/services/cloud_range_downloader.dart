import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:yuanying/modules/net_cloud/upstream/domain/downloads.dart'
    show RemoteIdentity;
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/transfer_http.dart';

enum CloudRangeResult { completed, fallback }

/// 将受 Range 支持且身份稳定的远端文件拆成独立分段文件下载。
///
/// 分段文件和清单只记录公开的 ETag/Last-Modified、大小和分段序号，不保存
/// 临时 URL、Cookie 或鉴权头。每个分段可独立续传；普通网络失败时其他分段
/// 继续完成，再由管理器统一等待 Wenxi 重试策略后只补齐缺失区间。
class CloudRangeDownloader {
  CloudRangeDownloader(this._http);

  final TransferHttp _http;
  static const _minimumPartBytes = 2 * 1024 * 1024;
  static const _maximumParts = 512;

  static Future<void> clearFiles(File output) =>
      _PartLayout(output, 0, 1).clear();

  Future<CloudRangeResult> download({
    required DownloadSpec spec,
    required File output,
    required RemoteIdentity identity,
    required int requestedConnections,
    required CancelToken cancel,
    required void Function(int received, int speed) onProgress,
  }) async {
    final total = identity.total;
    if (total <= 0 || identity.ifRange == null) {
      return CloudRangeResult.fallback;
    }
    final requested = requestedConnections.clamp(1, _maximumParts);
    final possible = (total / _minimumPartBytes).ceil().clamp(1, requested);
    if (possible <= 1 || requested <= 1) return CloudRangeResult.fallback;

    final parts = _PartLayout(output, total, possible);
    final manifest = await parts.readManifest();
    if (manifest == null || !manifest.matches(identity, possible)) {
      await parts.clear();
      await parts.writeManifest(identity, possible);
    }

    final child = CancelToken();
    cancel.whenCancel.then((_) {
      if (!child.isCancelled) child.cancel('父任务已取消');
    });

    final lengths = <int>[];
    for (var index = 0; index < possible; index++) {
      final part = parts.file(index);
      final range = parts.range(index);
      var length = part.existsSync() ? part.lengthSync() : 0;
      if (length > range.$2 - range.$1) {
        await part.delete();
        length = 0;
      }
      lengths.add(length);
    }
    var received = lengths.fold<int>(0, (sum, value) => sum + value);
    final clock = Stopwatch()..start();
    var sampledAt = 0;
    var sampledBytes = 0;

    void report(int delta) {
      received += delta;
      sampledBytes += delta;
      final elapsed = clock.elapsedMilliseconds;
      if (elapsed - sampledAt < 500) return;
      final speed = sampledBytes * 1000 ~/ (elapsed - sampledAt);
      sampledBytes = 0;
      sampledAt = elapsed;
      onProgress(received, speed);
    }

    Object? failure;
    StackTrace? failureStack;
    var unsupported = false;
    var invalidRange = false;
    Future<void> worker(int index) async {
      final range = parts.range(index);
      final length = range.$2 - range.$1;
      var offset = lengths[index];
      if (length == offset) return;
      IOSink? sink;
      try {
        final response = await _http.streamDownload(
          DownloadSpec(
            url: spec.url,
            headers: spec.headers,
            fileName: spec.fileName,
            relativePath: spec.relativePath,
            expectedSize: spec.expectedSize,
            source: spec.source,
            profile: spec.profile,
            networkPolicy: spec.networkPolicy,
            cleanup: spec.cleanup,
          ),
          cancel: child,
          rangeStart: range.$1 + offset,
          rangeEnd: range.$2 - 1,
          ifRange: identity.ifRange,
        );
        final code = response.statusCode ?? 0;
        final body = response.data!;
        if (code == 200) {
          await body.stream.listen(null).cancel();
          unsupported = true;
          if (!child.isCancelled) child.cancel('服务器忽略 Range');
          return;
        }
        if (code != 206) {
          await body.stream.listen(null).cancel();
          throw DownloadHttpException.response(response);
        }
        final contentRange = response.headers.value('content-range');
        final start = _rangeStart(contentRange);
        final remoteTotal = _rangeTotal(contentRange);
        if (start != range.$1 + offset || remoteTotal != total) {
          await body.stream.listen(null).cancel();
          invalidRange = true;
          if (!child.isCancelled) child.cancel('续传范围无效');
          return;
        }
        sink = parts.file(index).openWrite(mode: FileMode.append);
        await for (final chunk in body.stream) {
          if (child.isCancelled || cancel.isCancelled) break;
          sink.add(chunk);
          offset += chunk.length;
          report(chunk.length);
        }
        final current = sink;
        sink = null;
        try {
          await current.flush();
        } catch (_) {
          await _closeQuietly(current);
          rethrow;
        }
        await current.close();
        if (cancel.isCancelled) return;
        if (child.isCancelled) return;
        if (offset != range.$2) {
          throw const DownloadNetworkException('truncated');
        }
      } catch (error, stack) {
        await _closeQuietly(sink);
        sink = null;
        if (cancel.isCancelled || unsupported) return;
        if (error is DioException && CancelToken.isCancel(error)) return;
        if (failure == null) {
          failure = error;
          failureStack = stack;
        }
      }
    }

    await Future.wait([
      for (var index = 0; index < possible; index++) worker(index),
    ]);
    if (cancel.isCancelled) return CloudRangeResult.fallback;
    if (unsupported) {
      await parts.clear();
      return CloudRangeResult.fallback;
    }
    if (invalidRange) {
      await parts.clear();
      throw const DownloadNetworkException('invalidRange');
    }
    if (failure != null) {
      Error.throwWithStackTrace(failure!, failureStack ?? StackTrace.current);
    }

    for (var index = 0; index < possible; index++) {
      final range = parts.range(index);
      if (!parts.file(index).existsSync() ||
          parts.file(index).lengthSync() != range.$2 - range.$1) {
        throw const DownloadNetworkException('truncated');
      }
    }
    await _merge(parts, output, total);
    await parts.clear();
    onProgress(total, 0);
    return CloudRangeResult.completed;
  }

  Future<void> _merge(_PartLayout parts, File output, int total) async {
    final merged = File('${output.path}.netcloud.merge');
    final sink = merged.openWrite(mode: FileMode.write);
    try {
      for (var index = 0; index < parts.count; index++) {
        await for (final chunk in parts.file(index).openRead()) {
          sink.add(chunk);
        }
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      await _closeQuietly(sink);
      rethrow;
    }
    if (!merged.existsSync() || merged.lengthSync() != total) {
      throw const DownloadNetworkException('truncated');
    }
    if (output.existsSync()) await output.delete();
    await merged.rename(output.path);
  }

  static int _rangeStart(String? value) {
    final match = RegExp(
      r'^bytes\s+(\d+)-\d+/',
      caseSensitive: false,
    ).firstMatch(value?.trim() ?? '');
    return int.tryParse(match?.group(1) ?? '') ?? -1;
  }

  static int _rangeTotal(String? value) {
    final match = RegExp(r'/(\d+)$').firstMatch(value?.trim() ?? '');
    return int.tryParse(match?.group(1) ?? '') ?? -1;
  }

  static Future<void> _closeQuietly(IOSink? sink) async {
    if (sink == null) return;
    try {
      await sink.close();
    } catch (_) {}
  }
}

class _RangeManifest {
  const _RangeManifest(this.identity, this.count);

  final RemoteIdentity identity;
  final int count;

  bool matches(RemoteIdentity remote, int expectedCount) =>
      count == expectedCount &&
      identity.total == remote.total &&
      identity.ifRange != null &&
      identity.ifRange == remote.ifRange &&
      remote.canResume(identity) &&
      identity.canResume(remote);
}

class _PartLayout {
  _PartLayout(this.output, this.total, this.count)
    : directory = output.parent,
      folder = output.path;

  final File output;
  final int total;
  final int count;
  final Directory directory;
  final String folder;

  File file(int index) => File('$folder.netcloud.part.$index');
  File get manifest => File('$folder.netcloud.parts.json');

  (int, int) range(int index) => (
    total * index ~/ count,
    total * (index + 1) ~/ count,
  );

  Future<_RangeManifest?> readManifest() async {
    if (!manifest.existsSync()) return null;
    try {
      final raw = jsonDecode(await manifest.readAsString());
      if (raw is! Map ||
          raw['version'] != 1 ||
          raw['total'] is! num ||
          raw['parts'] is! num ||
          (raw['etag'] != null && raw['etag'] is! String) ||
          (raw['modified'] != null && raw['modified'] is! String)) {
        return null;
      }
      return _RangeManifest(
        RemoteIdentity(
          (raw['total'] as num).toInt(),
          raw['etag'] as String?,
          raw['modified'] as String?,
        ),
        (raw['parts'] as num).toInt(),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> writeManifest(RemoteIdentity identity, int parts) async {
    await directory.create(recursive: true);
    await manifest.writeAsString(
      jsonEncode({
        'version': 1,
        'total': identity.total,
        'etag': identity.etag,
        'modified': identity.modified,
        'parts': parts,
      }),
      flush: true,
    );
  }

  Future<void> clear() async {
    if (!directory.existsSync()) return;
    final prefix = '${p.basename(output.path)}.netcloud.part.';
    final meta = p.basename(manifest.path);
    final merge = '${p.basename(output.path)}.netcloud.merge';
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name == meta || name == merge || name.startsWith(prefix)) {
        try {
          await entity.delete();
        } on FileSystemException {
          // 另一个已取消的连接可能刚释放句柄；下一次重试会继续清理。
        }
      }
    }
  }
}
