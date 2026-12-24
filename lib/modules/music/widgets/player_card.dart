// lib/modules/music/widgets/player_card.dart
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/stable_slider.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/models/direct_music_playlist.dart';
import 'package:yuanying/modules/music/widgets/vinyl_record.dart';
import 'package:yuanying/modules/music/widgets/lyric_scroller.dart';
import 'package:yuanying/modules/music/widgets/current_list.dart';
import 'package:yuanying/modules/music/utils/clear_html_tags.dart';
import 'package:yuanying/utils/toast_utils.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/core/constants/app_constants.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/modules/lx_music/storage/lx_storage.dart';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/modules/lx_music/controllers/lx_download_controller.dart';
import 'package:yuanying/modules/lx_music/services/lx_music_url_service.dart';
import 'package:yuanying/modules/lx_music/utils/lx_player_helper.dart';
import 'package:yuanying/modules/lx_music/utils/lx_playlist_helper.dart';

class PlayerCard extends StatefulWidget {
  const PlayerCard({super.key});

  @override
  State<PlayerCard> createState() => PlayerCardState();
}

class PlayerCardState extends State<PlayerCard>
    with SingleTickerProviderStateMixin {
  late PageController _pageController;
  final RxInt _currentPage = 0.obs;
  final RxBool _isLike = false.obs;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    final directPlaylist = DirectMusicPlaylist.fromArguments(Get.arguments);
    if (directPlaylist != null) {
      // PlayerCard 可能由已经挂载的 MusicPlayerView(Obx) 打开；初始化队列
      // 会更新多个 Rx，必须等路由首帧构建结束后执行，避免 build 阶段
      // 通知其他 Obx 触发 setState during build。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _initializeDirectPlayback(directPlaylist);
      });
    } else {
      _loadFavoriteStatus();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = Get.find<MusicPlayerController>();
      ever(controller.currentChannel, (_) => _loadFavoriteStatus());
      ever(controller.currentIndex, (_) => _loadFavoriteStatus());
    });
  }

  void _initializeDirectPlayback(DirectMusicPlaylist playlist) {
    const directSite = <String, dynamic>{
      'name': '小程序',
      'api': '',
      'key': 'hiker',
      'type': 'hiker',
    };
    Get.find<MusicPlayerController>()
      ..onPlayCompleted = null
      ..setPlaybackSite(directSite)
      ..setPlaylist(
        playlist.toEpisodes(),
        initialIndex: playlist.initialIndex,
        vodId: playlist.vodId,
        sourceName: playlist.sourceName,
        channel: 't4',
        playbackSite: directSite,
        supportsFavorite: playlist.supportsFavorite,
        supportsHistory: playlist.supportsHistory,
        favoriteToggler: playlist.favoriteToggler,
        favoriteInitial: playlist.favoriteInitial,
        showLoadingWhileResolving: true,
        urlFetcher: playlist.resolveEpisode,
      )
      ..updateSongInfo(
        cover: playlist.cover,
        author: '',
        album: playlist.title,
      )
      ..playIndex(playlist.initialIndex);
    _loadFavoriteStatus();
  }

  void _loadFavoriteStatus() {
    final controller = Get.find<MusicPlayerController>();
    if (controller.hasExternalFavorite) {
      _isLike.value = controller.externalFavorite.value;
      return;
    }
    if (!controller.supportsFavorite) {
      _isLike.value = false;
      return;
    }

    if (controller.isLxChannel) {
      final trackId = controller.currentTrackId;
      if (trackId == null || trackId.isEmpty) return;
      _loadLxFavoriteStatus(trackId);
    } else {
      final vodId = controller.currentVodId;
      final episodeUrl = controller.currentEpisode?.url ?? '';
      if (vodId == null || vodId.isEmpty || episodeUrl.isEmpty) {
        _isLike.value = false;
        return;
      }
      final apiUrl = controller.currentPlaybackSite?['api']?.toString() ?? '';
      _isLike.value = GStorage.isAudioFavorite(
        vodId: vodId,
        apiUrl: apiUrl,
        episodeUrl: episodeUrl,
      );
    }
  }

  Future<void> _loadLxFavoriteStatus(String vodId) async {
    try {
      final list = await LxStorage.instance.getFavorites();
      final controller = Get.find<MusicPlayerController>();
      if (!mounted || controller.currentTrackId != vodId) return;
      _isLike.value = list.any((item) => item['id'] == vodId);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _toggleLike() async {
    final controller = Get.find<MusicPlayerController>();
    if (controller.hasExternalFavorite) {
      final next = await controller.toggleExternalFavorite();
      if (!mounted || next == null) return;
      _isLike.value = next;
      SmartDialog.showToast(next ? '已收藏' : '已取消收藏');
      return;
    }
    if (!controller.supportsFavorite) {
      SmartDialog.showToast('小程序暂不支持收藏');
      return;
    }
    final trackId = controller.currentTrackId;
    if (trackId == null || trackId.isEmpty) {
      ToastUtils.show('无法获取歌曲ID');
      return;
    }

    if (controller.isLxChannel) {
      await _toggleLxLike(trackId, controller);
      return;
    }

    final vodId = controller.currentVodId;
    final episode = controller.currentEpisode;
    if (vodId == null ||
        vodId.isEmpty ||
        episode == null ||
        episode.url.isEmpty) {
      ToastUtils.show('无法获取当前歌曲信息');
      return;
    }
    final sourceManager = Get.find<SourceManager>();
    final site = controller.currentPlaybackSite;
    final sourceName = site?['name']?.toString() ?? '音乐';
    final apiUrl = site?['api']?.toString() ?? '';
    final siteKey = site?['key']?.toString() ?? '';
    final configKey = sourceManager.currentConfigKey.value;
    const detailType = DetailType.audio;
    final cover = controller.coverUrl.value;

    if (_isLike.value) {
      GStorage.removeAudioFavorite(
        vodId: vodId,
        apiUrl: apiUrl,
        episodeUrl: episode.url,
      );
      _isLike.value = false;
      ToastUtils.show('已取消收藏');
    } else {
      final typeLabel = SourceManager.sourceTypeLabel(site);
      final typeName = typeLabel.isEmpty
          ? sourceName
          : '$sourceName ($typeLabel)';

      final item = {
        'vod_id': vodId,
        'vod_name': episode.name,
        'vod_pic': cover,
        'vod_remarks': controller.albumName.value,
        'vod_tag': '',
        'type_name': typeName,
        'api_url': apiUrl,
        'site_key': siteKey,
        'config_key': configKey,
        'detail_type': detailType,
        'episode_url': episode.url,
        'episode_name': episode.name,
        'episode_index': controller.currentIndex.value,
        'episode_source_name': controller.currentSourceName ?? '',
      };
      GStorage.addFavorite(item);
      _isLike.value = true;
      ToastUtils.show('已收藏');
    }
    controller.notifyFavoriteChanged();
  }

  Future<void> _toggleLxLike(
    String vodId,
    MusicPlayerController controller,
  ) async {
    try {
      final list = await LxStorage.instance.getFavorites();
      final idx = list.indexWhere((item) => item['id'] == vodId);

      if (idx >= 0) {
        list.removeAt(idx);
        await LxStorage.instance.saveFavorites(list);
        _isLike.value = false;
        ToastUtils.show('已取消收藏');
      } else {
        final music = LxPlayerHelper.currentLxMusic;
        if (music == null || music.id != vodId) {
          ToastUtils.show('当前歌曲信息未同步');
          return;
        }
        list.insert(0, {
          ...music.toJson(),
          'addTime': DateTime.now().toIso8601String(),
        });
        await LxStorage.instance.saveFavorites(list);
        _isLike.value = true;
        ToastUtils.show('已收藏');
      }
      controller.notifyFavoriteChanged();
    } catch (e) {
      ToastUtils.show('操作失败: $e');
    }
  }

  void _lxAddToPlaylist() {
    final music = LxPlayerHelper.currentLxMusic;
    if (music == null) {
      SmartDialog.showToast('无法获取歌曲信息');
      return;
    }
    LxPlaylistHelper.showAddToPlaylistSheet(context, music);
  }

  Future<void> _lxDownload() async {
    final music = LxPlayerHelper.currentLxMusic;
    if (music == null) {
      SmartDialog.showToast('无法获取歌曲信息');
      return;
    }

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

      final downloadCtrl = Get.isRegistered<LxDownloadController>()
          ? Get.find<LxDownloadController>()
          : Get.put(LxDownloadController());

      await downloadCtrl.download(music.copyWith(songUrl: url));
      SmartDialog.showToast('已加入下载队列');
    } catch (e) {
      SmartDialog.showToast('下载失败: $e');
    }
  }

  /// 切换封面页 / 歌词页
  void _toggleLyricPage() {
    final target = _currentPage.value == 0 ? 1 : 0;
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  // ===== 倍速弹窗 =====
  void _showSpeedDialog(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    final colorScheme = Theme.of(context).colorScheme;
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('倍速'),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: speeds.map((speed) {
            final isSelected = (controller.speed.value - speed).abs() < 0.01;
            return GestureDetector(
              onTap: () {
                controller.setSpeed(speed);
                Navigator.pop(context);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${speed}x',
                  style: TextStyle(
                    color: isSelected
                        ? colorScheme.onPrimary
                        : colorScheme.onSurface,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  // ===== 定时弹窗 =====
  void _showTimerPicker(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    final colorScheme = Theme.of(context).colorScheme;

    final presetOptions = [
      {'label': '禁用', 'value': 0, 'icon': Icons.cancel_outlined},
      {'label': '播放完当前曲目', 'value': -1, 'icon': Icons.music_note},
      {'label': '10 分钟', 'value': 10, 'icon': Icons.timer},
      {'label': '15 分钟', 'value': 15, 'icon': Icons.timer},
      {'label': '30 分钟', 'value': 30, 'icon': Icons.timer},
      {'label': '45 分钟', 'value': 45, 'icon': Icons.timer},
      {'label': '60 分钟', 'value': 60, 'icon': Icons.timer},
      {'label': '90 分钟', 'value': 90, 'icon': Icons.timer},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Material(
          color: colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const Center(
                child: Text(
                  '定时关闭',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(height: 4),
              ...presetOptions.map(
                (option) => ListTile(
                  dense: true,
                  leading: Icon(
                    option['icon'] as IconData,
                    size: 20,
                    color: colorScheme.primary,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    controller.setTimer(option['value'] as int);
                  },
                  title: Text(
                    option['label'] as String,
                    style: const TextStyle(fontSize: 14),
                  ),
                  trailing: Obx(() {
                    final current = controller.timerMinutes.value;
                    final selected = (current == option['value']);
                    return selected
                        ? Icon(Icons.done, size: 20, color: colorScheme.primary)
                        : const SizedBox.shrink();
                  }),
                ),
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.edit, size: 20, color: colorScheme.primary),
                onTap: () {
                  Navigator.pop(context);
                  _showCustomTimerPicker(context);
                },
                title: const Text('自定义', style: TextStyle(fontSize: 14)),
              ),
              const SizedBox(height: 4),
            ],
          ),
        );
      },
    );
  }

  void _showCustomTimerPicker(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    int currentMinutes = controller.timerMinutes.value;
    if (currentMinutes <= 0) currentMinutes = 30;

    final int hour = currentMinutes ~/ 60;
    final int minute = currentMinutes % 60;

    showTimePicker(
      context: context,
      initialEntryMode: TimePickerEntryMode.inputOnly,
      initialTime: TimeOfDay(hour: hour, minute: minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    ).then((time) {
      if (time != null) {
        final minutes = time.hour * 60 + time.minute;
        if (minutes > 0) {
          controller.setTimer(minutes);
        } else {
          ToastUtils.show('请选择有效时间');
        }
      }
    });
  }

  // ===== 跳过片头片尾 =====
  void _showSkipDialog(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    final colorScheme = Theme.of(context).colorScheme;

    int localStart = controller.skipStartDuration.value;
    int localEnd = controller.skipEndDuration.value;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            void updateStart(int value) {
              setState(() => localStart = value);
            }

            void updateEnd(int value) {
              setState(() => localEnd = value);
            }

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Container(
                width: 400,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '跳过片头片尾',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '设置后将自动跳过片头片尾，仅当前会话有效',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.outline,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const SizedBox(
                          width: 44,
                          child: Text('片头:', style: TextStyle(fontSize: 14)),
                        ),
                        Expanded(
                          child: StableSlider(
                            min: 0,
                            max: 300,
                            divisions: 60,
                            value: localStart.toDouble(),
                            onChanged: (val) => updateStart(val.round()),
                            activeColor: colorScheme.primary,
                            inactiveColor: colorScheme.onSurface.withOpacity(
                              0.1,
                            ),
                            valueFormatter: (value) => '${value.round()} 秒',
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            localStart == 0 ? '关' : '${localStart}s',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const SizedBox(
                          width: 44,
                          child: Text('片尾:', style: TextStyle(fontSize: 14)),
                        ),
                        Expanded(
                          child: StableSlider(
                            min: 0,
                            max: 300,
                            divisions: 60,
                            value: localEnd.toDouble(),
                            onChanged: (val) => updateEnd(val.round()),
                            activeColor: colorScheme.primary,
                            inactiveColor: colorScheme.onSurface.withOpacity(
                              0.1,
                            ),
                            valueFormatter: (value) => '${value.round()} 秒',
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            localEnd == 0 ? '关' : '${localEnd}s',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        _buildPresetButton(
                          '片头30s',
                          () => updateStart(30),
                          colorScheme,
                        ),
                        _buildPresetButton(
                          '片头60s',
                          () => updateStart(60),
                          colorScheme,
                        ),
                        _buildPresetButton(
                          '片头90s',
                          () => updateStart(90),
                          colorScheme,
                        ),
                        _buildPresetButton(
                          '片尾30s',
                          () => updateEnd(30),
                          colorScheme,
                        ),
                        _buildPresetButton(
                          '片尾60s',
                          () => updateEnd(60),
                          colorScheme,
                        ),
                        _buildPresetButton(
                          '片尾90s',
                          () => updateEnd(90),
                          colorScheme,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        TextButton(
                          onPressed: () {
                            setState(() {
                              localStart = 0;
                              localEnd = 0;
                            });
                          },
                          child: Text(
                            '清除',
                            style: TextStyle(color: colorScheme.primary),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: Text(
                            '取消',
                            style: TextStyle(color: colorScheme.primary),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            controller.skipStartDuration.value = localStart;
                            controller.skipEndDuration.value = localEnd;
                            final pos = controller.position;
                            if (localStart > 0 && pos.inSeconds < localStart) {
                              controller.seek(Duration(seconds: localStart));
                            }
                            Navigator.of(dialogContext).pop();
                          },
                          child: Text(
                            '确定',
                            style: TextStyle(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPresetButton(
    String label,
    VoidCallback onTap,
    ColorScheme colorScheme,
  ) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
        side: BorderSide(color: colorScheme.outline.withOpacity(0.3)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 13, color: colorScheme.onSurface),
      ),
    );
  }

  Widget _buildSpeedButton(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    final colorScheme = Theme.of(context).colorScheme;

    return Obx(() {
      final isHighlight = controller.speed.value != 1.0;
      return IconButton(
        iconSize: 24,
        onPressed: () => _showSpeedDialog(context),
        icon: Icon(
          Icons.speed,
          color: isHighlight ? colorScheme.primary : Colors.white,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          GetBuilder<MusicPlayerController>(
            builder: (controller) {
              final cover = controller.coverUrl.value;
              if (cover.isNotEmpty) {
                return ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                  child: Image.network(
                    cover,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: colorScheme.surfaceContainerHighest,
                    ),
                  ),
                );
              }
              return Container(color: colorScheme.surfaceContainerHighest);
            },
          ),
          Positioned.fill(
            child: Container(
              color: Colors.black.withOpacity(0.3),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(colorScheme),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) => _currentPage.value = index,
                    children: const [
                      _VinylPage(),
                      LyricScroller(),
                    ],
                  ),
                ),
                _buildPageIndicator(colorScheme),
                _buildTopActions(context, colorScheme),
                _buildProgressBar(colorScheme),
                _buildControlButtons(colorScheme),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(ColorScheme colorScheme) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 28),
            onPressed: () => Get.back(),
          ),
          const Text(
            '正在播放',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }

  Widget _buildPageIndicator(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Obx(
        () => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            2,
            (index) => Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: index == _currentPage.value
                    ? colorScheme.primary
                    : Colors.white.withOpacity(0.3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // 中间操作按钮区
  //
  // - 固定显示前 4 个按钮
  // - 超过 4 个时，第 5 个位置显示「更多」按钮
  // - 点击「更多」弹出底部弹窗，展示剩余的全部按钮
  // ============================================================
  Widget _buildTopActions(BuildContext context, ColorScheme colorScheme) {
    return Obx(() {
      final controller = Get.find<MusicPlayerController>();
      // 非洛雪收藏状态直接从 GStorage 读取，需要依赖版本号主动刷新。
      final _ = controller.favoriteVersion.value;

      // 收集所有按钮（按使用频率排序）
      final allActions = _collectAllActions(context, controller);

      // 固定显示前 4 个
      const visibleCount = 4;
      final visibleActions = allActions.take(visibleCount).toList();
      final hiddenActions = allActions.skip(visibleCount).toList();
      final showMore = hiddenActions.isNotEmpty;
      final hasHiddenActive = hiddenActions.any((a) => a.active);

      // 按钮间距（加上 IconButton 自身 44dp 宽度，
      // 两个按钮之间视觉间距约 20dp，比之前宽松）
      const spacing = 20.0;

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < visibleActions.length; i++) ...[
              if (i > 0) const SizedBox(width: spacing),
              _buildIconButton(visibleActions[i], colorScheme),
            ],
            if (showMore) ...[
              const SizedBox(width: spacing),
              _buildIconButton(
                _TopAction(
                  id: 'more',
                  icon: Icons.more_vert,
                  label: '更多操作',
                  active: hasHiddenActive,
                  onTap: () => _showMoreActionsSheet(
                    context,
                    hiddenActions,
                    colorScheme,
                  ),
                ),
                colorScheme,
              ),
            ],
          ],
        ),
      );
    });
  }

  /// 收集所有操作按钮（按使用频率排序）
  List<_TopAction> _collectAllActions(
    BuildContext context,
    MusicPlayerController controller,
  ) {
    final actions = <_TopAction>[];

    // 1. 歌词
    final hasLyric = controller.lyric.value.isNotEmpty;
    final isOnLyric = _currentPage.value == 1;
    actions.add(
      _TopAction(
        id: 'lyric',
        icon: Icons.lyrics,
        label: isOnLyric ? '返回封面' : '查看歌词',
        active: hasLyric && isOnLyric,
        onTap: hasLyric ? _toggleLyricPage : null,
      ),
    );

    // 2. 倍速
    actions.add(
      _TopAction(
        id: 'speed',
        icon: Icons.speed,
        label: '倍速（${_formatSpeed(controller.speed.value)}）',
        active: controller.speed.value != 1.0,
        onTap: () => _showSpeedDialog(context),
      ),
    );

    // 3. 收藏
    final vodId = controller.currentTrackId;
    bool isFav = false;
    if (controller.hasExternalFavorite) {
      isFav = controller.externalFavorite.value;
    } else if (vodId != null && vodId.isNotEmpty) {
      if (controller.isLxChannel) {
        isFav = _isLike.value;
      } else {
        final episodeUrl = controller.currentEpisode?.url ?? '';
        final apiUrl = controller.currentPlaybackSite?['api']?.toString() ?? '';
        isFav =
            episodeUrl.isNotEmpty &&
            GStorage.isAudioFavorite(
              vodId: vodId,
              apiUrl: apiUrl,
              episodeUrl: episodeUrl,
            );
      }
    }
    actions.add(
      _TopAction(
        id: 'fav',
        icon: isFav ? Icons.favorite : Icons.favorite_border,
        label: controller.supportsFavorite
            ? (isFav ? '取消收藏' : '收藏')
            : '收藏（小程序暂不支持）',
        active: isFav,
        onTap: _toggleLike,
      ),
    );

    // 4. 定时
    final isTimerActive = controller.timerMinutes.value != 0;
    actions.add(
      _TopAction(
        id: 'timer',
        icon: isTimerActive ? Icons.timer : Icons.timer_outlined,
        label: isTimerActive
            ? '定时关闭（${_formatTimer(controller.timerMinutes.value)}）'
            : '定时关闭',
        active: isTimerActive,
        onTap: () => _showTimerPicker(context),
      ),
    );

    // 5. 跳过片头片尾（进「更多」）
    final isSkipActive =
        controller.skipStartDuration.value > 0 ||
        controller.skipEndDuration.value > 0;
    actions.add(
      _TopAction(
        id: 'skip',
        icon: Icons.skip_next,
        label: isSkipActive ? '跳过片头片尾（已启用）' : '跳过片头片尾',
        active: isSkipActive,
        onTap: () => _showSkipDialog(context),
      ),
    );

    // 6-7. 洛雪渠道专属（进「更多」）
    if (controller.isLxChannel) {
      actions.add(
        _TopAction(
          id: 'addToPlaylist',
          icon: Icons.playlist_add_rounded,
          label: '添加到歌单',
          active: false,
          onTap: _lxAddToPlaylist,
        ),
      );
      actions.add(
        _TopAction(
          id: 'download',
          icon: Icons.download_rounded,
          label: '下载',
          active: false,
          onTap: _lxDownload,
        ),
      );
    }

    return actions;
  }

  /// 构建单个图标按钮
  ///
  /// - 缩小点击区域为 44dp（仍满足 Material 最小点击尺寸建议）
  /// - 图标保持 24dp，视觉大小不变
  Widget _buildIconButton(_TopAction action, ColorScheme colorScheme) {
    final isEnabled = action.onTap != null;
    final color = !isEnabled
        ? Colors.white.withOpacity(0.3)
        : (action.active ? colorScheme.primary : Colors.white);

    return IconButton(
      iconSize: 24,
      tooltip: action.label,
      onPressed: action.onTap,
      icon: Icon(action.icon, color: color),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
  }

  /// 弹出「更多操作」底部弹窗
  void _showMoreActionsSheet(
    BuildContext context,
    List<_TopAction> actions,
    ColorScheme colorScheme,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            // 拖拽条
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            // 标题
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Text(
                    '更多操作',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // 按钮列表
            ...actions.map(
              (action) => ListTile(
                leading: Icon(
                  action.icon,
                  color: action.active
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                title: Text(
                  action.label,
                  style: TextStyle(
                    color: action.active
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                    fontWeight: action.active
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
                trailing: action.active
                    ? Icon(
                        Icons.check_circle,
                        color: colorScheme.primary,
                        size: 20,
                      )
                    : null,
                onTap: action.onTap == null
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        action.onTap!();
                      },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 格式化倍速显示
  String _formatSpeed(double speed) {
    // 去掉浮点误差，例如 1.2000000000000002 → 1.2
    final s = speed.toStringAsFixed(2);
    // 去掉末尾的 0 和小数点
    return '${s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')}x';
  }

  /// 格式化定时显示
  String _formatTimer(int minutes) {
    if (minutes <= 0) return '关闭';
    if (minutes == -1) return '播放完当前曲目';
    if (minutes < 60) return '$minutes 分钟';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m > 0 ? '$h 小时 $m 分钟' : '$h 小时';
  }

  Widget _buildProgressBar(ColorScheme colorScheme) {
    final controller = Get.find<MusicPlayerController>();
    return StreamBuilder<Duration>(
      stream: controller.positionStream,
      initialData: Duration.zero,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final duration = controller.duration;

        final progress = duration.inSeconds > 0
            ? position.inSeconds / duration.inSeconds
            : 0.0;

        return Column(
          children: [
            StableSlider(
              value: progress.clamp(0.0, 1.0),
              min: 0,
              max: 1,
              trackHeight: 2,
              thumbRadius: 6,
              activeColor: colorScheme.primary,
              inactiveColor: Colors.white.withOpacity(0.3),
              semanticLabel: '播放进度',
              valueFormatter: (value) {
                final seconds = (value * duration.inSeconds).round();
                return '${seconds2duration(seconds)} / '
                    '${seconds2duration(duration.inSeconds)}';
              },
              onChanged: (value) {
                final target = Duration(
                  seconds: (value * duration.inSeconds).toInt(),
                );
                controller.seek(target);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    seconds2duration(position.inSeconds),
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  Text(
                    seconds2duration(duration.inSeconds),
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildControlButtons(ColorScheme colorScheme) {
    final controller = Get.find<MusicPlayerController>();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _PlayModeButton(),
        const SizedBox(width: 20),
        IconButton(
          iconSize: 36,
          tooltip: '上一首',
          onPressed: () {
            if (controller.playlist.isEmpty) {
              ToastUtils.show('列表为空');
              return;
            }
            controller.playPrev();
          },
          icon: const Icon(Icons.skip_previous, color: Colors.white),
        ),
        const SizedBox(width: 20),
        Obx(
          () => IconButton(
            iconSize: 56,
            tooltip: controller.isLoading.value
                ? '正在加载'
                : controller.playing.value
                ? '暂停'
                : '播放',
            onPressed: controller.isLoading.value
                ? null
                : controller.togglePlay,
            icon: controller.isLoading.value
                ? SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: colorScheme.primary,
                    ),
                  )
                : Icon(
                    controller.playing.value
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_filled,
                    color: colorScheme.primary,
                  ),
          ),
        ),
        const SizedBox(width: 20),
        IconButton(
          iconSize: 36,
          tooltip: '下一首',
          onPressed: () {
            if (controller.playlist.isEmpty) {
              ToastUtils.show('列表为空');
              return;
            }
            controller.playNext();
          },
          icon: const Icon(Icons.skip_next, color: Colors.white),
        ),
        const SizedBox(width: 20),
        IconButton(
          iconSize: 28,
          tooltip: '播放列表',
          onPressed: () => _showCurrentList(context),
          icon: const Icon(Icons.menu, color: Colors.white),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  void _showCurrentList(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => const CurrentList(),
    );
  }
}

// ===== 黑胶唱片页面 =====
class _VinylPage extends StatelessWidget {
  const _VinylPage();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final availableWidth = constraints.maxWidth;
        final maxSize =
            (availableHeight < availableWidth
                    ? availableHeight * 0.5
                    : availableWidth * 0.5)
                .clamp(
                  100.0,
                  300.0,
                );

        final controller = Get.find<MusicPlayerController>();

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Obx(
              () => SizedBox(
                height: maxSize,
                child: VinylRecordWidget(
                  coverUrl: controller.coverUrl.value,
                  isPlaying: controller.playing.value,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Obx(() {
              final episodes = controller.playlist;
              final index = controller.currentIndex.value;
              final name = episodes.isNotEmpty && index < episodes.length
                  ? episodes[index].name
                  : '未选择歌曲';
              return Text(
                name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              );
            }),
            const SizedBox(height: 4),
            Obx(
              () => Text(
                controller.author.value.isNotEmpty
                    ? controller.author.value
                    : controller.albumName.value,
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white70,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ===== 播放模式按钮 =====
class _PlayModeButton extends StatelessWidget {
  const _PlayModeButton();

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<MusicPlayerController>();
    return Obx(
      () => IconButton(
        iconSize: 28,
        tooltip: '${controller.playMode.value.name}，点击切换播放模式',
        onPressed: controller.togglePlayMode,
        icon: Icon(
          controller.playMode.value.icon,
          color: Colors.white,
        ),
      ),
    );
  }
}

// ===== 顶部操作按钮数据类 =====
class _TopAction {
  final String id;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _TopAction({
    required this.id,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });
}
