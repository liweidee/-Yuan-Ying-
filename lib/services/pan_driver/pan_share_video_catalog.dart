import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/services/pan_driver/pan_share_resolver.dart';

const int panShareMaxDepth = 4;
const int panShareMaxVideos = 500;
const int panShareMaxRawEntries = 2000;

enum PanShareCatalogFallback {
  depthLimit,
  videoLimit,
  rawEntryLimit,
  readFailed,
  noVideo,
}

class PanShareVideo {
  const PanShareVideo({
    required this.key,
    required this.file,
    required this.displayName,
  });

  final String key;
  final Map<String, dynamic> file;
  final String displayName;
}

class PanShareVideoCatalog {
  PanShareVideoCatalog({
    required this.videos,
    required this.scannedDirectories,
    required this.rawEntries,
    this.fallback,
    this.errorMessage = '',
  });

  final List<PanShareVideo> videos;
  final int scannedDirectories;
  final int rawEntries;
  final PanShareCatalogFallback? fallback;
  final String errorMessage;

  bool get isComplete => fallback == null;
  bool get canBuildPlaylist => isComplete && videos.isNotEmpty;
  int get depthLimit => panShareMaxDepth;
  int get videoLimit => panShareMaxVideos;
  int get rawEntryLimit => panShareMaxRawEntries;
}

typedef PanShareDirectoryLister =
    Future<List<Map<String, dynamic>>> Function(
      PanShareEntry entry,
      String parentId,
    );

/// 将分享目录整理成不重复的视频清单。
///
/// 不设置总耗时限制，也不弹出额外确认；达到数量或目录深度上限时返回
/// 不完整目录，由兜底页面手动继续浏览。
class PanShareVideoCatalogBuilder {
  PanShareVideoCatalogBuilder(this._list);

  final PanShareDirectoryLister _list;

  Future<PanShareVideoCatalog> collect(PanShareEntry entry) async {
    final rootId = entry.share['rootId']?.toString() ?? '';
    final visitedDirectories = <String>{if (rootId.isNotEmpty) rootId};
    final videos = <PanShareVideo>[];
    final videoKeys = <String>{};
    final queue = <_DirectoryTask>[];
    var rawEntries = entry.files.length;
    var scannedDirectories = 1;

    PanShareVideoCatalog fallback(PanShareCatalogFallback reason) =>
        PanShareVideoCatalog(
          videos: List.unmodifiable(videos),
          scannedDirectories: scannedDirectories,
          rawEntries: rawEntries,
          fallback: reason,
        );

    if (rawEntries > panShareMaxRawEntries) {
      return fallback(PanShareCatalogFallback.rawEntryLimit);
    }

    String? addFile(
      Map<String, dynamic> file,
      List<String> parentPath,
    ) {
      if (!isPanShareVideoFile(file['name']?.toString() ?? '')) return null;
      final name = file['name']?.toString() ?? '未命名视频';
      final relative = [...parentPath, name].join(' / ');
      final id = _fileId(file);
      final key = id.isNotEmpty ? id : relative;
      if (!videoKeys.add(key)) return null;
      if (videos.length >= panShareMaxVideos) {
        return 'videoLimit';
      }
      videos.add(
        PanShareVideo(
          key: key,
          file: Map<String, dynamic>.from(file),
          displayName: relative,
        ),
      );
      return null;
    }

    bool enqueueDirectory(
      Map<String, dynamic> file,
      List<String> parentPath,
      int parentDepth,
    ) {
      final id = _fileId(file);
      if (id.isEmpty) return false;
      final depth = parentDepth + 1;
      if (depth > panShareMaxDepth) return true;
      if (!visitedDirectories.add(id)) return false;
      final name = file['name']?.toString() ?? '未命名文件夹';
      queue.add(
        _DirectoryTask(
          id: id,
          path: [...parentPath, name],
          depth: depth,
        ),
      );
      return false;
    }

    for (final file in entry.files) {
      if (file['isDirectory'] == true) {
        if (enqueueDirectory(file, const [], 0)) {
          return fallback(PanShareCatalogFallback.depthLimit);
        }
      } else {
        final failure = addFile(file, const []);
        if (failure != null) {
          return fallback(PanShareCatalogFallback.videoLimit);
        }
      }
    }

    while (queue.isNotEmpty) {
      final task = queue.removeAt(0);
      List<Map<String, dynamic>> files;
      try {
        files = await _list(entry, task.id);
      } on PanDriverException catch (error) {
        if (error.code == 'login_required' || error.code == 'account_changed') {
          rethrow;
        }
        return PanShareVideoCatalog(
          videos: List.unmodifiable(videos),
          scannedDirectories: scannedDirectories,
          rawEntries: rawEntries,
          fallback: PanShareCatalogFallback.readFailed,
          errorMessage: error.message,
        );
      } catch (_) {
        return PanShareVideoCatalog(
          videos: List.unmodifiable(videos),
          scannedDirectories: scannedDirectories,
          rawEntries: rawEntries,
          fallback: PanShareCatalogFallback.readFailed,
          errorMessage: '部分目录暂时无法读取',
        );
      }
      scannedDirectories++;
      rawEntries += files.length;
      if (rawEntries > panShareMaxRawEntries) {
        return fallback(PanShareCatalogFallback.rawEntryLimit);
      }
      for (final file in files) {
        if (file['isDirectory'] == true) {
          if (enqueueDirectory(file, task.path, task.depth)) {
            return fallback(PanShareCatalogFallback.depthLimit);
          }
        } else {
          final failure = addFile(file, task.path);
          if (failure != null) {
            return fallback(PanShareCatalogFallback.videoLimit);
          }
        }
      }
    }

    videos.sort((left, right) {
      final compared = comparePanShareNames(
        left.displayName,
        right.displayName,
      );
      return compared != 0
          ? compared
          : left.displayName.compareTo(right.displayName);
    });
    return PanShareVideoCatalog(
      videos: List.unmodifiable(videos),
      scannedDirectories: scannedDirectories,
      rawEntries: rawEntries,
      fallback: videos.isEmpty ? PanShareCatalogFallback.noVideo : null,
    );
  }
}

class _DirectoryTask {
  const _DirectoryTask({
    required this.id,
    required this.path,
    required this.depth,
  });

  final String id;
  final List<String> path;
  final int depth;
}

const Set<String> _videoExtensions = {
  'mp4',
  'mkv',
  'avi',
  'mov',
  'wmv',
  'flv',
  'webm',
  'm4v',
  'ts',
  'm2ts',
  'mpg',
  'mpeg',
  'rmvb',
  'rm',
  '3gp',
  'm3u8',
  'vob',
  'ogv',
};

bool isPanShareVideoFile(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return false;
  return _videoExtensions.contains(name.substring(dot + 1).toLowerCase());
}

String _fileId(Map<String, dynamic> file) =>
    file['id']?.toString() ?? file['fid']?.toString() ?? '';

int comparePanShareNames(String left, String right) {
  final a = left.toLowerCase();
  final b = right.toLowerCase();
  final aParts = RegExp(
    r'\d+|\D+',
  ).allMatches(a).map((m) => m.group(0)!).toList();
  final bParts = RegExp(
    r'\d+|\D+',
  ).allMatches(b).map((m) => m.group(0)!).toList();
  final length = aParts.length < bParts.length ? aParts.length : bParts.length;
  for (var index = 0; index < length; index++) {
    final x = aParts[index];
    final y = bParts[index];
    final xNumber = int.tryParse(x);
    final yNumber = int.tryParse(y);
    final compared = xNumber != null && yNumber != null
        ? xNumber.compareTo(yNumber)
        : x.compareTo(y);
    if (compared != 0) return compared;
  }
  final lengthCompared = aParts.length.compareTo(bParts.length);
  return lengthCompared != 0 ? lengthCompared : a.compareTo(b);
}
