import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/stable_control_semantics.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/lx_music/models/lx_music_model.dart';
import 'package:yuanying/modules/lx_music/utils/lx_player_helper.dart';
import 'package:yuanying/modules/lx_music/utils/lx_track_actions.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/widgets/music_list_tile.dart';
import 'package:yuanying/t4/models/video_detail.dart';

/// 悬浮条与全屏页共用的播放队列底部弹窗。
Future<void> showPlaybackQueueSheet(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (_) => Material(
      color: colorScheme.surface,
      borderRadius: Style.bottomSheetRadius,
      clipBehavior: Clip.antiAlias,
      child: Obx(() {
        final songCount = Get.find<MusicPlayerController>().playlist.length;
        return AdaptiveBottomSheetSize(
          key: ValueKey(songCount),
          child: const PlayerList(),
        );
      }),
    ),
  );
}

class PlayerList extends StatefulWidget {
  const PlayerList({super.key});

  @override
  State<PlayerList> createState() => _PlayerListState();
}

class _PlayerListState extends State<PlayerList> {
  Set<String> _favoriteIds = <String>{};

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    final ids = await LxTrackActions.loadFavoriteIds();
    if (!mounted) return;
    setState(() => _favoriteIds = ids);
  }

  Future<void> _handleLxAction(
    String action,
    LxMusic music,
    int index,
  ) async {
    switch (action) {
      case 'next':
        await LxTrackActions.playNext(music);
      case 'add':
        if (mounted) {
          LxTrackActions.addToPlaylist(context, music);
        }
      case 'favorite':
        final result = await LxTrackActions.toggleFavorite(music);
        if (result == null || !mounted) return;
        setState(() {
          if (result) {
            _favoriteIds.add(music.id);
          } else {
            _favoriteIds.remove(music.id);
          }
        });
      case 'download':
        await LxTrackActions.download(music);
      case 'remove':
        if (mounted) {
          await LxTrackActions.removeFromQueue(
            context: context,
            trackId: music.id,
            index: index,
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BottomSheetDragHandle(),
          const SizedBox(height: BottomSheetLayout.contentGap),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 5),
            child: Row(
              children: [
                Text(
                  '播放列表',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 9),
                Obx(
                  () => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${controller.playlist.length} 首',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Obx(
                  () => controller.isLxChannel
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer.withValues(
                              alpha: 0.65,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '洛雪音乐',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const Spacer(),
                StableControlSemantics(
                  label: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                  child: IconButton(
                    iconSize: 19,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: Obx(() {
              if (controller.playlist.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Text(
                    '没有歌曲',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                );
              }
              final isPlayingNow = controller.playing.value;
              final currentIndex = controller.currentIndex.value;
              final playlist = List<Episode>.of(controller.playlist);
              return ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
                itemCount: playlist.length,
                itemBuilder: (context, index) {
                  final episode = playlist[index];
                  final isCurrent = currentIndex == index;
                  final isPlaying = isCurrent && isPlayingNow;
                  final lxMusic = LxPlayerHelper.resolveQueueMusic(
                    controller,
                    episode,
                  );
                  if (lxMusic != null) {
                    return _LxQueueRow(
                      key: ValueKey('lx_queue_${episode.url}_$index'),
                      music: lxMusic,
                      index: index,
                      isCurrent: isCurrent,
                      isPlaying: isPlaying,
                      isFavorite: _favoriteIds.contains(lxMusic.id),
                      onTap: () {
                        Navigator.of(context).pop();
                        controller.playIndex(index);
                      },
                      onAction: (action) =>
                          _handleLxAction(action, lxMusic, index),
                    );
                  }
                  return MusicListTile(
                    key: ValueKey('queue_${episode.url}_$index'),
                    episode: episode,
                    index: index,
                    isPlaying: isPlaying,
                    isCurrent: isCurrent,
                    onTap: () {
                      Navigator.of(context).pop();
                      controller.playIndex(index);
                    },
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _LxQueueRow extends StatelessWidget {
  const _LxQueueRow({
    super.key,
    required this.music,
    required this.index,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFavorite,
    required this.onTap,
    required this.onAction,
  });

  final LxMusic music;
  final int index;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorite;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.fromLTRB(8, 7, 2, 7),
        decoration: BoxDecoration(
          color: isCurrent
              ? colorScheme.primaryContainer.withValues(alpha: 0.32)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Center(
                child: isCurrent
                    ? Icon(
                        isPlaying ? Icons.equalizer : Icons.pause_rounded,
                        color: colorScheme.primary,
                        size: 19,
                      )
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: colorScheme.outline,
                          fontSize: 12,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: music.imgUrl != null && music.imgUrl!.isNotEmpty
                  ? Image.network(
                      music.imgUrl!,
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _coverPlaceholder(colorScheme),
                    )
                  : _coverPlaceholder(colorScheme),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    music.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                      fontSize: 13.5,
                      fontWeight: isCurrent
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                  if (music.singer.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      music.singer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox.square(
              dimension: 42,
              child: PopupMenuButton<String>(
                tooltip: '',
                padding: EdgeInsets.zero,
                iconSize: 21,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: colorScheme.outline,
                ),
                onSelected: onAction,
                itemBuilder: (context) => [
                  _menuItem(
                    context,
                    value: 'next',
                    icon: Icons.playlist_play_rounded,
                    label: '下一首播放',
                  ),
                  _menuItem(
                    context,
                    value: 'add',
                    icon: Icons.playlist_add_rounded,
                    label: '添加到歌单',
                  ),
                  _menuItem(
                    context,
                    value: 'favorite',
                    icon: isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    label: isFavorite ? '取消喜欢' : '我喜欢',
                    foregroundColor: isFavorite
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  _menuItem(
                    context,
                    value: 'download',
                    icon: Icons.download_rounded,
                    label: '下载',
                  ),
                  const PopupMenuDivider(height: 8),
                  _menuItem(
                    context,
                    value: 'remove',
                    icon: Icons.remove_circle_outline_rounded,
                    label: '从当前播放队列移除',
                    foregroundColor: colorScheme.error,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverPlaceholder(ColorScheme colorScheme) {
    return Container(
      width: 42,
      height: 42,
      color: colorScheme.primaryContainer.withValues(alpha: 0.35),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: 20,
        color: colorScheme.primary,
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context, {
    required String value,
    required IconData icon,
    required String label,
    Color? foregroundColor,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = foregroundColor ?? colorScheme.onSurface;
    return PopupMenuItem<String>(
      value: value,
      height: 44,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 11),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
