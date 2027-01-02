import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/transfer_http.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/download_activity.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/downloads.dart'
    show RemoteIdentity;
import 'package:yuanying/modules/net_cloud/upstream/domain/downloads.dart'
    as wenxi_download;
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/platform/file_access.dart';

import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_hls_downloader.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_range_downloader.dart';

enum CloudDownloadStatus { waiting, downloading, paused, completed, failed }

class CloudDownloadProgress {
  const CloudDownloadProgress(
    this.received,
    this.total, {
    this.speed = 0,
    this.retries = 0,
  });
  final int received;
  final int total;
  final int speed;
  final int retries;
}

/// 网盘专用下载管理器。
///
/// 与源影媒体缓存分离，保存原始文件。持久层只保存 BrowseSession、文件和
/// 状态，不保存解析后的 URL、Cookie 或鉴权头；每次启动/重试都通过 Wenxi
/// Connector 重新取链。
class CloudDownloadManager extends ChangeNotifier {
  CloudDownloadManager._();
  static final CloudDownloadManager instance = CloudDownloadManager._();

  static const _tasksKey = 'cloudDownloadTasks';
  CloudDriveService? _service;
  final Map<String, CloudDownloadProgress> _progress = {};
  final Map<String, CancelToken> _cancels = {};
  final Map<String, DownloadSpec> _preparedSpecs = {};
  final Map<String, File> _deferredRemovals = {};
  final Set<String> _running = {};
  final TransferHttp _http = TransferHttp();
  late final CloudRangeDownloader _rangeDownloader = CloudRangeDownloader(
    _http,
  );
  late final CloudHlsDownloader _hlsDownloader = CloudHlsDownloader(_http);
  Timer? _notifyTimer;
  bool _disposed = false;

  Future<void> initialize(CloudDriveService service) async {
    if (_service != null) return;
    _service = service;
    final tasks = _rawTasks;
    var changed = false;
    for (final task in tasks) {
      if (task['status'] == CloudDownloadStatus.downloading.index) {
        task['status'] = CloudDownloadStatus.paused.index;
        changed = true;
      }
    }
    if (changed) {
      await service.store.change((draft) => draft[_tasksKey] = tasks);
    }
    _pump();
    _notifyBackgroundActivity();
  }

  List<Map<String, dynamic>> get tasks {
    final list = _rawTasks.map(Map<String, dynamic>.from).toList()
      ..sort(
        (a, b) => (b['createdAt'] as num? ?? 0).compareTo(
          a['createdAt'] as num? ?? 0,
        ),
      );
    return list;
  }

  List<Json> get _rawTasks =>
      _service?.store.data.list(_tasksKey) ?? const <Json>[];

  CloudDownloadStatus statusOf(Map<String, dynamic> task) =>
      CloudDownloadStatus.values[(task['status'] as num?)?.toInt() ?? 0];

  CloudDownloadProgress? progressOf(String id) => _progress[id];

  int get activeCount => _running.length;

  DownloadActivity get activity {
    final active = <wenxi_download.DownloadTask>[];
    for (final raw in _rawTasks) {
      final status = (raw['status'] as num?)?.toInt();
      if (status != CloudDownloadStatus.waiting.index &&
          status != CloudDownloadStatus.downloading.index) {
        continue;
      }
      final task = wenxiTask(raw['id'].toString());
      if (task != null && task.active) active.add(task);
    }
    return DownloadActivity.fromTasks(active);
  }

  /// 只持久化重新取链所需的来源信息，不把临时直链、鉴权头或清理令牌写盘。
  static DownloadSpec? resumableSpec(DownloadSpec spec) {
    if (spec.source == null) return null;
    return DownloadSpec(
      url: '',
      fileName: spec.fileName,
      relativePath: spec.relativePath,
      expectedSize: spec.expectedSize,
      source: spec.source,
      profile: spec.profile,
    );
  }

  void settingsChanged() {
    unawaited(_pump());
  }

  wenxi_download.DownloadTask? wenxiTask(String id) {
    final raw = _rawTasks.where((task) => task['id'] == id).firstOrNull;
    if (raw == null) return null;
    final spec = raw['spec'] is Map
        ? DownloadSpec.fromJson(asJson(raw['spec']))
        : DownloadSpec(
            url: '',
            fileName: asJson(raw['file']).str('displayName'),
          );
    final progress = _progress[id];
    final status = switch (statusOf(Map<String, dynamic>.from(raw))) {
      CloudDownloadStatus.waiting => wenxi_download.DownloadStatus.pending,
      CloudDownloadStatus.downloading => wenxi_download.DownloadStatus.running,
      CloudDownloadStatus.paused => wenxi_download.DownloadStatus.paused,
      CloudDownloadStatus.completed => wenxi_download.DownloadStatus.completed,
      CloudDownloadStatus.failed => wenxi_download.DownloadStatus.failed,
    };
    return wenxi_download.DownloadTask(
      id: id,
      spec: spec,
      createdAt: (raw['createdAt'] as num?)?.toInt() ?? 0,
      status: status,
      downloaded: progress?.received ?? 0,
      total:
          progress?.total ??
          (raw['file'] is Map
              ? asJson(raw['file']).integer('size')
              : spec.expectedSize),
      destination: raw['destination']?.toString(),
      savedPath: raw['savePath']?.toString(),
      error: raw['error']?.toString() ?? '',
    );
  }

  Future<void> resumeById(String id) async {
    final raw = _rawTasks.where((task) => task['id'] == id).firstOrNull;
    if (raw == null) throw const AppException('下载任务不存在');
    await resume(Map<String, dynamic>.from(raw));
  }

  Future<int> enqueue(BrowseSession session, List<CloudFile> selected) async {
    final service = _service;
    if (service == null) {
      throw StateError('CloudDownloadManager 尚未初始化');
    }
    final collected = await service.repository.collect(session, selected);
    if (collected.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final created = <Json>[];
    for (final (file, relativePath) in collected) {
      final id =
          'cloud_${now}_${file.id.hashCode.toUnsigned(32).toRadixString(16)}_${created.length}';
      created.add({
        'id': id,
        'session': session.toJson(),
        'file': file.toJson(),
        'relativePath': relativePath,
        'status': CloudDownloadStatus.waiting.index,
        'createdAt': now + created.length,
        'updatedAt': now,
        'savePath': '',
        'error': '',
      });
    }
    await service.store.change((draft) {
      draft[_tasksKey] = [
        ...draft
            .list(_tasksKey)
            .where(
              (old) => !created.any((item) => item['id'] == old['id']),
            ),
        ...created,
      ];
    });
    notifyListeners();
    unawaited(_pump());
    _notifyBackgroundActivity();
    return created.length;
  }

  Future<List<String>> enqueueSpecs(
    List<DownloadSpec> specs, {
    String? destination,
    int? connections,
  }) async {
    final service = _service;
    if (service == null) throw StateError('CloudDownloadManager 尚未初始化');
    final now = DateTime.now().millisecondsSinceEpoch;
    final created = <Json>[];
    final ids = <String>[];
    for (final spec in specs) {
      final id =
          'cloud_${now}_${ids.length}_${spec.fileName.hashCode.toUnsigned(32).toRadixString(16)}';
      ids.add(id);
      _preparedSpecs[id] = spec;
      final resumable = resumableSpec(spec);
      created.add({
        'id': id,
        'prepared': true,
        if (resumable != null) 'spec': resumable.toJson(),
        'file': {
          'name': spec.fileName,
          'displayName': spec.fileName,
          'size': spec.expectedSize,
        },
        'relativePath': spec.relativePath,
        'destination': destination ?? '',
        'connections': connections ?? 1,
        'status': CloudDownloadStatus.waiting.index,
        'createdAt': now + ids.length,
        'updatedAt': now,
        'savePath': '',
        'error': '',
      });
    }
    await service.store.change((draft) {
      draft[_tasksKey] = [...draft.list(_tasksKey), ...created];
    });
    notifyListeners();
    unawaited(_pump());
    _notifyBackgroundActivity();
    return ids;
  }

  Future<void> pause(Map<String, dynamic> task) async {
    final id = task['id']?.toString() ?? '';
    _cancels[id]?.cancel('用户暂停');
    await _setStatus(id, CloudDownloadStatus.paused);
  }

  Future<void> resume(Map<String, dynamic> task) async {
    await _setStatus(task['id'].toString(), CloudDownloadStatus.waiting);
    unawaited(_pump());
  }

  Future<void> retry(Map<String, dynamic> task) => resume(task);

  Future<void> remove(
    Map<String, dynamic> task, {
    bool deleteFile = true,
  }) async {
    final id = task['id']?.toString() ?? '';
    _cancels[id]?.cancel('任务已删除');
    if (deleteFile) {
      final path = task['savePath']?.toString() ?? '';
      if (path.isNotEmpty) {
        try {
          final root = await _downloadRoot(
            task['destination']?.toString() ?? '',
          );
          if (p.isWithin(root.path, path)) {
            final file = File(path);
            if (_running.contains(id)) {
              _deferredRemovals[id] = file;
            } else {
              await _deleteArtifacts(file);
            }
          }
        } catch (_) {}
      }
    }
    await _service?.store.change((draft) {
      draft[_tasksKey] = draft
          .list(_tasksKey)
          .where((item) => item['id'] != id)
          .toList();
    });
    _progress.remove(id);
    _preparedSpecs.remove(id);
    notifyListeners();
    unawaited(_pump());
    _notifyBackgroundActivity();
  }

  Future<void> _setStatus(
    String id,
    CloudDownloadStatus status, {
    String? savePath,
    String? error,
  }) async {
    await _service?.store.change((draft) {
      final tasks = draft.list(_tasksKey);
      for (final task in tasks) {
        if (task['id'] != id) continue;
        task['status'] = status.index;
        task['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
        if (savePath != null) task['savePath'] = savePath;
        if (error != null) task['error'] = error;
      }
      draft[_tasksKey] = tasks;
    });
    notifyListeners();
    _notifyBackgroundActivity();
  }

  Future<void> _saveIdentity(String id, RemoteIdentity identity) async {
    await _service?.store.change((draft) {
      final tasks = draft.list(_tasksKey);
      for (final task in tasks) {
        if (task['id'] == id) task['identity'] = identity.toJson();
      }
      draft[_tasksKey] = tasks;
    });
  }

  void _notifyBackgroundActivity() {
    final foreground = _service?.app.foreground;
    if (foreground == null) return;
    unawaited(
      foreground().catchError((Object error, StackTrace stack) {
        // 保活服务失败不应该把已经开始的本地下载改写成文件错误；Android
        // 侧错误会在下一次队列变化重新触发。
      }),
    );
  }

  Future<void> _pump() async {
    final service = _service;
    if (service == null) return;
    final limit = service.app.settings.concurrent.clamp(1, 32);
    while (_running.length < limit) {
      Json? next;
      for (final task in _rawTasks) {
        if ((task['status'] as num?)?.toInt() ==
                CloudDownloadStatus.waiting.index &&
            !_running.contains(task['id'])) {
          next = task;
          break;
        }
      }
      if (next == null) return;
      final id = next['id'].toString();
      _running.add(id);
      unawaited(
        _run(Map<String, dynamic>.from(next)).whenComplete(() {
          _running.remove(id);
          _cancels.remove(id);
          final removed = _deferredRemovals.remove(id);
          if (removed != null) unawaited(_deleteArtifacts(removed));
          unawaited(_pump());
        }),
      );
    }
  }

  Future<void> _run(Map<String, dynamic> task) async {
    final service = _service!;
    final id = task['id'].toString();
    final cancel = CancelToken();
    _cancels[id] = cancel;
    DownloadSpec? spec;
    IOSink? sink;
    var retries = 0;
    try {
      await _setStatus(id, CloudDownloadStatus.downloading, error: '');
      final file = CloudFile.fromJson(asJson(task['file']));
      spec = await _loadSpec(service, task, file);
      if (spec.url.isEmpty) throw const AppException('网盘未返回有效下载地址');
      final root = await _downloadRoot(
        task['destination']?.toString() ?? '',
      );
      final relative = task['relativePath']?.toString() ?? '';
      final directory = Directory(
        p.joinAll([
          root.path,
          ...relative
              .split('/')
              .where((s) => s.isNotEmpty && s != '.' && s != '..')
              .map(safeFileName),
        ]),
      );
      await directory.create(recursive: true);
      final savedPath = task['savePath']?.toString() ?? '';
      var path = savedPath.isNotEmpty && p.isWithin(root.path, savedPath)
          ? savedPath
          : '';
      if (path.isEmpty) {
        final baseName = safeFileName(file.displayName);
        path = p.join(directory.path, baseName);
        if (File(path).existsSync()) {
          final ext = p.extension(baseName);
          final stem = p.basenameWithoutExtension(baseName);
          final suffix = id.substring(id.length - 6);
          path = p.join(directory.path, '${stem}_$suffix$ext');
        }
      }
      await _setStatus(
        id,
        CloudDownloadStatus.downloading,
        savePath: path,
      );
      final out = File(path);
      final maxRetries = service.app.settings.retries.clamp(0, 64);
      RemoteIdentity? identity;
      final savedIdentity = task['identity'];
      if (savedIdentity is Map) {
        try {
          identity = RemoteIdentity.fromJson(asJson(savedIdentity));
        } catch (_) {
          identity = null;
        }
      }
      var refreshed = 0;
      while (true) {
        if (cancel.isCancelled) break;
        try {
          final currentSpec = spec!;
          final probe = await _http.probeDownload(currentSpec);
          if (identity == null || !identity.canResume(probe.identity)) {
            if (out.existsSync()) await out.delete();
            await CloudRangeDownloader.clearFiles(out);
            identity = probe.identity;
            await _saveIdentity(id, identity);
          }
          if (probe.hls) {
            await _hlsDownloader.download(
              spec: currentSpec,
              output: out,
              version: identity.ifRange,
              cancel: cancel,
              onProgress: (received, speed) {
                _progress[id] = CloudDownloadProgress(
                  received,
                  0,
                  speed: speed,
                  retries: retries,
                );
                _scheduleNotify();
              },
            );
            if (cancel.isCancelled) break;
            final finished = out.lengthSync();
            _progress[id] = CloudDownloadProgress(
              finished,
              finished,
              retries: retries,
            );
            await _finishCompleted(service, id, path, currentSpec);
            return;
          }
          final existing = out.existsSync() ? out.lengthSync() : 0;
          final expected = probe.identity.total > 0
              ? probe.identity.total
              : file.size;
          if (expected > 0 && existing == expected) {
            await CloudRangeDownloader.clearFiles(out);
            _progress[id] = CloudDownloadProgress(existing, expected);
            await _finishCompleted(service, id, path, currentSpec);
            return;
          }
          final requestedConnections =
              (task['connections'] as num?)?.toInt() ?? 1;
          if (probe.rangeSupported &&
              requestedConnections > 1 &&
              expected > 0) {
            final result = await _rangeDownloader.download(
              spec: currentSpec,
              output: out,
              identity: probe.identity,
              requestedConnections: requestedConnections,
              cancel: cancel,
              onProgress: (received, speed) {
                _progress[id] = CloudDownloadProgress(
                  received,
                  expected,
                  speed: speed,
                  retries: retries,
                );
                _scheduleNotify();
              },
            );
            if (result == CloudRangeResult.completed) {
              _progress[id] = CloudDownloadProgress(
                expected,
                expected,
                retries: retries,
              );
              await _finishCompleted(service, id, path, currentSpec);
              return;
            }
            if (cancel.isCancelled) break;
          }
          final canResume = probe.rangeSupported && existing > 0;
          final resumeOffset =
              canResume && (expected <= 0 || existing < expected)
              ? existing
              : 0;
          if (resumeOffset == 0 && out.existsSync()) await out.delete();
          final response = await _http.streamDownload(
            DownloadSpec(
              url: currentSpec.url,
              headers: currentSpec.headers,
              fileName: currentSpec.fileName,
              relativePath: currentSpec.relativePath,
              expectedSize: currentSpec.expectedSize,
              source: currentSpec.source,
              profile: currentSpec.profile,
              networkPolicy: currentSpec.networkPolicy,
              cleanup: currentSpec.cleanup,
            ),
            cancel: cancel,
            rangeStart: resumeOffset > 0 ? resumeOffset : null,
            rangeEnd: resumeOffset > 0
                ? (expected > 0 ? expected - 1 : null)
                : null,
            ifRange: resumeOffset > 0 ? identity.ifRange : null,
          );
          final code = response.statusCode ?? 0;
          final body = response.data!;
          if (code != 200 && code != 206) {
            await body.stream.listen(null).cancel();
            throw DownloadHttpException.response(response);
          }
          final resumed = resumeOffset > 0 && code == 206;
          if (resumed &&
              (contentRangeStart(response.headers.value('content-range')) !=
                      resumeOffset ||
                  (expected > 0 &&
                      contentRangeTotal(
                            response.headers.value('content-range'),
                          ) !=
                          expected))) {
            await body.stream.listen(null).cancel();
            throw const DownloadNetworkException('invalidRange');
          }
          if (!resumed && out.existsSync()) await out.delete();
          final sinked = out.openWrite(
            mode: resumed ? FileMode.append : FileMode.write,
          );
          sink = sinked;
          var received = resumed ? resumeOffset : 0;
          final rangeTotal = contentRangeTotal(
            response.headers.value('content-range'),
          );
          final total = rangeTotal > 0
              ? rangeTotal
              : body.contentLength > 0
              ? received + body.contentLength
              : expected;
          final speedClock = Stopwatch()..start();
          var sampledAt = 0;
          var sampledBytes = 0;
          var speed = 0;
          _progress[id] = CloudDownloadProgress(
            received,
            total,
            retries: retries,
          );
          await for (final chunk in body.stream) {
            if (cancel.isCancelled) break;
            sink.add(chunk);
            received += chunk.length;
            sampledBytes += chunk.length;
            final elapsed = speedClock.elapsedMilliseconds;
            if (elapsed - sampledAt >= 500) {
              speed = sampledBytes * 1000 ~/ (elapsed - sampledAt);
              sampledBytes = 0;
              sampledAt = elapsed;
            }
            _progress[id] = CloudDownloadProgress(
              received,
              total,
              speed: speed,
              retries: retries,
            );
            _scheduleNotify();
          }
          final currentSink = sink;
          try {
            await currentSink.flush();
          } catch (_) {
            await _closeSinkQuietly(currentSink);
            sink = null;
            rethrow;
          }
          await currentSink.close();
          sink = null;
          if (cancel.isCancelled) break;
          final actual = out.lengthSync();
          final required = total > 0 ? total : expected;
          if (required > 0 && actual != required) {
            throw const DownloadNetworkException('truncated');
          }
          _progress[id] = CloudDownloadProgress(
            actual,
            required,
            retries: retries,
          );
          await _finishCompleted(service, id, path, currentSpec);
          return;
        } catch (error) {
          await _closeSinkQuietly(sink);
          sink = null;
          if (cancel.isCancelled ||
              (error is DioException && CancelToken.isCancel(error))) {
            break;
          }
          final mayRefresh =
              error is DownloadHttpException &&
              error.mayRefresh &&
              refreshed < 2;
          if (mayRefresh) {
            final previous = spec!;
            await _releaseSafely(service, previous);
            spec = await _refreshSpec(service, previous);
            refreshed++;
            if (out.existsSync()) await out.delete();
          } else if (!retryableDownloadError(error) || retries >= maxRetries) {
            rethrow;
          }
          if (error is DownloadNetworkException &&
              error.kind == 'invalidRange' &&
              out.existsSync()) {
            // 不能拿服务器不认可的偏移反复续传；下一次从探测结果重新开始。
            await out.delete();
          }
          retries++;
          final current = _progress[id];
          _progress[id] = CloudDownloadProgress(
            current?.received ?? 0,
            current?.total ?? file.size,
            retries: retries,
          );
          await _setStatus(
            id,
            CloudDownloadStatus.downloading,
            error: '网络波动，正在自动重试（$retries/$maxRetries）',
          );
          if (!await _waitRetry(
            cancel,
            downloadRetryDelay(retries - 1, error),
          )) {
            break;
          }
        }
      }
      if (spec != null) await _releaseSafely(service, spec);
    } catch (error) {
      await _closeSinkQuietly(sink);
      sink = null;
      final message = error is AppException ? error.message : '下载失败，请重试';
      await _setStatus(
        id,
        CloudDownloadStatus.failed,
        error: retries > 0 ? '$message（已自动重试 $retries 次）' : message,
      );
      if (spec != null) await _releaseSafely(service, spec);
    } finally {
      _cancels.remove(id);
      if (spec?.source != null) _preparedSpecs.remove(id);
    }
  }

  Future<DownloadSpec> _loadSpec(
    CloudDriveService service,
    Map<String, dynamic> task,
    CloudFile file,
  ) async {
    final prepared = _preparedSpecs[task['id'].toString()];
    if (prepared != null) {
      if (!shouldRefreshPrepared(prepared)) return prepared;
      // 网盘列表入队的是待解析计划，首次执行必须与重试走同一条取链路径。
      _preparedSpecs.remove(task['id'].toString());
      return service.repository.refresh(prepared);
    }
    final rawSpec = task['spec'];
    if (rawSpec is Map) {
      return service.repository.refresh(DownloadSpec.fromJson(asJson(rawSpec)));
    }
    final rawSession = task['session'];
    if (rawSession is! Map) {
      throw const AppException('下载任务已失效，请重新添加');
    }
    return service.repository.prepare(
      BrowseSession.fromJson(asJson(rawSession)),
      file,
    );
  }

  @visibleForTesting
  static bool shouldRefreshPrepared(DownloadSpec spec) => spec.needsPreparation;

  Future<DownloadSpec> _refreshSpec(
    CloudDriveService service,
    DownloadSpec spec,
  ) {
    final source = spec.source;
    if (source != null) {
      return service.repository.refresh(
        DownloadSpec(
          url: '',
          fileName: spec.fileName,
          relativePath: spec.relativePath,
          expectedSize: spec.expectedSize,
          source: source,
          profile: spec.profile,
        ),
      );
    }
    return Future.error(const AppException('下载地址已失效，请重新添加下载任务'));
  }

  Future<void> _finishCompleted(
    CloudDriveService service,
    String id,
    String path,
    DownloadSpec spec,
  ) async {
    // 清理临时远端文件失败不能覆盖已经成功落盘的状态。
    await _releaseSafely(service, spec);
    await _setStatus(
      id,
      CloudDownloadStatus.completed,
      savePath: path,
      error: '',
    );
  }

  Future<void> _deleteArtifacts(File file) async {
    try {
      if (file.existsSync()) await file.delete();
      await CloudRangeDownloader.clearFiles(file);
      await CloudHlsDownloader.clearFiles(file);
    } catch (_) {
      // 文件被其他程序占用时仍允许移除记录；下次创建同名任务会换用独立路径。
    }
  }

  Future<void> _releaseSafely(
    CloudDriveService service,
    DownloadSpec spec,
  ) async {
    try {
      await _release(service, spec);
    } catch (_) {
      // CleanupOutbox 已持久记录，下一次启动或清理会继续处理。
    }
  }

  Future<bool> _waitRetry(CancelToken cancel, Duration delay) async {
    final end = DateTime.now().add(delay);
    while (!cancel.isCancelled && DateTime.now().isBefore(end)) {
      final left = end.difference(DateTime.now());
      await Future<void>.delayed(
        left > const Duration(milliseconds: 200)
            ? const Duration(milliseconds: 200)
            : left,
      );
    }
    return !cancel.isCancelled;
  }

  @visibleForTesting
  static int contentRangeTotal(String? value) {
    if (value == null) return 0;
    final match = RegExp(r'/(\d+)$').firstMatch(value.trim());
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  @visibleForTesting
  static int contentRangeStart(String? value) {
    if (value == null) return -1;
    final match = RegExp(
      r'^bytes\s+(\d+)-\d+/',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return int.tryParse(match?.group(1) ?? '') ?? -1;
  }

  Future<void> _closeSinkQuietly(IOSink? value) async {
    if (value == null) return;
    try {
      await value.close();
    } catch (_) {}
  }

  void _scheduleNotify() {
    if (_disposed || _notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 250), () {
      _notifyTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  Future<Directory> _downloadRoot([String destination = '']) async {
    Directory root;
    if (destination.trim().isNotEmpty) {
      if (!p.isAbsolute(destination)) {
        throw const AppException('下载目录无效，请重新选择');
      }
      root = Directory(destination);
    } else {
      final downloads = await getDownloadsDirectory();
      root = Directory(
        p.join(
          downloads?.path ?? (await getApplicationSupportDirectory()).path,
          'YuanYingCloudDownloads',
        ),
      );
    }
    if (!root.existsSync()) await root.create(recursive: true);
    return root;
  }

  /// 打开下载管理顶栏“下载目录”入口时使用。
  Future<String> downloadDirectory([String destination = '']) async =>
      (await _downloadRoot(destination)).path;

  Future<void> _release(
    CloudDriveService service,
    DownloadSpec spec,
  ) async {
    await service.cleanups.release(spec.cleanup);
    await service.cleanups.ready(spec.cleanup);
    await service.cleanups.drain();
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyTimer?.cancel();
    _notifyTimer = null;
    super.dispose();
  }
}
