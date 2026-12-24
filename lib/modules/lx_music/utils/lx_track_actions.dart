import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/modules/lx_music/controllers/lx_download_controller.dart';
import 'package:yuanying/modules/lx_music/models/lx_music_model.dart';
import 'package:yuanying/modules/lx_music/services/lx_music_url_service.dart';
import 'package:yuanying/modules/lx_music/storage/lx_storage.dart';
import 'package:yuanying/modules/lx_music/utils/lx_playlist_helper.dart';
import 'package:yuanying/modules/lx_music/utils/lx_player_helper.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';

/// 洛雪歌曲在各列表与播放队列之间共享的操作。
class LxTrackActions {
  LxTrackActions._();

  static Future<Set<String>> loadFavoriteIds() async {
    try {
      final favorites = await LxStorage.instance.getFavorites();
      return favorites.map((item) => item['id']?.toString() ?? '').toSet();
    } catch (_) {
      return <String>{};
    }
  }

  /// 切换收藏并返回操作后的收藏状态；失败时返回 null。
  static Future<bool?> toggleFavorite(LxMusic music) async {
    try {
      final list = await LxStorage.instance.getFavorites();
      final index = list.indexWhere((item) => item['id'] == music.id);
      if (index >= 0) {
        list.removeAt(index);
        await LxStorage.instance.saveFavorites(list);
        _notifyFavoriteChanged();
        SmartDialog.showToast('已取消喜欢');
        return false;
      }
      list.insert(0, {
        ...music.toJson(),
        'addTime': DateTime.now().toIso8601String(),
      });
      await LxStorage.instance.saveFavorites(list);
      _notifyFavoriteChanged();
      SmartDialog.showToast('已添加到「我喜欢」');
      return true;
    } catch (_) {
      SmartDialog.showToast('收藏操作失败，请重试');
      return null;
    }
  }

  static void _notifyFavoriteChanged() {
    if (Get.isRegistered<MusicPlayerController>()) {
      Get.find<MusicPlayerController>().notifyFavoriteChanged();
    }
  }

  static void addToPlaylist(BuildContext context, LxMusic music) {
    LxPlaylistHelper.showAddToPlaylistSheet(context, music);
  }

  static Future<void> download(LxMusic music) async {
    try {
      SmartDialog.showToast('正在获取下载地址...');
      final url = await LxMusicUrlService.instance.getMusicUrl(
        music: music,
        preferLocal: false,
      );
      if (url == null || url.isEmpty) {
        SmartDialog.showToast('无法获取下载地址');
        return;
      }
      final controller = Get.isRegistered<LxDownloadController>()
          ? Get.find<LxDownloadController>()
          : Get.put(LxDownloadController());
      await controller.download(music.copyWith(songUrl: url));
      SmartDialog.showToast('已加入下载队列');
    } catch (error) {
      SmartDialog.showToast('下载失败: $error');
    }
  }

  /// 把歌曲真正插入当前洛雪队列的下一位置。
  static Future<void> playNext(LxMusic music) => LxPlayerHelper.playNext(music);

  static Future<void> removeFromQueue({
    required BuildContext context,
    required String trackId,
    required int index,
  }) async {
    final controller = Get.find<MusicPlayerController>();
    final removed = await controller.removeTrackAt(
      index,
      expectedTrackId: trackId,
    );
    if (!removed) {
      SmartDialog.showToast('播放队列已变化，请重试');
      return;
    }
    SmartDialog.showToast('已从当前播放队列移除');
    if (controller.playlist.isEmpty && context.mounted) {
      Navigator.of(context, rootNavigator: true).maybePop();
    }
  }
}
