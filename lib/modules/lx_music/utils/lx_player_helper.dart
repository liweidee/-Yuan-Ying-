import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/t4/models/play_url.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/lx_music/models/lx_music_model.dart';
import 'package:yuanying/modules/lx_music/services/lx_lyric_api_service.dart';
import 'package:yuanying/modules/lx_music/services/lx_music_url_service.dart';
import 'package:yuanying/modules/lx_music/storage/lx_settings_storage.dart';
import 'package:yuanying/modules/lx_music/storage/lx_storage.dart';
import 'package:yuanying/modules/lx_music/utils/lx_episode_converter.dart';
import 'package:yuanying/modules/lx_music/utils/lx_logger.dart';

/// 洛雪播放助手
class LxPlayerHelper {
  LxPlayerHelper._();

  /// 当前正在播放的洛雪歌曲（供 PlayerCard 等 UI 读取）
  static LxMusic? currentLxMusic;
  static _LxQueueContext? _activeQueue;

  static Episode episodeFor(LxMusic music) =>
      LxEpisodeConverter.toEpisode(music);

  static bool canEnqueueIntoCurrentQueue(MusicPlayerController controller) {
    final queue = _activeQueue;
    return controller.isLxChannel &&
        controller.playlist.isNotEmpty &&
        queue != null &&
        controller.currentVodId == queue.vodId;
  }

  /// 把队列行反查成完整洛雪歌曲；队列身份不一致时返回 null。
  static LxMusic? resolveQueueMusic(
    MusicPlayerController controller,
    Episode episode,
  ) {
    if (!canEnqueueIntoCurrentQueue(controller)) return null;
    return _activeQueue!.musicMap[episode.url];
  }

  static void registerQueueMusic(LxMusic music) {
    _activeQueue?.musicMap[music.id] = music;
  }

  /// 将歌曲插入当前洛雪队列的下一位置。
  static Future<void> playNext(LxMusic music) async {
    final controller = Get.isRegistered<MusicPlayerController>()
        ? Get.find<MusicPlayerController>()
        : Get.put(MusicPlayerController(), permanent: true);
    if (controller.playlist.isEmpty) {
      await playList([music], 0);
      return;
    }
    if (!canEnqueueIntoCurrentQueue(controller)) {
      SmartDialog.showToast('当前不是洛雪播放队列，无法插入下一首');
      return;
    }
    // 先注册元数据，控制器通知队列刷新时新行即可被识别为洛雪歌曲。
    registerQueueMusic(music);
    final result = controller.insertNextTrack(episodeFor(music));
    switch (result) {
      case InsertNextResult.inserted:
      case InsertNextResult.moved:
        SmartDialog.showToast('已添加到下一首播放');
      case InsertNextResult.alreadyCurrent:
        SmartDialog.showToast('当前正在播放这首歌');
      case InsertNextResult.alreadyNext:
        SmartDialog.showToast('这首歌已经在下一首');
      case InsertNextResult.emptyQueue:
        await playList([music], 0);
    }
  }

  static Future<void> playList(List<LxMusic> musics, int index) async {
    if (musics.isEmpty) {
      SmartDialog.showToast('播放列表为空');
      return;
    }
    if (index < 0 || index >= musics.length) index = 0;

    final music = musics[index];
    currentLxMusic = music;
    LxLogger.info('洛雪播放: ${music.name} - ${music.singer}');

    final controller = Get.isRegistered<MusicPlayerController>()
        ? Get.find<MusicPlayerController>()
        : Get.put(MusicPlayerController(), permanent: true);

    controller.setChannel('lx');

    final episodes = LxEpisodeConverter.toEpisodeList(musics);
    final vodId = 'lx_${musics.first.id}';

    // ID → LxMusic 映射，用于 urlFetcher 按 ID 反查
    final queue = _LxQueueContext(vodId, {
      for (final m in musics) m.id: m,
    });
    _activeQueue = queue;

    controller.setPlaylist(
      episodes,
      initialIndex: index,
      vodId: vodId,
      channel: 'lx',
      urlFetcher: (episode) async {
        // episode.url 存的是 LxMusic.id（见 LxEpisodeConverter.toEpisode）
        final music = queue.musicMap[episode.url];
        if (music == null) return null;

        // 自动切歌、系统控制栏切歌和队列点歌都会经过这里。
        // PlayerCard 的收藏、添加歌单和下载依赖该静态变量，必须同步为当前曲目。
        currentLxMusic = music;

        // 同步元数据（封面/歌手/专辑），让锁屏切歌时更新封面
        controller.updateSongInfo(
          cover: music.imgUrl,
          author: music.singer,
          album: music.album,
        );

        // 播放器内部的下一首/自动连播不会经过 playList 的首次加载路径，
        // 必须在统一 urlFetcher 中为当前曲目重新请求歌词。
        final episodeKey = controller.currentEpisodeKey;
        controller.setLyricForEpisode(episodeKey, '');
        _fetchLyric(music, controller, episodeKey);

        final quality = await LxSettingsStorage.instance.getQuality();
        final url = await LxMusicUrlService.instance.getMusicUrl(
          music: music,
          quality: quality,
        );
        if (url == null || url.isEmpty) return null;

        return PlayUrl(
          parse: 0,
          qualities: [PlayQuality(label: '洛雪', url: url)],
        );
      },
    );

    // 用户明确点击了某一首，优先使用该索引；setPlaylist 可能恢复上次索引。
    // 提前同步索引也能确保首次歌词结果通过 episodeKey 的过期保护。
    controller.currentIndex.value = index;

    final url = await _fetchUrl(music);
    if (url == null || url.isEmpty) {
      SmartDialog.showToast('无法获取播放地址');
      return;
    }

    final playUrl = PlayUrl(
      parse: 0,
      qualities: [PlayQuality(label: '洛雪', url: url)],
    );

    controller.updateSongInfo(
      cover: music.imgUrl,
      author: music.singer,
      album: music.album,
    );

    final episodeKey = controller.episodeKeyAt(index);
    controller.setLyricForEpisode(episodeKey, '');
    _fetchLyric(music, controller, episodeKey);

    await controller.playWithUrl(playUrl, index: index);

    if (controller.currentTrackId == music.id &&
        controller.lastPlaybackSucceeded) {
      await _saveToLxHistory(music);
    }
  }

  static Future<String?> _fetchUrl(LxMusic music) async {
    try {
      final quality = await LxSettingsStorage.instance.getQuality();
      return await LxMusicUrlService.instance.getMusicUrl(
        music: music,
        quality: quality,
      );
    } catch (e) {
      LxLogger.error('取 URL 失败: $e');
      return null;
    }
  }

  static void _fetchLyric(
    LxMusic music,
    MusicPlayerController controller,
    String? episodeKey,
  ) {
    LxLyricApiService.instance
        .getLyric(music)
        .then((lyricData) {
          if (lyricData == null) return;
          final lrc = lyricData['lyric'];
          if (lrc != null && lrc.isNotEmpty) {
            if (controller.setLyricForEpisode(episodeKey, lrc)) {
              LxLogger.info('歌词已设置 (${lrc.length} 字符)');
            }
          }
        })
        .catchError((e) {
          LxLogger.warn('歌词获取失败: $e');
        });
  }

  static Future<void> _saveToLxHistory(LxMusic music) async {
    try {
      await LxStorage.instance.addPlayHistory({
        'id': music.id,
        'name': music.name,
        'singer': music.singer,
        'album': music.album,
        'imgUrl': music.imgUrl,
        'source': music.source,
        'songId': music.songId,
        'songmid': music.songmid,
        'hash': music.hash,
        'songUrl': music.songUrl,
        'duration': music.duration,
        'playTime': DateTime.now().millisecondsSinceEpoch,
      });
      LxLogger.info('已写入洛雪历史: ${music.name}');
    } catch (e) {
      LxLogger.warn('洛雪历史写入失败: $e');
    }
  }
}

class _LxQueueContext {
  _LxQueueContext(this.vodId, this.musicMap);

  final String vodId;
  final Map<String, LxMusic> musicMap;
}
