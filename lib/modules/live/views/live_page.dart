// lib/modules/live/views/live_page.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/live/controllers/live_controller.dart';
import 'package:yuanying/modules/live/widgets/live_player_view.dart';
import 'package:yuanying/modules/live/widgets/live_group_list.dart';
import 'package:yuanying/modules/live/widgets/live_channel_list.dart';
import 'package:yuanying/modules/live/widgets/live_channel_info_bar.dart';
import 'package:yuanying/modules/live/widgets/live_desktop_channel_panel.dart';
import 'package:yuanying/modules/live/widgets/live_desktop_split_handle.dart';
import 'package:yuanying/modules/live/utils/live_desktop_layout.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/services/silence_keeper.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

/// 直播正常页顶部始终是黑色视频舞台，不再跟随明暗主题的页面底色。
/// 因此状态栏图标固定使用浅色，避免浅色主题下深色图标落在黑底上不可见。
@visibleForTesting
SystemUiOverlayStyle liveOverBlackSystemChrome() {
  return SystemUiOverlayStyle.light.copyWith(
    statusBarColor: Colors.transparent,
    systemStatusBarContrastEnforced: false,
  );
}

/// 移动端非全屏直播舞台。
///
/// 黑色背景从屏幕 y=0 开始铺到视频区底部；真正的视频画面从 [safeTop]
/// 之后开始，因此刘海/状态栏区域只有黑色背景，不会遮挡直播画面。
@visibleForTesting
Widget buildLiveMobileVideoStage({
  required Widget player,
  required double safeTop,
}) {
  final topInset = safeTop < 0 ? 0.0 : safeTop;
  return ColoredBox(
    key: const ValueKey('live-video-status-backdrop'),
    color: Colors.black,
    child: Padding(
      padding: EdgeInsets.only(top: topInset),
      child: AspectRatio(aspectRatio: 16 / 9, child: player),
    ),
  );
}

class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  late final LiveController controller;
  final GlobalKey _playerKey = GlobalKey();
  double _desktopPlayerRatio = LiveDesktopLayout.defaultPlayerRatio;

  @override
  void initState() {
    super.initState();
    _desktopPlayerRatio = SettingPref.liveDesktopPlayerRatio;

    // ===== 主动停止音乐播放，让直播独占音频会话 =====
    _stopMusicForLive();

    if (!Get.isRegistered<LiveController>(tag: 'live')) {
      Get.put(LiveController(), tag: 'live', permanent: true);
    }
    controller = Get.find<LiveController>(tag: 'live');
    controller.ensurePlayerInitialized();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // ===== 判断是否需要显示 loading =====
      final hasData = controller.channels.isNotEmpty;
      final hasError = controller.errorMessage.value.isNotEmpty;

      if (hasData && !hasError) {
        // 已有数据：静默刷新（不显示 loading）
        controller.refreshChannels(showLoading: false);
      } else {
        // 首次进入或错误状态：显示 loading
        controller.refreshChannels(showLoading: true);
      }
    });
  }

  /// 直播播放前停止音乐，让直播抢占音频会话
  Future<void> _stopMusicForLive() async {
    // 1. 停止音乐播放器
    if (Get.isRegistered<MusicPlayerController>()) {
      try {
        final musicController = Get.find<MusicPlayerController>();
        if (musicController.isPlaying) {
          await musicController.pause();
        }
      } catch (_) {}
    }
    // 2. 停止静音保活引擎
    try {
      await SilenceKeeper.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _updateDesktopPlayerRatio(double ratio, Size size) {
    final clamped = LiveDesktopLayout.clampRatio(ratio, size);
    if ((clamped - _desktopPlayerRatio).abs() < 0.0001) return;
    setState(() => _desktopPlayerRatio = clamped);
  }

  void _saveDesktopPlayerRatio() {
    SettingPref.liveDesktopPlayerRatio = _desktopPlayerRatio;
  }

  void _resetDesktopPlayerRatio(Size size) {
    final ratio = LiveDesktopLayout.clampRatio(
      LiveDesktopLayout.defaultPlayerRatio,
      size,
    );
    setState(() => _desktopPlayerRatio = ratio);
    SettingPref.liveDesktopPlayerRatio = ratio;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final bool isFullScreen = controller.isFullScreen.value;
      final bool isLoading = controller.isLoading.value;
      final String errorMsg = controller.errorMessage.value;
      final bool hasChannels = controller.channels.isNotEmpty;
      _syncBlackStageVisibility(
        !isFullScreen && !isLoading && errorMsg.isEmpty && hasChannels,
      );

      if (isFullScreen) {
        return const Scaffold(
          backgroundColor: Colors.transparent,
          body: SizedBox.shrink(),
        );
      }

      if (isLoading) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: null,
          body: Padding(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
            child: Center(
              child: SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        );
      }

      if (errorMsg.isNotEmpty || !hasChannels) {
        return _buildEmptyOrErrorPage(context);
      }

      return _buildNormalContent(context);
    });
  }

  /// 主壳的状态栏样式位于本页上层，需由主壳统一切换图标明暗。
  void _syncBlackStageVisibility(bool visible) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !Get.isRegistered<MainController>()) return;
      Get.find<MainController>().setLiveBlackStageVisible(visible);
    });
  }

  Widget _buildErrorPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: null,
      body: SafeArea(
        top: true,
        bottom: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  '直播接口请求失败',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  controller.errorMessage.value.isNotEmpty
                      ? controller.errorMessage.value
                      : '请检查网络或配置',
                  style: TextStyle(
                    fontSize: 14,
                    color: colorScheme.outline,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () async {
                    await Get.toNamed(AppPages.liveConfig);
                    // 从配置页返回，强制显示 loading 重新加载
                    controller.refreshChannels(showLoading: true);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('直播配置'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyOrErrorPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final msg = controller.errorMessage.value;

    // 判断是否是"无配置"的空状态
    final isNoConfig =
        msg.isEmpty || msg.contains('暂无直播配置') || msg.contains('暂无有效的直播配置');

    if (isNoConfig) {
      // ===== 空状态：未添加任何配置 =====
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: null,
        body: SafeArea(
          top: true,
          bottom: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.primary.withValues(alpha: 0.1),
                    ),
                    child: Icon(
                      Icons.live_tv_outlined,
                      size: 40,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '还没有直播配置',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '添加直播源后即可观看电视直播',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.outline,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () async {
                      await Get.toNamed(AppPages.liveConfig);
                      controller.refreshChannels(showLoading: true);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('添加直播配置'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // ===== 其它情况：保持原有的错误样式 =====
    return _buildErrorPage(context);
  }

  Widget _buildNormalContent(BuildContext context) {
    // 主壳放行后 body 从 y=0 开始，padding.top 才是当前有效状态栏高度。
    // viewPadding 经过外层 Scaffold 扣除后为 0，不能再用于直播画面避让。
    final double topPadding = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: null,
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final bool isDesktop = constraints.maxWidth > 800;
          final Widget playerWidget = LivePlayerView(
            key: _playerKey,
            isFullScreen: false,
          );

          if (isDesktop) {
            return _buildDesktopLayout(playerWidget);
          } else {
            return _buildMobileLayout(playerWidget, topPadding);
          }
        },
      ),
    );
  }

  // ========================================================================
  // 移动端布局：频道区做成"开壁纸时圆角 10 半透明面板 / 关壁纸时无形"
  // ========================================================================
  Widget _buildMobileLayout(Widget playerWidget, double topPadding) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool bgActive = SettingPref.bgActive;

    // 下方整块底色：
    //  - 开壁纸 → surface 半透明（浅 0.62 / 深 0.72）
    //  - 关壁纸 → surface（与 Scaffold 同色，视觉隐形，和改造前完全一致）
    final Color bottomBg = bgActive
        ? colorScheme.surface.withValues(alpha: isDark ? 0.72 : 0.62)
        : colorScheme.surface;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: liveOverBlackSystemChrome(),
      child: Column(
        children: [
          buildLiveMobileVideoStage(
            player: playerWidget,
            safeTop: topPadding,
          ),
          // 视频下方整块区域：信息栏 + 频道区共用一层底
          Expanded(
            child: ColoredBox(
              color: bottomBg,
              child: Column(
                children: [
                  const LiveChannelInfoBar(),
                  // 1px 极淡分割线（不再用 6px 间隙）
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colorScheme.outline.withValues(alpha: 0.08),
                  ),
                  const Expanded(
                    child: Row(
                      children: [
                        LiveGroupList(width: 110, isDesktop: false),
                        Expanded(child: LiveChannelList()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================================
  // 桌面端布局：侧栏贴边 + 视频/EPG 各自独立
  //
  //  - 左侧 320 侧栏贴边，无圆角无阴影，右侧 1px 分割线（与 MainPage 侧栏语言一致）
  //  - 右侧视频区是黑底矩形，不带外框圆角
  //  - EPG 独立一条信息带，不再被外层圆角裁剪
  // ========================================================================
  Widget _buildDesktopLayout(Widget playerWidget) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool bgActive = SettingPref.bgActive;

    final Color sideBarBg = bgActive
        ? colorScheme.surface.withValues(alpha: isDark ? 0.72 : 0.62)
        : colorScheme.surface;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ===== 左侧贴边侧栏 =====
        Container(
          width: 320,
          decoration: BoxDecoration(
            color: sideBarBg,
            border: Border(
              right: BorderSide(
                color: colorScheme.outline.withValues(alpha: 0.08),
              ),
            ),
          ),
          child: const Row(
            children: [
              LiveGroupList(width: 120, isDesktop: true),
              Expanded(child: LiveChannelList()),
            ],
          ),
        ),
        // ===== 右侧：16:9 播放器 + 频道节目面板 =====
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final ratio = LiveDesktopLayout.clampRatio(
                _desktopPlayerRatio,
                constraints.biggest,
              );
              final playerHeight = constraints.maxHeight * ratio;
              final playerWidth = math.min(
                constraints.maxWidth,
                playerHeight * 16 / 9,
              );
              return Column(
                children: [
                  SizedBox(
                    height: playerHeight,
                    child: ColoredBox(
                      color: sideBarBg,
                      child: Center(
                        child: SizedBox(
                          width: playerWidth,
                          height: playerHeight,
                          child: playerWidget,
                        ),
                      ),
                    ),
                  ),
                  LiveDesktopSplitHandle(
                    onDragDelta: (delta) => _updateDesktopPlayerRatio(
                      ratio + delta / constraints.maxHeight,
                      constraints.biggest,
                    ),
                    onDragEnd: _saveDesktopPlayerRatio,
                    onReset: () => _resetDesktopPlayerRatio(
                      constraints.biggest,
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: sideBarBg,
                      child: const LiveDesktopChannelPanel(),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
