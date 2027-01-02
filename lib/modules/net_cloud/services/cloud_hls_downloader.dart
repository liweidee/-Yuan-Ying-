import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/hls.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/transfer_http.dart';

/// 下载未加密、已结束且不含独立音轨的 HLS 播放列表。
///
/// 已下载分片按序号保存在目标文件旁的临时目录，暂停、断线或重试时只保留
/// 完成的分片。清单文件仅写分片数量与路径指纹，不落盘带签名的分片 URL。
class CloudHlsDownloader {
  CloudHlsDownloader(this._http);

  final TransferHttp _http;

  static Future<void> clearFiles(File output) async {
    final directory = Directory('${output.path}.netcloud.hls');
    if (directory.existsSync()) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        // 正在退出的下载连接可能仍持有句柄，下一次启动会再次清理。
      }
    }
    final merged = File('${output.path}.netcloud.merge');
    if (merged.existsSync()) {
      try {
        await merged.delete();
      } on FileSystemException {
        // 与分片目录相同，失败后由下一次任务清理。
      }
    }
  }

  Future<void> download({
    required DownloadSpec spec,
    required File output,
    required String? version,
    required CancelToken cancel,
    required void Function(int received, int speed) onProgress,
  }) async {
    var playlist = await _http.textDownloadResponse(spec);
    for (var depth = 0; depth < 4; depth++) {
      final selected = HlsPlaylist.choose(playlist.url, playlist.text);
      if (selected == playlist.url) break;
      playlist = await _http.textDownloadResponse(spec, url: selected);
    }
    require(
      !playlist.text.contains('#EXT-X-STREAM-INF'),
      '视频播放列表嵌套过多',
    );
    final media = HlsPlaylist.media(playlist.url, playlist.text);
    final fingerprint = sha256
        .convert(
          utf8.encode(
            '${media.urls.map((url) {
              final uri = Uri.parse(url);
              return uri.replace(query: null, fragment: null).toString();
            }).join('\n')}\n${version ?? ''}',
          ),
        )
        .toString();
    final cache = _HlsCache(output, media.urls.length, fingerprint);
    if (!await cache.matches()) await cache.clear();
    await cache.writeManifest();

    var received = cache.completedBytes;
    final clock = Stopwatch()..start();
    var sampledAt = 0;
    var sampledBytes = 0;
    var speed = 0;
    for (var index = 0; index < media.urls.length; index++) {
      if (cancel.isCancelled) return;
      final target = cache.part(index);
      if (target.existsSync() && target.lengthSync() > 0) continue;
      final temporary = File('${target.path}.tmp');
      if (temporary.existsSync()) await temporary.delete();
      IOSink? sink;
      try {
        final response = await _http.streamDownload(
          DownloadSpec(
            url: media.urls[index],
            headers: spec.headers,
            fileName: spec.fileName,
            relativePath: spec.relativePath,
            expectedSize: spec.expectedSize,
            source: spec.source,
            profile: spec.profile,
            networkPolicy: spec.networkPolicy,
          ),
          cancel: cancel,
        );
        final code = response.statusCode ?? 0;
        final body = response.data!;
        if (code != 200 && code != 206) {
          await body.stream.listen(null).cancel();
          throw DownloadHttpException.response(response);
        }
        sink = temporary.openWrite(mode: FileMode.write);
        var partBytes = 0;
        await for (final chunk in body.stream) {
          if (cancel.isCancelled) break;
          sink.add(chunk);
          partBytes += chunk.length;
          received += chunk.length;
          sampledBytes += chunk.length;
          final elapsed = clock.elapsedMilliseconds;
          if (elapsed - sampledAt >= 500) {
            speed = sampledBytes * 1000 ~/ (elapsed - sampledAt);
            sampledBytes = 0;
            sampledAt = elapsed;
          }
          onProgress(received, speed);
        }
        final current = sink;
        try {
          await current.flush();
        } catch (_) {
          await _closeQuietly(current);
          sink = null;
          rethrow;
        }
        await current.close();
        sink = null;
        if (cancel.isCancelled) return;
        if (partBytes <= 0) {
          throw const DownloadNetworkException('emptyHlsPart');
        }
        if (target.existsSync()) await target.delete();
        await temporary.rename(target.path);
      } catch (error) {
        await _closeQuietly(sink);
        sink = null;
        if (cancel.isCancelled) return;
        if (error is DioException && CancelToken.isCancel(error)) return;
        rethrow;
      }
    }

    final merged = File('${output.path}.netcloud.merge');
    final sink = merged.openWrite(mode: FileMode.write);
    try {
      for (var index = 0; index < media.urls.length; index++) {
        await for (final chunk in cache.part(index).openRead()) {
          sink.add(chunk);
        }
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      await _closeQuietly(sink);
      rethrow;
    }
    if (cancel.isCancelled) return;
    if (!merged.existsSync() || merged.lengthSync() <= 0) {
      throw const DownloadNetworkException('emptyHlsOutput');
    }
    final outputBytes = merged.lengthSync();
    if (output.existsSync()) await output.delete();
    await merged.rename(output.path);
    try {
      await cache.clear();
    } on FileSystemException {
      // 临时缓存清理失败不覆盖已成功保存的最终文件；删除任务时还会重试。
    }
    onProgress(outputBytes, 0);
  }

  static Future<void> _closeQuietly(IOSink? sink) async {
    if (sink == null) return;
    try {
      await sink.close();
    } catch (_) {}
  }
}

class _HlsCache {
  _HlsCache(this.output, this.count, this.fingerprint);

  final File output;
  final int count;
  final String fingerprint;
  Directory get directory => Directory('${output.path}.netcloud.hls');
  File get manifest => File('${directory.path}/manifest.json');

  File part(int index) =>
      File('${directory.path}/${index.toString().padLeft(6, '0')}.part');

  int get completedBytes {
    if (!directory.existsSync()) return 0;
    var total = 0;
    for (var index = 0; index < count; index++) {
      final file = part(index);
      if (file.existsSync()) total += file.lengthSync();
    }
    return total;
  }

  Future<bool> matches() async {
    if (!manifest.existsSync()) return false;
    try {
      final raw = jsonDecode(await manifest.readAsString());
      return raw is Map &&
          raw['version'] == 1 &&
          raw['count'] == count &&
          raw['fingerprint'] == fingerprint;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  Future<void> writeManifest() async {
    await directory.create(recursive: true);
    await manifest.writeAsString(
      jsonEncode({
        'version': 1,
        'count': count,
        'fingerprint': fingerprint,
      }),
      flush: true,
    );
  }

  Future<void> clear() async {
    if (!directory.existsSync()) return;
    await directory.delete(recursive: true);
  }
}
