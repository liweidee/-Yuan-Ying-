import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/file_types.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';

import 'package:yuanying/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/music/models/direct_music_playlist.dart';
import 'package:yuanying/modules/music/services/direct_music_playback.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';

/// 网盘文件到源影通用媒体能力的唯一分发入口。
abstract final class CloudMediaOpen {
  static Future<void> open(
    BrowseSession session,
    CloudFile file, {
    List<CloudFile> siblings = const [],
  }) async {
    final kind = fileKind(file.name);
    switch (kind) {
      case FileKind.video:
        await _openVideo(session, file);
      case FileKind.audio:
        await _openAudio(session, file, siblings);
      case FileKind.image:
        await _openImage(session, file);
      default:
        SmartDialog.showToast('暂不支持预览此类型文件，可下载后查看');
    }
  }

  static Future<void> _openVideo(
    BrowseSession session,
    CloudFile file,
  ) async {
    final service = CloudDriveService.instance;
    var current = await service.repository.preparePlayback(session, file);
    if (current.url.isEmpty) {
      await _release(current);
      throw const AppException('网盘没有返回可用播放地址');
    }
    var released = false;
    var refreshing = Future<void>.value();
    var firstResolve = true;
    Future<DownloadSpec> refreshIfNeeded() async {
      if (firstResolve) {
        firstResolve = false;
        return current;
      }
      final previous = current;
      final next = await service.repository.preparePlayback(session, file);
      if (next.url.isEmpty) {
        await _release(next);
        return previous;
      }
      current = next;
      await _release(previous);
      return next;
    }

    Future<void> release() async {
      if (released) return;
      released = true;
      await _release(current);
    }

    try {
      await Get.toNamed(
        AppPages.detail,
        arguments: {
          'isPush': true,
          'isDirectPushMode': true,
          'directUrl': current.url,
          'directTitle': file.displayName,
          'headers': current.headers,
          'directEpisodeResolver': (String _) => (() async {
            await refreshing;
            final pending = refreshIfNeeded();
            refreshing = pending.then<void>((_) {});
            final resolved = await pending;
            return {
              'url': resolved.url,
              'headers': resolved.headers,
            };
          })(),
          'directPlaybackRelease': release,
          'directSupportsFavorite': true,
          'directSupportsHistory': false,
          'sourceName': '网盘',
          'directPlaySourceName': '网盘',
          'vodContent': '来自网盘播放',
          '_controllerTag': 'cloud_${DateTime.now().microsecondsSinceEpoch}',
        },
        preventDuplicates: false,
      );
    } finally {
      await release();
    }
  }

  static Future<void> _openAudio(
    BrowseSession session,
    CloudFile file,
    List<CloudFile> siblings,
  ) async {
    final audioFiles = siblings
        .where(
          (item) => !item.isDirectory && fileKind(item.name) == FileKind.audio,
        )
        .toList();
    if (audioFiles.isEmpty || !audioFiles.any((item) => item.id == file.id)) {
      audioFiles
        ..clear()
        ..add(file);
    }
    final initialIndex = audioFiles.indexWhere((item) => item.id == file.id);
    final service = CloudDriveService.instance;
    final byId = {for (final item in audioFiles) item.id: item};
    DownloadSpec? activeSpec;
    Future<void> releaseActive() async {
      final previous = activeSpec;
      activeSpec = null;
      if (previous != null) await _release(previous);
    }

    final playlist = DirectMusicPlaylist(
      tracks: [
        for (final item in audioFiles)
          DirectMusicTrack(
            title: item.displayName,
            url: item.id,
            sourceId: item.id,
          ),
      ],
      title: audioFiles.length == 1 ? file.displayName : session.title,
      cover: '',
      sourceName: '网盘',
      vodId: 'cloud_audio_${session.platform.key}_${file.id}',
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
      resolver: (sourceId) async {
        final target = byId[sourceId];
        if (target == null) return null;
        await releaseActive();
        final spec = await service.repository.prepare(session, target);
        activeSpec = spec;
        return {'url': spec.url, 'headers': spec.headers};
      },
      supportsFavorite: false,
      supportsHistory: false,
      onClose: releaseActive,
    );
    DirectMusicPlayback.start(playlist);
  }

  static Future<void> _openImage(
    BrowseSession session,
    CloudFile file,
  ) async {
    final service = CloudDriveService.instance;
    final spec = await service.repository.prepare(session, file);
    if (spec.url.isEmpty) {
      await _release(spec);
      throw const AppException('网盘没有返回可用图片地址');
    }
    try {
      await Get.to<void>(
        () => GalleryViewer(
          quality: 100,
          sources: [
            SourceModel(url: spec.url, headers: spec.headers),
          ],
          initIndex: 0,
        ),
        routeName: '/cloud_image_viewer',
      );
    } finally {
      await _release(spec);
    }
  }

  static Future<void> _release(DownloadSpec spec) async {
    final cleanups = CloudDriveService.instance.cleanups;
    await cleanups.release(spec.cleanup);
    await cleanups.ready(spec.cleanup);
    await cleanups.drain();
  }
}
