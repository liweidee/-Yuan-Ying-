// lib/modules/live/controllers/live_controller.dart
import 'dart:io' show Platform;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:window_manager/window_manager.dart' hide WindowCaption;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/models/live/live_config.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/models/live_connection_status.dart';
import 'package:yuanying/modules/live/models/epg_channel.dart';
import 'package:yuanying/modules/live/models/epg_programme.dart';
import 'package:yuanying/modules/live/services/live_parser_service.dart';
import 'package:yuanying/modules/live/services/live_line_resolver.dart';
import 'package:yuanying/modules/live/services/live_channel_state.dart';
import 'package:yuanying/modules/live/services/live_epg_service.dart';
import 'package:yuanying/modules/live/services/channel_logo_service.dart';
import 'package:yuanying/modules/live/widgets/live_player_view.dart';
import 'package:yuanying/plugin/pl_player/player_pref.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/utils/image_utils.dart';

import 'package:yuanying/plugin/pl_player/models/video_fit_type.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart';
import 'package:yuanying/modules/music/overlay/global_player_overlay_controller.dart';

class LiveController extends GetxController {
  static LiveController get to => Get.find<LiveController>(tag: 'live');

  // ===== 独立播放器实例 =====
  Player? _player;
  VideoController? _videoController;
  bool _isPlayerInitialized = false;

  // ===== 状态 =====
  final Rx<LiveConfig?> currentConfig = Rx(null);
  final RxList<LiveChannel> channels = <LiveChannel>[].obs;
  final RxList<String> groups = <String>[].obs;
  final RxString selectedGroup = ''.obs;
  final Rx<LiveChannel?> currentChannel = Rx(null);
  final RxBool isPlaying = false.obs;
  final RxBool isLoading = false.obs;
  final RxBool isBuffering = false.obs;

  // ===== 错误信息 =====
  final RxString errorMessage = ''.obs;

  // ===== 全屏状态 =====
  final RxBool isFullScreen = false.obs;

  // ===== 播放进度 =====
  final Rx<Duration> position = Duration.zero.obs;
  final Rx<Duration> duration = Duration.zero.obs;

  // ===== 画面比例 =====
  final Rx<VideoFitType> videoFit = VideoFitType.contain.obs;

  // ===== 控制条显隐 =====
  final RxBool controlsVisible = false.obs;
  Timer? _hideControlsTimer;

  // ===== 锁屏状态 =====
  final RxBool controlsLock = false.obs;

  // ===== 用户主动暂停标志 =====
  final RxBool userPaused = false.obs;

  // ===== 音量 & 亮度 =====
  final RxDouble volume = 1.0.obs;
  final RxDouble brightness = (-1.0).obs;

  // ===== 截图预览 Overlay =====
  // 不走 showDialog，避免被全屏页面的导航栏层级影响。
  // 直接 insert 到 root Overlay，后插入的一定在最上层。
  OverlayEntry? _screenshotOverlay;

  // ===== 内部标志 =====
  bool _isFirstLoad = true;
  static const LiveLineResolver _lineResolver = LiveLineResolver();
  static const LiveLineStartupRunner _startupRunner = LiveLineStartupRunner(
    _lineResolver,
  );
  static const Duration _startupTimeout = Duration(seconds: 10);
  final List<StreamSubscription<dynamic>> _playerSubscriptions = [];
  int? _startupPlaySeq;

  final Rx<LiveConnectionPhase> connectionPhase = LiveConnectionPhase.idle.obs;
  final RxString connectionChannelName = ''.obs;
  final RxInt connectionLineIndex = 0.obs;
  final RxInt connectionLineCount = 0.obs;

  /// 播放代次：换台、换线和配置重载都会使旧异步任务失效。
  int _playSeq = 0;

  // 静默刷新令牌
  // 每次 _silentRefreshChannels 开始时自增，playChannel / _playChannelInternal
  // 也会自增。Dio 返回后校验令牌，不一致则丢弃本次结果，
  // 避免用旧的 currentChannelUrl 覆盖用户的新选择。
  int _refreshToken = 0;

  // ===== 记录当前加载的配置 key，用于检测是否切换了配置 =====
  String? _currentConfigKey;

  // ===== 全屏 MethodChannel（仅桌面端使用） =====
  static const MethodChannel _mediaKitChannel = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );

  // ============================================================
  // EPG 相关
  // ============================================================
  /// EPG 频道映射：channelId -> EpgChannel
  final RxMap<String, EpgChannel> epgMap = <String, EpgChannel>{}.obs;

  /// EPG 是否加载中
  final RxBool epgLoading = false.obs;

  /// EPG 错误信息
  final RxString epgError = ''.obs;

  /// 节目边界定时器（节目切换时触发刷新，其他时间不触发）
  Timer? _epgBoundaryTimer;

  /// 记录 EPG 最近一次加载成功的日期
  /// 用于跨天检测：当 currentProgramme == null 且当前日期 != _epgLoadDate 时，
  /// 说明 EPG 已过期（跨天），需要重新加载。
  DateTime? _epgLoadDate;

  /// 当前频道的 EPG
  EpgChannel? get currentEpg {
    final ch = currentChannel.value;
    if (ch == null || epgMap.isEmpty) return null;
    return EpgMatcher.match(ch, epgMap);
  }

  /// 当前节目
  EpgProgramme? get currentProgramme {
    final epg = currentEpg;
    if (epg == null) return null;
    return epg.currentProgramme();
  }

  /// 下一个节目
  EpgProgramme? get nextProgramme {
    final epg = currentEpg;
    if (epg == null) return null;
    return epg.nextProgramme();
  }

  /// 今天的节目单
  List<EpgProgramme> get todayProgrammes {
    final epg = currentEpg;
    if (epg == null) return [];
    return epg.todayProgrammes();
  }

  // ===== 缓存参数 =====
  Map<String, String> get _buffer {
    final bufSec = 120.0;
    final bufSiz = (64 * 0x100000).toStringAsFixed(0);
    return {
      'cache': 'yes',
      'cache-secs': bufSec.toStringAsFixed(3),
      'demuxer-hysteresis-secs': (bufSec / 1.5).toStringAsFixed(3),
      'demuxer-max-bytes': bufSiz,
      'demuxer-max-back-bytes': bufSiz,
      'demuxer-readahead-secs': '30',
    };
  }

  VideoController? get videoController => _videoController;

  // ============================================================
  // 初始化 & 生命周期
  // ============================================================

  @override
  void onInit() {
    super.onInit();
    if (!Get.isRegistered<LiveController>(tag: 'live')) {
      Get.put(this, tag: 'live', permanent: true);
    }
    _initPlayer();
    _loadConfigAndChannels(forceLoading: true);
    _initVolumeAndBrightness();

    // 清理 7 天前的 EPG 缓存（非阻塞）
    LiveEpgService.clearOldCache();
  }

  void ensurePlayerInitialized() {
    if (!_isPlayerInitialized) _initPlayer();
  }

  void _initPlayer() {
    if (_isPlayerInitialized) return;

    for (final subscription in _playerSubscriptions) {
      unawaited(subscription.cancel());
    }
    _playerSubscriptions.clear();

    _player = Player(
      configuration: PlayerConfiguration(
        bufferSize: 64 * 1024 * 1024,
        protocolWhitelist: const [
          'file',
          'http',
          'https',
          'tcp',
          'tls',
          'crypto',
          'hls',
          'applehttp',
          'udp',
          'rtp',
          'rtmp',
          'rtsp',
          'srt',
          'data',
        ],
        logLevel: MPVLogLevel.error,
      ),
    );
    final player = _player!;
    _videoController = VideoController(player);
    _isPlayerInitialized = true;

    _playerSubscriptions.addAll([
      player.stream.playing.listen((playing) {
        isPlaying.value = playing;
        if (playing) {
          userPaused.value = false;
          _resetHideTimer();
        }
      }),
      player.stream.buffering.listen((buffering) {
        isBuffering.value = buffering;
      }),
      player.stream.error.listen((error) {
        if (_startupPlaySeq == null) {
          SmartDialog.showToast('播放失败: $error');
        }
      }),
      player.stream.position.listen((pos) {
        position.value = pos;
      }),
      player.stream.duration.listen((dur) {
        duration.value = dur;
      }),
    ]);
  }

  void _initVolumeAndBrightness() async {
    try {
      final sysBrightness = await ScreenBrightnessPlatform.instance.system;
      brightness.value = sysBrightness;
    } catch (_) {}
    volume.value = 1.0;
  }

  @override
  void onClose() {
    _hideControlsTimer?.cancel();
    _cancelEpgBoundaryTimer();
    _startupPlaySeq = null;
    for (final subscription in _playerSubscriptions) {
      unawaited(subscription.cancel());
    }
    _playerSubscriptions.clear();
    // 清理截图预览 Overlay，避免悬浮残留
    _screenshotOverlay?.remove();
    _screenshotOverlay = null;
    if (PlatformUtils.isMobile) {
      portraitUpMode();
    }
    super.onClose();
  }

  // ============================================================
  // 控制条显隐
  // ============================================================

  void showControls() {
    controlsVisible.value = true;
    _resetHideTimer();
  }

  void hideControls() {
    controlsVisible.value = false;
    _hideControlsTimer?.cancel();
  }

  void _resetHideTimer() {
    _hideControlsTimer?.cancel();
    if (isPlaying.value) {
      _hideControlsTimer = Timer(const Duration(seconds: 3), () {
        hideControls();
      });
    }
  }

  // ============================================================
  // 锁屏
  // ============================================================

  /// 切换锁屏状态
  /// 进入锁屏：隐藏底部控制栏，仅保留左侧解锁按钮
  /// 退出锁屏：恢复控制栏显示
  void toggleControlsLock() {
    final newValue = !controlsLock.value;
    controlsLock.value = newValue;
    if (newValue) {
      hideControls();
    } else {
      showControls();
    }
  }

  // ============================================================
  // 截图
  // ============================================================

  /// 截图并显示预览浮层
  ///
  /// 说明：
  ///   不用 showDialog —— 直接 Overlay.insert() 一个新的 OverlayEntry，
  ///   后插入的一定在最上层，全屏/非全屏都能看到。
  Future<void> takeScreenshot() async {
    if (_player == null) {
      SmartDialog.showToast('播放器未初始化');
      return;
    }
    SmartDialog.showToast('截图中');
    try {
      final imageBytes = await _player!.screenshot();
      if (imageBytes == null) {
        SmartDialog.showToast('截图失败');
        return;
      }
      SmartDialog.showToast('点击弹窗保存截图');
      final context = Get.context;
      if (context == null) return;

      // 如果已有旧的预览浮层，先移除
      _screenshotOverlay?.remove();
      _screenshotOverlay = null;

      // 用 rootOverlay 保证处于最上层
      final overlay = Overlay.of(context, rootOverlay: true);

      late OverlayEntry entry;
      entry = OverlayEntry(
        builder: (overlayContext) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              // 点击预览图 → 保存并移除浮层
              try {
                await ImageUtils.saveByteImg(
                  bytes: imageBytes,
                  fileName: 'screenshot_${ImageUtils.time}',
                );
              } catch (e) {
                debugPrint('saveByteImg failed: $e');
              }
              // 移除当前预览浮层（用 id 匹配，避免误删新浮层）
              if (identical(_screenshotOverlay, entry)) {
                _screenshotOverlay?.remove();
                _screenshotOverlay = null;
              } else {
                entry.remove();
              }
            },
            child: Material(
              color: Colors.black54,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (MediaQuery.of(overlayContext).size.width / 3)
                          .clamp(120.0, 350.0),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: Theme.of(overlayContext).colorScheme.surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Image.memory(imageBytes),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

      _screenshotOverlay = entry;
      overlay.insert(entry);
    } catch (e) {
      SmartDialog.showToast('截图失败: $e');
    }
  }

  // ============================================================
  // 旋转屏幕（仅移动端）
  // ============================================================

  Future<void> toggleOrientation(BuildContext context) async {
    if (!PlatformUtils.isMobile) return;
    final orientation = MediaQuery.of(context).orientation;
    if (orientation == Orientation.portrait) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    }
  }

  // ============================================================
  // 播放控制
  // ============================================================

  void togglePlayPause() {
    if (!_isPlayerInitialized) _initPlayer();
    if (isPlaying.value) {
      userPaused.value = true;
      _player!.pause();
    } else {
      userPaused.value = false;
      _player!.play();
      showControls();
    }
  }

  void pause() {
    if (_player != null && isPlaying.value) {
      userPaused.value = true;
      _player!.pause();
    }
  }

  void play() {
    if (_player != null && !isPlaying.value) {
      userPaused.value = false;
      _player!.play();
      showControls();
    }
  }

  // ============================================================
  // 系统自动暂停/恢复
  // ============================================================

  void pauseBySystem() {
    if (_player != null && isPlaying.value) {
      _player!.pause();
    }
  }

  void resumeBySystem() {
    if (_player != null &&
        !isPlaying.value &&
        !userPaused.value &&
        currentChannel.value != null) {
      _player!.play();
      showControls();
    }
  }

  // ============================================================
  // 音量控制
  // ============================================================

  Future<void> setVolume(double value, {bool showIndicator = true}) async {
    final clamped = value.clamp(0.0, 2.0);
    volume.value = clamped;
    if (_player != null) {
      await _player!.setVolume(clamped * 100);
    }
  }

  // ============================================================
  // 亮度控制
  // ============================================================

  Future<void> setBrightness(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    brightness.value = clamped;
    try {
      await ScreenBrightnessPlatform.instance.setSystemScreenBrightness(
        clamped,
      );
    } catch (_) {}
  }

  // ============================================================
  // 重置播放器
  // ============================================================

  void resetPlayer() {
    _playSeq++;
    _startupPlaySeq = null;
    _resetConnectionState();
    if (_player != null) {
      _player!.stop();
    }
    channels.clear();
    groups.clear();
    selectedGroup.value = '';
    currentChannel.value = null;
    isPlaying.value = false;
    isLoading.value = false;
    isBuffering.value = false;
    userPaused.value = false;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    _isFirstLoad = true;
  }

  // ============================================================
  // 加载配置和频道
  // ============================================================

  /// [forceLoading] 是否强制显示全局 loading
  ///   - true: 强制显示 loading（切换配置时使用）
  ///   - false: 如果有数据则静默刷新（切换 Tab 时使用）
  Future<void> _loadConfigAndChannels({bool forceLoading = false}) async {
    final configKey = StorageManager.getSetting<String>(
      SettingBoxKey.liveCurrentKey,
    );
    final configs =
        StorageManager.getSetting<List<dynamic>>(SettingBoxKey.liveConfigs) ??
        [];

    // ===== 获取目标配置 =====
    String? targetConfigKey;
    LiveConfig? targetConfig;

    if (configKey != null && configKey.isNotEmpty) {
      for (var item in configs) {
        final config = LiveConfig.fromJson(Map<String, dynamic>.from(item));
        if (config.key == configKey) {
          targetConfigKey = config.key;
          targetConfig = config;
          break;
        }
      }
    }
    if (targetConfigKey == null && configs.isNotEmpty) {
      final first = LiveConfig.fromJson(
        Map<String, dynamic>.from(configs.first),
      );
      targetConfigKey = first.key;
      targetConfig = first;
    }

    final bool configKeyChanged = _currentConfigKey != targetConfigKey;

    // ===== 检测配置内容是否变化（URL 变了也算） =====
    bool configContentChanged = false;
    if (!configKeyChanged &&
        currentConfig.value != null &&
        targetConfig != null) {
      configContentChanged = currentConfig.value!.url != targetConfig.url;
    }

    final bool configChanged = configKeyChanged || configContentChanged;

    // ===== 场景判断 =====
    // 1. 有数据 + 配置没变 + 无错误 + 不强制加载 → 静默刷新
    if (channels.isNotEmpty &&
        errorMessage.value.isEmpty &&
        !configChanged &&
        !forceLoading) {
      _silentRefreshChannels();
      return;
    }

    // 2. 其他情况：显示 loading
    errorMessage.value = '';
    isLoading.value = true;

    // ===== 配置变化时，清空当前频道并停止播放 =====
    if (configChanged || forceLoading) {
      _currentConfigKey = targetConfigKey;
      _playSeq++;
      _startupPlaySeq = null;
      _resetConnectionState();
      currentChannel.value = null;
      _player?.stop();
      isPlaying.value = false;

      // ===== 配置变化时清空 EPG（下次加载新配置的 EPG） =====
      epgMap.clear();
      epgError.value = '';
      _epgLoadDate = null; // 同步清空加载日期
      _cancelEpgBoundaryTimer();
    }

    try {
      if (configs.isEmpty) {
        errorMessage.value = '暂无直播配置，请添加配置';
        isLoading.value = false;
        resetPlayer();
        return;
      }

      LiveConfig? found = targetConfig;
      if (found == null && configs.isNotEmpty) {
        found = LiveConfig.fromJson(Map<String, dynamic>.from(configs.first));
        _currentConfigKey = found.key;
      }

      if (found == null) {
        errorMessage.value = '暂无有效的直播配置';
        isLoading.value = false;
        resetPlayer();
        return;
      }

      currentConfig.value = found;
      await _loadChannelsFromRemote(found, showLoading: true);
    } catch (e) {
      errorMessage.value = '加载直播配置失败: $e';
      isLoading.value = false;
      resetPlayer();
    }
  }

  /// 静默刷新频道数据（不显示 loading）
  ///
  /// 关键：Dio 返回后必须重新读取 currentChannel，而不是用请求前记录的值。
  /// 因为用户在请求期间可能已经切换了频道，用旧值会覆盖用户的选择，
  /// 导致"播放的是 B，但高亮显示 A"的状态错乱。
  Future<void> _silentRefreshChannels() async {
    final config = currentConfig.value;
    if (config == null) return;

    // 生成本次刷新的令牌
    final token = ++_refreshToken;
    final bool wasPlaying = isPlaying.value;

    try {
      final response = await Dio().get(
        config.url,
        options: Options(
          headers: config.ua != null ? {'User-Agent': config.ua} : null,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

      // 令牌校验：如果刷新期间用户操作过（playChannel 会 ++_refreshToken），
      //    或者又触发了新的刷新，本次结果直接丢弃
      if (token != _refreshToken) return;

      final content = response.data is String
          ? response.data as String
          : response.data.toString();
      final parsed = LiveParserService.parse(content);

      if (parsed.isEmpty) {
        // 静默刷新失败，但保留旧数据
        return;
      }

      // 更新频道列表
      channels.assignAll(parsed);
      _updateGroups();

      // 静默刷新不是换源：频道仍在时保留当前线路。
      final current = currentChannel.value;
      if (current == null) return;
      final found = LiveChannelState.restoreAfterRefresh(current, parsed);
      if (found != null) {
        final shouldRestart = LiveChannelState.shouldRestartAfterRefresh(
          current,
          found,
          wasPlaying: wasPlaying,
          userPaused: userPaused.value,
        );
        currentChannel.value = found;
        currentChannel.refresh();

        if (shouldRestart) {
          final seq = ++_playSeq;
          unawaited(_playChannelInternal(found, seq: seq));
          return;
        }

        // 如果之前在播放且现在没在播，恢复播放
        if (wasPlaying && !isPlaying.value && !userPaused.value) {
          _player?.play();
        }
      }
      // 如果 found 为空：当前频道不在新列表中。
      //    不要自动切换到第一个！用户可能刚点了别的频道，
      //    或者当前频道确实失效了。静默保留现状比乱切更安全。
    } catch (_) {
      // 静默刷新失败，不处理
    }
  }

  Future<void> _loadChannelsFromRemote(
    LiveConfig config, {
    bool showLoading = true,
  }) async {
    if (config.url.isEmpty) {
      errorMessage.value = '直播源地址为空，请检查配置';
      if (showLoading) isLoading.value = false;
      resetPlayer();
      return;
    }

    try {
      final response = await Dio().get(
        config.url,
        options: Options(
          headers: config.ua != null ? {'User-Agent': config.ua} : null,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      final content = response.data is String
          ? response.data as String
          : response.data.toString();
      final parsed = LiveParserService.parse(content);

      if (parsed.isEmpty) {
        errorMessage.value = '未解析到任何频道，请检查直播源';
        if (showLoading) isLoading.value = false;
        resetPlayer();
        return;
      }

      errorMessage.value = '';
      channels.assignAll(parsed);
      _updateGroups();

      if (channels.isNotEmpty && currentChannel.value == null) {
        _playChannelInternal(channels.first);
      }

      // ===== 追加：异步加载 EPG =====
      // 仅在 EPG 尚未加载（epgMap 为空）时才加载，避免重复下载
      if (epgMap.isEmpty && config.epg != null && config.epg!.isNotEmpty) {
        _loadEpg(config);
      } else if (epgMap.isNotEmpty) {
        // EPG 已缓存，重新调度定时器（切换配置后可能当前节目变了）
        _scheduleEpgBoundaryTimer();
      }
    } catch (e) {
      errorMessage.value = '加载直播源失败: $e';
      resetPlayer();
    } finally {
      if (showLoading) isLoading.value = false;
    }
  }

  void _updateGroups() {
    final groupSet = <String>{};
    for (var ch in channels) {
      groupSet.add(ch.group);
    }
    final groupList = groupSet.toList();
    groups.assignAll(groupList);

    final currentSelected = selectedGroup.value;

    if (groups.isEmpty) {
      selectedGroup.value = '';
      _isFirstLoad = true;
      return;
    }

    if (groups.contains(currentSelected) && currentSelected.isNotEmpty) {
      return;
    }

    selectedGroup.value = groups.first;
    _isFirstLoad = false;
  }

  List<LiveChannel> get currentGroupChannels {
    if (selectedGroup.value.isEmpty) return [];
    return channels.where((ch) => ch.group == selectedGroup.value).toList();
  }

  /// 刷新频道（用户手动触发，或切换配置时调用）
  /// [showLoading] 是否显示 loading，默认 true
  Future<void> refreshChannels({bool showLoading = true}) async {
    // ===== 配置切换或手动刷新时，立即清除播放状态 =====
    if (showLoading) {
      _playSeq++;
      _startupPlaySeq = null;
      _resetConnectionState();
      _player?.stop();
      currentChannel.value = null;
      isPlaying.value = false;
      userPaused.value = false;
    }
    await _loadConfigAndChannels(forceLoading: showLoading);
  }

  // ============================================================
  // 频道播放
  // ============================================================

  void playChannel(LiveChannel channel) {
    if (!_isPlayerInitialized) _initPlayer();
    if (currentChannel.value?.url == channel.url && isPlaying.value) return;

    // 作废进行中的静默刷新，避免它返回后覆盖用户的新选择
    _refreshToken++;

    userPaused.value = false;
    final seq = ++_playSeq;
    unawaited(_playChannelInternal(channel, seq: seq));
    showControls();
  }

  /// 手动切换当前频道的线路并重新起播。
  Future<void> selectLine(int index) async {
    final channel = currentChannel.value;
    if (channel == null || index < 0 || index >= channel.urls.length) return;
    if (channel.currentUrlIndex == index && isPlaying.value) return;

    channel.currentUrlIndex = index;
    currentChannel.refresh();
    _refreshToken++;
    userPaused.value = false;
    final seq = ++_playSeq;
    await _playChannelInternal(channel, seq: seq);
    showControls();
  }

  Future<void> _playChannelInternal(
    LiveChannel channel, {
    int? seq,
  }) async {
    if (!_isPlayerInitialized) _initPlayer();
    if (channel.urls.isEmpty) return;
    final playSeq = seq ?? ++_playSeq;

    // 作废进行中的静默刷新
    _refreshToken++;

    currentChannel.value = channel;
    currentChannel.refresh();
    connectionChannelName.value = channel.name;
    connectionLineIndex.value = channel.currentUrlIndex;
    connectionLineCount.value = channel.urls.length;
    connectionPhase.value = LiveConnectionPhase.connecting;

    // ===== 切换频道时重新调度 EPG 边界定时器（不重新加载 EPG） =====
    _scheduleEpgBoundaryTimer();
    _startupPlaySeq = playSeq;

    try {
      final config = currentConfig.value;
      final httpHeaders = <String, String>{};
      if (config?.ua != null && config!.ua!.isNotEmpty) {
        httpHeaders['User-Agent'] = config.ua!;
      }

      final Map<String, String> extras = {};
      extras.addAll(_buffer);
      extras['video-sync'] = PlayerPref.videoSync;
      extras['hwdec'] = PlayerPref.hardwareDecoding;
      if (Platform.isAndroid) {
        extras['ao'] = PlayerPref.audioOutput;
      }
      final autosync = PlayerPref.autosync;
      if (autosync != '0') {
        extras['autosync'] = autosync;
      }

      var attempt = 0;
      final started = await _startupRunner.run(
        channel,
        headers: httpHeaders,
        isActive: () => playSeq == _playSeq,
        onLineAttempt: (lineIndex, lineCount) {
          if (playSeq != _playSeq) return;
          attempt++;
          connectionLineIndex.value = lineIndex;
          connectionLineCount.value = lineCount;
          currentChannel.refresh();
          if (attempt > 1) {
            connectionPhase.value = LiveConnectionPhase.switchingLine;
          }
        },
        open: (resolution) => _openLiveResolution(
          resolution,
          extras: extras,
          playSeq: playSeq,
        ),
      );
      if (playSeq != _playSeq) return;
      currentChannel.refresh();
      if (!started) {
        connectionPhase.value = LiveConnectionPhase.failed;
        SmartDialog.showToast('该频道不可用');
        return;
      }
      connectionPhase.value = LiveConnectionPhase.playing;
      userPaused.value = false;
    } catch (e) {
      if (playSeq == _playSeq) {
        connectionPhase.value = LiveConnectionPhase.failed;
        SmartDialog.showToast('播放失败: $e');
      }
    } finally {
      if (_startupPlaySeq == playSeq) {
        _startupPlaySeq = null;
      }
    }
  }

  Future<bool> _openLiveResolution(
    LiveLineResolution resolution, {
    required Map<String, String> extras,
    required int playSeq,
  }) async {
    final player = _player!;
    final monitor = LiveStartupMonitor(
      playing: player.stream.playing,
      position: player.stream.position,
      width: player.stream.width,
      height: player.stream.height,
      onPlaying: () {
        if (playSeq == _playSeq) {
          connectionPhase.value = LiveConnectionPhase.playing;
        }
      },
      onStarted: () {
        if (_startupPlaySeq == playSeq) {
          _startupPlaySeq = null;
        }
        if (playSeq == _playSeq) {
          connectionPhase.value = LiveConnectionPhase.playing;
        }
      },
    );
    try {
      await player.open(
        Media(
          resolution.url,
          httpHeaders: resolution.headers,
          extras: extras,
        ),
        play: false,
      );
      if (playSeq != _playSeq) return false;

      monitor.arm(
        playing: player.state.playing,
        position: player.state.position,
        width: player.state.width,
        height: player.state.height,
      );
      final earlyResult = monitor.result;
      if (earlyResult != null) return earlyResult;

      await player.play();
      if (playSeq != _playSeq) return false;

      return await monitor.wait(
            _startupTimeout,
            isActive: () => playSeq == _playSeq,
          ) &&
          playSeq == _playSeq;
    } catch (_) {
      return false;
    } finally {
      monitor.dispose();
    }
  }

  void _resetConnectionState() {
    connectionPhase.value = LiveConnectionPhase.idle;
    connectionChannelName.value = '';
    connectionLineIndex.value = 0;
    connectionLineCount.value = 0;
  }

  // ============================================================
  // EPG 相关方法
  // ============================================================

  /// 加载 EPG（异步，失败不影响直播）
  /// 只在首次进入 + 切换配置 + 跨天时调用
  Future<void> _loadEpg(LiveConfig config) async {
    if (config.epg == null || config.epg!.isEmpty) {
      epgMap.clear();
      epgError.value = '';
      _epgLoadDate = null;
      return;
    }

    epgLoading.value = true;
    epgError.value = '';

    try {
      final map = await LiveEpgService.load(
        configKey: config.key,
        url: config.epg!,
      );
      epgMap.assignAll(map);
      epgError.value = '';

      // 记录本次加载成功的日期，用于跨天检测
      _epgLoadDate = DateTime.now();

      // EPG 加载完成后，调度边界定时器
      _scheduleEpgBoundaryTimer();
    } catch (e) {
      epgError.value = '节目单加载失败';
    } finally {
      epgLoading.value = false;
    }
  }

  /// 调度节目边界定时器
  ///
  /// 策略：只在"当前节目结束 + 1 秒"时触发一次刷新，
  /// 触发后递归调度下一个节目的边界。
  /// 这样节目切换时立即更新，其他时间零刷新。
  ///
  /// 跨天处理：
  ///   当 currentProgramme == null 时，检查 _epgLoadDate 是否是今天。
  ///   如果不是今天，说明 EPG 数据已过期（跨天了），自动重新加载。
  ///   否则直接 return（比如 EPG 本身就没有当前节目，无需重新加载）。
  ///
  /// 注意：此方法只做内存操作，不下载、不解析 EPG（除非跨天触发 _loadEpg）
  void _scheduleEpgBoundaryTimer() {
    _cancelEpgBoundaryTimer();

    final programme = currentProgramme;
    if (programme == null) {
      // 跨天检测
      // 当前无节目 → 可能是 EPG 过期（跨天），尝试重新加载
      _tryReloadEpgIfCrossDay();
      return;
    }

    final now = DateTime.now();
    final stop = programme.stop;
    if (stop.isBefore(now)) return;

    // 距离节目结束的时长 + 1 秒缓冲
    final delay = stop.difference(now) + const Duration(seconds: 1);

    _epgBoundaryTimer = Timer(delay, () {
      if (epgMap.isNotEmpty) {
        // 触发监听者重算 currentProgramme
        epgMap.refresh();
      }
      // 递归调度下一个节目的边界
      _scheduleEpgBoundaryTimer();
    });
  }

  /// 跨天时重新加载 EPG
  ///
  /// 触发条件（全部满足）：
  ///   1. 当前没有正在播放的节目（currentProgramme == null）
  ///   2. _epgLoadDate 不为 null（说明之前成功加载过 EPG）
  ///   3. _epgLoadDate 的日期 != 今天（说明跨天了）
  ///   4. 当前配置有 EPG 地址
  ///
  /// 满足时调用 _loadEpg 重新加载，加载完成后会重新调度定时器。
  void _tryReloadEpgIfCrossDay() {
    final loaded = _epgLoadDate;
    if (loaded == null) return;

    final now = DateTime.now();
    final isCrossDay =
        loaded.year != now.year ||
        loaded.month != now.month ||
        loaded.day != now.day;
    if (!isCrossDay) return;

    final config = currentConfig.value;
    if (config == null || config.epg == null || config.epg!.isEmpty) return;

    // 防止并发重复加载
    if (epgLoading.value) return;

    _loadEpg(config);
  }

  void _cancelEpgBoundaryTimer() {
    _epgBoundaryTimer?.cancel();
    _epgBoundaryTimer = null;
  }

  // ============================================================
  // 全屏控制
  // ============================================================
  //
  // 设计说明（重要）：
  //   之前全屏是 Overlay.insert(OverlayEntry)，会跟 Navigator route 形成
  //   "两套窗口系统"，导致 PopupMenuButton / showModalBottomSheet 弹出的
  //   浮层被覆盖（点不到）。
  //   现在改为 Navigator.push 一个全屏 PageRoute，跟视频详情页一致：
  //   - PopupMenu、showModalBottomSheet、返回键全部天然工作
  //   - viewPadding 由 route 自然上报，不需要快照 MediaQuery
  //   - 移动端不做 EnterNativeFullscreen（那是 iOS 原生全屏，会让
  //     viewPadding 归零，刘海安全区失效）。视频详情页也是这么做的。

  Future<void> enterFullScreen(BuildContext context) async {
    if (isFullScreen.value) return;

    // ===== 系统层进入全屏 =====
    if (PlatformUtils.isDesktop) {
      // 桌面端：窗口全屏 + 原生全屏
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
      await windowManager.setFullScreen(true);
      await Future.delayed(const Duration(milliseconds: 100));
      try {
        await _mediaKitChannel.invokeMethod('Utils.EnterNativeFullscreen');
      } catch (_) {}
    } else {
      // 移动端：与视频详情页保持一致——只隐藏系统栏 + 改方向
      // 不调 EnterNativeFullscreen（会触发 iOS 原生全屏，
      // 导致 viewPadding 归零，刘海安全区失效）
      hideSystemBar();
      await landscapeLeftMode();
    }

    // ===== 先更新状态，再 push =====
    enterAppFullscreen(FullscreenOwner.live);
    if (Get.isRegistered<GlobalPlayerOverlayController>()) {
      Get.find<GlobalPlayerOverlayController>().enterExclusiveMedia(
        'live-fullscreen',
      );
    }
    // 全屏页里的 LivePlayerView 读取 isFullScreen.value 判断
    // 是否显示锁屏/截图/旋转按钮，所以必须在 push 前设置
    isFullScreen.value = true;
    showControls();

    // ===== push 全屏页 =====
    // 用 PageRouteBuilder + opaque + 零过渡时间，
    // 避免视觉闪烁。push 到当前 Navigator 栈，
    // 之后 PopupMenu 等浮层天然在其之上。
    final navigator = Navigator.of(context);
    navigator.push(
      PageRouteBuilder(
        opaque: true,
        barrierDismissible: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => const _FullScreenLivePage(),
      ),
    );
  }

  /// 用户主动退出全屏（点击"退出全屏"按钮 / 双击）
  ///
  /// 只负责 pop；状态恢复统一在 [_onFullScreenPopped] 里做，
  /// 这样无论用户是点击按钮还是用系统返回键 pop，都走同一路径。
  Future<void> exitFullScreen() async {
    if (!isFullScreen.value) return;
    final navigator = Navigator.of(Get.context!);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  /// 全屏页被 pop 后的统一回调
  ///
  /// 由 _FullScreenLivePage 的 PopScope 触发。
  /// 做两件事：
  ///   1. 立即置 isFullScreen = false（防止重入 exitFullScreen）
  ///   2. 恢复系统状态（系统栏 / 方向 / 桌面窗口）
  void onFullScreenPopped() {
    exitAppFullscreen(FullscreenOwner.live);
    if (Get.isRegistered<GlobalPlayerOverlayController>()) {
      Get.find<GlobalPlayerOverlayController>().leaveExclusiveMedia(
        'live-fullscreen',
      );
    }
    if (!isFullScreen.value) return;

    // 立即置位，防止 exitFullScreen 重入造成二次 pop
    isFullScreen.value = false;

    // 退出全屏时自动解锁（避免解锁按钮残留在窗口模式）
    if (controlsLock.value) {
      controlsLock.value = false;
    }

    // 恢复系统状态
    if (PlatformUtils.isDesktop) {
      try {
        _mediaKitChannel.invokeMethod('Utils.ExitNativeFullscreen');
      } catch (_) {}
      windowManager.setFullScreen(false);
      windowManager.setTitleBarStyle(TitleBarStyle.normal);
    } else {
      showSystemBar();
      portraitUpMode();
    }

    showControls();
  }

  Future<void> toggleFullScreen(BuildContext context) async {
    if (isFullScreen.value) {
      await exitFullScreen();
    } else {
      await enterFullScreen(context);
    }
  }

  // ============================================================
  // 画面比例切换
  // ============================================================

  void setVideoFit(VideoFitType fit) {
    videoFit.value = fit;
  }

  // ============================================================
  // 频道 Logo
  // ============================================================

  /// 解析指定频道的 Logo URL
  ///
  /// - 未配置 logo 模板 → null
  /// - 模板无占位符 → 原样返回模板
  /// - 模板含 {频道名} / {name} → 替换为归一化 + URL 编码后的频道名
  String? logoUrlFor(LiveChannel channel) {
    final template = currentConfig.value?.logo;
    return ChannelLogoService.resolve(
      template: template,
      channelName: channel.name,
    );
  }

  /// 当前频道的 Logo URL
  String? get currentLogoUrl {
    final ch = currentChannel.value;
    if (ch == null) return null;
    return logoUrlFor(ch);
  }

  // ============================================================
  // 工具
  // ============================================================

  String formatDuration(Duration duration) {
    if (duration.inMilliseconds <= 0) return '00:00';
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

// ============================================================
// 全屏页面
// ============================================================
//
// 使用 Navigator.push 的 PageRoute 承载全屏播放器，
// 而不是 Overlay.insert(OverlayEntry)。
//
// 原因：
//   Navigator.rearrange() 只重排它自己创建的 route entries，
//   手动 insert 的 OverlayEntry 会被排在 route entries 之前，
//   导致 route 内的 PopupMenu / showModalBottomSheet 被覆盖（点不到）。
//   改成 PageRoute 后，全屏本身就是一个 route，
//   浮层天然在其之上。
//
// 生命周期：
//   页面被 pop 时触发 PopScope.onPopInvokedWithResult，
//   由 LiveController.onFullScreenPopped() 统一恢复系统状态。
class _FullScreenLivePage extends StatelessWidget {
  const _FullScreenLivePage();

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<LiveController>(tag: 'live');
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          ctrl.onFullScreenPopped();
        }
      },
      child: Material(
        color: Colors.black,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: true,
          removeLeft: true,
          removeRight: true,
          child: const LivePlayerView(isFullScreen: true),
        ),
      ),
    );
  }
}
