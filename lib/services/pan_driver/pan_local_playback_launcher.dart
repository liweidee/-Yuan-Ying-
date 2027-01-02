import 'dart:convert';

import 'package:get/get.dart';

import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/pan_drive/views/pan_share_browser_page.dart';
import 'package:yuanying/services/pan_driver/pan_link_parser.dart';
import 'package:yuanying/services/pan_driver/pan_playback_session.dart';
import 'package:yuanying/services/pan_driver/pan_share_playback_catalog.dart';
import 'package:yuanying/services/pan_driver/pan_share_resolver.dart';
import 'package:yuanying/services/pan_driver/pan_share_video_catalog.dart';
import 'package:yuanying/t4/models/video_detail.dart';

abstract final class PanLocalPlaybackLauncher {
  static Future<void> launch(
    PanCloudLink link, {
    PanShareResolver? resolver,
  }) async {
    final shareResolver = resolver ?? PanShareResolver();
    final entry = await shareResolver.resolve(
      provider: link.provider,
      url: link.url,
      password: link.password,
    );
    final files = entry.files
        .where((file) => file['isDirectory'] != true)
        .toList();
    if (entry.files.length == 1 && files.length == 1) {
      await _playSingleFile(shareResolver, entry, files.single);
      return;
    }

    final catalog = await PanShareVideoCatalogBuilder(
      shareResolver.list,
    ).collect(entry);
    if (catalog.canBuildPlaylist) {
      await _playCatalog(link, shareResolver, entry, catalog);
      return;
    }

    final selected = await Get.to<PanSharePreparedPlayback>(
      () => PanShareBrowserPage(
        resolver: shareResolver,
        entry: entry,
        catalog: catalog,
      ),
    );
    if (selected == null) return;
    await _openPreparedSingleFile(selected.file, selected.session);
  }

  static Future<void> _playCatalog(
    PanCloudLink link,
    PanShareResolver resolver,
    PanShareEntry entry,
    PanShareVideoCatalog catalog,
  ) async {
    final playback = PanSharePlaybackCatalog(
      resolver: resolver,
      entry: entry,
      videos: catalog.videos,
    );
    final first = catalog.videos.first;
    final session = await playback.prepareInitial(first.key);
    final detail = buildPlaylistDetail(link, entry, catalog);

    try {
      await Get.toNamed(
        AppPages.detail,
        arguments: {
          'isPush': true,
          'isDirectPushMode': true,
          'videoDetail': detail,
          'directUrl': session.media.url,
          'directTitle': first.displayName,
          'headers': session.media.headers,
          'directInitialSourceIndex': 0,
          'directInitialEpisodeIndex': 0,
          'directEpisodeResolver': playback.resolveEpisode,
          'directPlaybackRelease': playback.release,
          'sourceName': '网盘',
          'directPlaySourceName': '网盘',
          '_controllerTag': 'pan_${DateTime.now().microsecondsSinceEpoch}',
        },
        preventDuplicates: false,
      );
    } finally {
      await playback.release();
    }
  }

  static Future<void> _playSingleFile(
    PanShareResolver resolver,
    PanShareEntry entry,
    Map<String, dynamic> selected,
  ) async {
    final session = await resolver.preparePlayback(entry, selected);
    await _openPreparedSingleFile(selected, session);
  }

  static Future<void> _openPreparedSingleFile(
    Map<String, dynamic> selected,
    PanPlaybackSession session,
  ) async {
    var firstResolve = true;
    Future<Map<String, dynamic>> resolveEpisode(String _) async {
      final media = firstResolve && session.media.url.isNotEmpty
          ? session.media
          : await session.refresh();
      firstResolve = false;
      return {
        'url': media.url,
        'headers': media.headers,
      };
    }

    try {
      await Get.toNamed(
        AppPages.detail,
        arguments: {
          'isPush': true,
          'isDirectPushMode': true,
          'directUrl': session.media.url,
          'directTitle':
              selected['name']?.toString() ?? session.media.fileName ?? '网盘播放',
          'headers': session.media.headers,
          'directEpisodeResolver': resolveEpisode,
          'directPlaybackRelease': session.release,
          'sourceName': '网盘',
          'directPlaySourceName': '网盘',
          '_controllerTag': 'pan_${DateTime.now().microsecondsSinceEpoch}',
        },
        preventDuplicates: false,
      );
    } finally {
      // VideoController 正常关闭时已经释放；此处是导航创建失败或立即返回的兜底。
      await session.release();
    }
  }

  static String _shareTitle(PanShareEntry entry, PanCloudLink link) {
    for (final key in const ['title', 'name', 'shareName']) {
      final value = entry.share[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return link.provider.isEmpty ? '网盘分享' : '${link.provider}分享';
  }

  static VideoDetail buildPlaylistDetail(
    PanCloudLink link,
    PanShareEntry entry,
    PanShareVideoCatalog catalog,
  ) => VideoDetail(
    vodId: _playlistId(entry, link),
    vodName: _shareTitle(entry, link),
    vodPic: entry.share['cover']?.toString() ?? '',
    vodContent: '来自网盘分享播放',
    vodRemarks: '${catalog.videos.length} 个视频',
    typeName: '网盘',
    playSources: [
      PlaySource(
        name: '本地网盘',
        episodes: [
          for (final video in catalog.videos)
            Episode(name: video.displayName, url: video.key),
        ],
      ),
    ],
  );

  static String _playlistId(PanShareEntry entry, PanCloudLink link) {
    final identity =
        entry.share['shareId']?.toString() ??
        entry.share['id']?.toString() ??
        entry.share['url']?.toString() ??
        link.url;
    final encoded = base64Url
        .encode(utf8.encode('${entry.provider}:$identity'))
        .replaceAll('=', '');
    return 'pan_${encoded.length > 80 ? encoded.substring(0, 80) : encoded}';
  }
}
