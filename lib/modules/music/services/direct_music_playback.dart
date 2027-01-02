import 'package:get/get.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/models/direct_music_playlist.dart';

/// 启动直连音频播放但不切换页面，由全局悬浮播放条承载后续操作。
abstract final class DirectMusicPlayback {
  static const Map<String, dynamic> _directSite = <String, dynamic>{
    'name': '小程序',
    'api': '',
    'key': 'hiker',
    'type': 'hiker',
  };

  static bool startFromArguments(Object? arguments) {
    final playlist = DirectMusicPlaylist.fromArguments(arguments);
    if (playlist == null) return false;
    start(playlist);
    return true;
  }

  static void start(DirectMusicPlaylist playlist) {
    Get.find<MusicPlayerController>()
      ..onPlayCompleted = null
      ..setPlaybackSite(_directSite)
      ..setPlaylist(
        playlist.toEpisodes(),
        initialIndex: playlist.initialIndex,
        vodId: playlist.vodId,
        sourceName: playlist.sourceName,
        channel: 't4',
        playbackSite: _directSite,
        supportsFavorite: playlist.supportsFavorite,
        supportsHistory: playlist.supportsHistory,
        favoriteToggler: playlist.favoriteToggler,
        favoriteInitial: playlist.favoriteInitial,
        playbackDisposer: playlist.onClose,
        showLoadingWhileResolving: true,
        urlFetcher: playlist.resolveEpisode,
      )
      ..updateSongInfo(
        cover: playlist.cover,
        author: '',
        album: playlist.title,
      )
      ..playIndex(playlist.initialIndex);
  }
}
