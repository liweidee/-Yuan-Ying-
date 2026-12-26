// lib/plugin/pl_player/engine/media_kit_engine.dart
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';
import 'package:media_kit/media_kit.dart' show MPVLogLevel;
import 'package:hive_ce/hive.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:easy_debounce/easy_throttle.dart';

import 'package:yuanying/common/assets.dart';
import 'package:yuanying/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:yuanying/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:yuanying/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:yuanying/http/browser_ua.dart';
import 'package:yuanying/http/loading_state.dart';
import 'package:yuanying/plugin/pl_player/models/data_source.dart';
import 'package:yuanying/plugin/pl_player/models/data_status.dart';
import 'package:yuanying/plugin/pl_player/models/double_tap_type.dart';
import 'package:yuanying/plugin/pl_player/models/duration.dart';
import 'package:yuanying/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:yuanying/plugin/pl_player/models/play_repeat.dart';
import 'package:yuanying/plugin/pl_player/models/play_status.dart';
import 'package:yuanying/plugin/pl_player/models/picture_adjust.dart';
import 'package:yuanying/plugin/pl_player/models/video_fit_type.dart';
import 'package:yuanying/plugin/pl_player/player_pref.dart';
import 'package:yuanying/plugin/pl_player/utils/battery_state_policy.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart';
import 'package:yuanying/utils/device_utils.dart';
import 'package:yuanying/utils/duration_utils.dart';
import 'package:yuanying/utils/extension/box_ext.dart';
import 'package:yuanying/utils/extension/num_ext.dart';
import 'package:yuanying/utils/feed_back.dart';
import 'package:yuanying/utils/image_utils.dart';
import 'package:yuanying/utils/path_utils.dart';
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/utils/theme_utils.dart';
import 'package:yuanying/utils/utils.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/core/routes/app_pages.dart';

import 'package:canvas_danmaku/canvas_danmaku.dart';

import 'i_player_engine.dart';

typedef PlayCallback = Future<void>? Function();

/// media_kit 播放器引擎实现
class MediaKitEngine implements IPlayerEngine {
  // ============================================================
  // 1. 私有成员
  // ============================================================
  Player? _videoPlayerController;
  VideoController? _videoController;

  final playerStatus = PlPlayerStatus(PlayerStatus.playing);
  final Rx<DataStatus> dataStatus = Rx(DataStatus.none);

  Duration position = Duration.zero;
  final RxInt positionSeconds = 0.obs;

  Duration sliderPosition = Duration.zero;
  final RxInt sliderPositionSeconds = 0.obs;
  final Rx<Duration> sliderTempPosition = Rx(Duration.zero);

  final Rx<Duration> duration = Rx(Duration.zero);
  final Rx<Duration> buffered = Rx(Duration.zero);
  final RxInt bufferedSeconds = 0.obs;
  StreamSubscription<Duration>? _durationSubscription;

  bool _isDisposed = false;
  bool _skipEndTriggered = false;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = PlayerPref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = PlayerPref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? PlayerPref.desktopVolume : 1.0,
  );
  final setSystemBrightness = PlayerPref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;
  final RxBool showControls = false.obs;
  final RxBool showBrightnessStatus = false.obs;
  final RxBool longPressStatus = false.obs;
  final RxBool controlsLock = false.obs;
  final RxBool isFullScreen = false.obs;

  bool _isVertical = false;
  final Rx<VideoFitType> videoFit = Rx(VideoFitType.contain);
  @override
  final Rx<PictureAdjust> pictureAdjust = PlayerPref.pictureAdjust.obs;
  late final RxBool continuePlayInBackground =
      PlayerPref.continuePlayInBackground.obs;
  final RxBool isSliderMoving = false.obs;

  final RxBool onlyPlayAudio = false.obs;

  final RxInt skipStartDuration = 0.obs;
  final RxInt skipEndDuration = 0.obs;

  // ===== 轨道数据 =====
  final RxList<AudioTrack> availableAudioTracks = <AudioTrack>[].obs;
  final RxList<VideoTrack> availableVideoTracks = <VideoTrack>[].obs;
  final RxList<SubtitleTrack> availableSubtitleTracks = <SubtitleTrack>[].obs;

  final Rx<AudioTrack?> currentAudioTrack = Rx<AudioTrack?>(null);
  final Rx<VideoTrack?> currentVideoTrack = Rx<VideoTrack?>(null);
  final Rx<SubtitleTrack?> currentSubtitleTrack = Rx<SubtitleTrack?>(null);

  // ===== 电池电量 =====
  final RxString batteryLevel = '--'.obs;
  final Battery _battery = Battery();
  StreamSubscription<BatteryState>? _batterySubscription;
  Timer? _batteryTimer;

  /// 根据当前状态（是否全屏 + 是否显示电池图标）同步电池监听的启停。
  ///
  /// 电池图标只在 UI 层 `isFullScreen && PlayerPref.showBatteryLevel`
  /// 为真时展示，因此监听与轮询也只在该条件下运行，避免无谓开销。
  void _syncBatteryListener() {
    final shouldRun = BatteryStatePolicy.shouldMonitor(
      isFullScreen: isFullScreen.value,
      batteryPosition: PlayerPref.batteryPosition,
    );
    if (shouldRun) {
      unawaited(_startBatteryListener());
    } else {
      _stopBatteryListener();
    }
  }

  @override
  Future<void> syncBatteryState() async {
    final shouldRun = BatteryStatePolicy.shouldMonitor(
      isFullScreen: isFullScreen.value,
      batteryPosition: PlayerPref.batteryPosition,
    );
    if (shouldRun) {
      await _startBatteryListener();
    } else {
      _stopBatteryListener();
    }
  }

  Future<void> _startBatteryListener() async {
    // 幂等：已在运行时直接复用，避免重复订阅造成泄漏
    if (_batterySubscription == null) {
      _batterySubscription = _battery.onBatteryStateChanged.listen((_) {
        _updateBatteryLevel();
      });
    }
    // 立即刷新一次，避免等待 30s 才显示
    await _updateBatteryLevel();
    if (!BatteryStatePolicy.shouldMonitor(
      isFullScreen: isFullScreen.value,
      batteryPosition: PlayerPref.batteryPosition,
    )) {
      _stopBatteryListener();
      return;
    }

    // battery_plus 的 onBatteryStateChanged 不随电量百分比变化触发，
    // 必须定时轮询，否则电量数字永远停在首次读取值
    if (_batteryTimer == null) {
      _batteryTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        _updateBatteryLevel();
      });
    }
  }

  void _stopBatteryListener() {
    _batterySubscription?.cancel();
    _batterySubscription = null;
    _batteryTimer?.cancel();
    _batteryTimer = null;
  }

  /// 更新电池电量
  Future<void> _updateBatteryLevel() async {
    if (_isDisposed) return; // 已销毁则丢弃异步回调
    try {
      final level = await _battery.batteryLevel;
      batteryLevel.value = '$level%';
    } catch (_) {
      batteryLevel.value = '--%';
    }
  }

  bool _autoPlay = false;

  String? _vodId;
  String? get vodId => _vodId;

  int? _width;
  int? _height;

  // 响应式宽高
  final RxInt _videoWidth = 0.obs;
  final RxInt _videoHeight = 0.obs;

  // 帧率（mpv estimated-vf-fps）
  final RxDouble _videoFps = 0.0.obs;
  bool _isObservingFps = false;

  // 下载速度
  final RxDouble _downloadSpeed = 0.0.obs;
  Timer? _speedTimer;
  Duration _lastBuffered = Duration.zero;
  DateTime _lastSpeedTime = DateTime.now();

  @override
  RxInt get videoWidth => _videoWidth;

  @override
  RxInt get videoHeight => _videoHeight;

  @override
  RxDouble get downloadSpeed => _downloadSpeed;

  @override
  RxDouble get videoFps => _videoFps;

  // ============================================================
  // 媒体详细信息（media_kit 1.2.6）
  //
  // 说明：
  //   - media_kit 无容器格式 / 总码率 / 文件大小的公开 API，返回 null
  //   - state.track 在 auto 模式下是虚拟轨道，codec 全 null；
  //     真实数据在 state.tracks 列表里，前两项通常是 id='auto' / id='no'
  //     的虚拟项，必须过滤掉
  // ============================================================

  VideoTrack? get _realVideoTrack {
    final tracks = _videoPlayerController?.state.tracks.video;
    if (tracks == null) return null;
    for (final t in tracks) {
      if (t.id != 'auto' &&
          t.id != 'no' &&
          t.codec != null &&
          t.codec!.isNotEmpty) {
        return t;
      }
    }
    return null;
  }

  AudioTrack? get _realAudioTrack {
    final tracks = _videoPlayerController?.state.tracks.audio;
    if (tracks == null) return null;
    for (final t in tracks) {
      if (t.id != 'auto' &&
          t.id != 'no' &&
          t.codec != null &&
          t.codec!.isNotEmpty) {
        return t;
      }
    }
    return null;
  }

  @override
  String? get mediaFormat => null;

  @override
  int? get mediaBitRate => null;

  @override
  int? get mediaFileSize => null;

  @override
  String? get videoCodec => _realVideoTrack?.codec;

  @override
  String? get audioCodec => _realAudioTrack?.codec;

  @override
  double? get audioBitrate {
    final br = _videoPlayerController?.state.audioBitrate;
    return (br != null && br > 0) ? br : null;
  }

  @override
  int? get audioSampleRate {
    final sr =
        _realAudioTrack?.samplerate ??
        _videoPlayerController?.state.audioParams.sampleRate;
    return (sr != null && sr > 0) ? sr : null;
  }

  @override
  int? get audioChannels {
    final ch =
        _realAudioTrack?.channelscount ??
        _videoPlayerController?.state.audioParams.channelCount;
    return (ch != null && ch > 0) ? ch : null;
  }

  @override
  List<String> get audioTrackNames {
    final tracks = _videoPlayerController?.state.tracks.audio;
    if (tracks == null) return const [];
    final result = <String>[];
    var idx = 0;
    for (final t in tracks) {
      if (t.id == 'auto' || t.id == 'no') continue;
      idx++;
      var name = (t.title ?? '').trim();
      if (name.isEmpty) name = (t.language ?? '').trim();
      if (name.isEmpty) name = '音轨 $idx';
      result.add(name);
    }
    return result;
  }

  @override
  List<String> get subtitleTrackNames {
    final tracks = _videoPlayerController?.state.tracks.subtitle;
    if (tracks == null) return const [];
    final result = <String>[];
    var idx = 0;
    for (final t in tracks) {
      if (t.id == 'auto' || t.id == 'no') continue;
      idx++;
      var name = (t.title ?? '').trim();
      if (name.isEmpty) name = (t.language ?? '').trim();
      if (name.isEmpty) name = '字幕 $idx';
      result.add(name);
    }
    return result;
  }

  late DataSource dataSource;

  Timer? _timer;
  StreamSubscription<Duration>? _subForSeek;
  StreamSubscription<Duration>? _durationSubscriptionForSkip;

  Box setting = Hive.box('app_settings');
  Box video = Hive.box('video_settings');

  Player? get videoPlayerController => _videoPlayerController;
  VideoController? get videoController => _videoController;

  double get playbackSpeed => _playbackSpeed.value;
  double get longPressSpeed => _longPressSpeed.value;
  bool get isVertical => _isVertical;
  bool get isFileSource => dataSource is FileSource;

  /// 静音状态
  bool _isMuted = false;

  final RxBool _isDesktopPip = false.obs;
  bool get isDesktopPip => _isDesktopPip.value;
  bool get showPreview => false;
  bool get enableBlock => false;
  bool get showViewPoints => false;
  bool get showDmChart => false;
  bool get isAnim => false;

  late Rect _lastWindowBounds;
  late final Map<String, ui.Image?> previewCache = {};
  late final RxBool _showPreview = false.obs;
  late final previewIndex = RxnInt();

  late final RxBool flipX = false.obs;
  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  late final RxBool enableShowDanmaku = PlayerPref.enableShowDanmaku.obs;
  dynamic danmakuController;
  bool showDanmaku = true;
  late final RxDouble danmakuOpacity = PlayerPref.danmakuOpacity.obs;

  late final bool autoPiP = PlayerPref.autoPiP;
  bool get isPipMode => _isDesktopPip.value;

  late final showWindowTitleBar = PlayerPref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;

  Future<void> setAlwaysOnTop(bool value) {
    isAlwaysOnTop.value = value;
    return windowManager.setAlwaysOnTop(value);
  }

  @override
  bool get enableTapDm => PlayerPref.enableTapDm;

  // ===== 字幕 =====
  late double subtitleFontScale = PlayerPref.subtitleFontScale;
  late double subtitleFontScaleFS = PlayerPref.subtitleFontScaleFS;
  late int subtitlePaddingH = PlayerPref.subtitlePaddingH;
  late int subtitlePaddingB = PlayerPref.subtitlePaddingB;
  late double subtitleBgOpacity = PlayerPref.subtitleBgOpacity;
  late double subtitleStrokeWidth = PlayerPref.subtitleStrokeWidth;
  late int subtitleFontWeight = PlayerPref.subtitleFontWeight;

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
    );
  }

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        30 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  @override
  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    putSubtitleSettings();
  }

  // ===== 直播检测（mpv 无直接 API，通过 duration 判断）=====
  final RxBool isLive = false.obs;

  // ===== 媒体详情（mpv 不支持，保留占位）=====
  final Rxn<dynamic> mediaInfo = Rxn<dynamic>();

  // ===== 字幕文本（mpv 不支持扩展回调，保留占位）=====
  final Rxn<String> currentSubtitleText = Rxn<String>();

  @override
  void record(String? path) {
    // media_kit 通过 mpv 命令支持录制，但需走 NativePlayer.command
    // 此处保留占位，如需要可后续通过 mpv 命令实现
    debugPrint('[MediaKitEngine] record 未实现: $path');
  }

  @override
  void setExternalAudio(String? url) {
    // media_kit 通过 `setAudioTrack` 配合 Media 构造实现
    // 暂不提供，保留占位
    debugPrint('[MediaKitEngine] setExternalAudio 未实现: $url');
  }

  // ===== 配置 =====
  late List<double> speedList = PlayerPref.speedList;
  late bool enableAutoLongPressSpeed = PlayerPref.enableAutoLongPressSpeed;
  late final showControlDuration = PlayerPref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);

  late final showFSActionItem = PlayerPref.showFSActionItem;
  late final enableShrinkVideoSize = PlayerPref.enableShrinkVideoSize;
  late final darkVideoPage = PlayerPref.darkVideoPage;
  late final enableSlideVolumeBrightness =
      PlayerPref.enableSlideVolumeBrightness;
  late final enableSlideFS = PlayerPref.enableSlideFS;
  late final enableDragSubtitle = PlayerPref.enableDragSubtitle;
  late final fastForBackwardDuration = Duration(
    seconds: PlayerPref.fastForBackwardDuration,
  );

  late final preInitPlayer = PlayerPref.preInitPlayer;
  late final showSeekPreview = PlayerPref.showSeekPreview;
  late final showFsScreenshotBtn = PlayerPref.showFsScreenshotBtn;
  late final showFsLockBtn = PlayerPref.showFsLockBtn;
  late final keyboardControl = PlayerPref.keyboardControl;
  late final uiScale = PlayerPref.uiScale;

  late final bool autoEnterFullScreen = PlayerPref.autoEnterFullScreen;
  late final bool autoExitFullscreen = PlayerPref.autoExitFullscreen;
  late final bool autoPlayEnable = PlayerPref.autoPlayEnable;
  late final bool enableVerticalExpand = PlayerPref.enableVerticalExpand;
  late final bool pipNoDanmaku = PlayerPref.pipNoDanmaku;
  late final bool tempPlayerConf = PlayerPref.tempPlayerConf;

  late final bool enableHeart = false;
  // 改成 getter，每次读时重新计算，避免修改硬解设置后不生效
  String get hwdec => PlayerPref.enableHA ? PlayerPref.hardwareDecoding : 'no';

  final RxInt progressType = PlayerPref.btmProgressBehavior.obs;
  late final bool enableQuickDouble = PlayerPref.enableQuickDouble;
  late final bool fullScreenGestureReverse =
      PlayerPref.fullScreenGestureReverse;

  late final bool isRelative = PlayerPref.useRelativeSlide;
  late final num offset = isRelative
      ? PlayerPref.sliderDuration / 100
      : PlayerPref.sliderDuration * 1000;

  num get sliderScale =>
      isRelative ? duration.value.inMilliseconds * offset : offset;

  late PlayRepeat playRepeat = PlayRepeat.values[PlayerPref.playRepeat];

  bool _processing = false;
  bool get processing => _processing;

  // ---- 音量指示器 ----
  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;
  double get maxVolume => PlatformUtils.isDesktop ? PlayerPref.maxVolume : 1.0;

  // ---- 手势相关 ----
  bool? cancelSeek;
  bool? hasToast;

  // ---- 长按定时器 ----
  Timer? _longPressTimer;

  // ---- 其它 ----
  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  // ---- 方向监听 ----
  DeviceOrientation? _orientation;
  late final checkIsAutoRotate =
      Platform.isAndroid && mode != FullScreenMode.gravity;
  StreamSubscription<OrientationParams>? _orientationListener;
  bool visible = true;
  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode =
      FullScreenMode.values[PlayerPref.fullScreenMode];
  late final horizontalScreen = PlayerPref.horizontalScreen;
  late final removeSafeArea = PlayerPref.removeSafeArea;

  // ---- 弹窗 ----
  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;
  bool tripling = false;
  bool _fsProcessing = false;
  var _prefFit = VideoFitType.values[PlayerPref.cacheVideoFit];

  // ============================================================
  // 2. 构造函数 & init()
  // ============================================================
  MediaKitEngine();

  @override
  Future<void> init() async {
    _isDisposed = false;
    // 电池监听改为懒启动：仅在进入全屏且开启显示电池图标时启动，
    // 见 _syncBatteryListener / _startBatteryListener。
    if (PlatformUtils.isMobile) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? PlayerPref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }
  }

  // ============================================================
  // 3. 原有私有方法
  // ============================================================
  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    // TODO: 暂不支持方向切换
    return;
  }

  Future<Player> _initPlayer() async {
    assert(_videoPlayerController == null);

    final player = Player(
      configuration: PlayerConfiguration(
        // logLevel: kDebugMode ? MPVLogLevel.warn : MPVLogLevel.error,
        logLevel: kDebugMode ? MPVLogLevel.error : MPVLogLevel.error,
        libass: false,
      ),
    );

    if (PlatformUtils.isMobile) {
      await player.setVolume(PlayerPref.playerVolume.toDouble());
    } else {
      await player.setVolume(volume.value * 100);
    }

    _videoController = VideoController(player as dynamic);
    _startListeners(player);
    return player;
  }

  // 说明：去掉 _buffer 缓存。每次开新视频时重新读取 PlayerPref，
  //      让用户修改缓冲设置后能立即在下一个视频生效。
  Map<String, String> _initBuffer() {
    final bufSec = PlayerPref.bufferSec * _playbackSpeed.value;
    final bufSiz = (PlayerPref.bufferSize * 0x100000).toStringAsFixed(0);
    return {
      'cache': 'yes',
      'cache-secs': bufSec.toStringAsFixed(3),
      'demuxer-hysteresis-secs': (bufSec / 1.5).toStringAsFixed(3),
      'demuxer-max-bytes': bufSiz,
      'demuxer-max-back-bytes': bufSiz,
    };
  }

  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
  ) async {
    // 如果已经销毁，直接返回
    if (_isDisposed) return;

    isBuffering.value = false;
    buffered.value = Duration.zero;
    position = Duration.zero;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      player = await _initPlayer();
      if (_isDisposed) {
        _removeListeners();
        player.dispose();
        player = null;
        _videoController = null;
        return;
      }
      _videoPlayerController = player;
    }

    final Map<String, String> extras = {};

    if (dataSource is FileSource) {
      extras['cache'] = 'no';
    } else {
      extras.addAll(_initBuffer()); // 直接调用，不复用缓存
    }

    extras['video-sync'] = PlayerPref.videoSync;
    if (Platform.isAndroid) {
      extras['ao'] = PlayerPref.audioOutput;
    }
    final autosync = PlayerPref.autosync;
    if (autosync != '0') {
      extras['autosync'] = autosync;
    }
    if (hwdec != null) {
      extras['hwdec'] = hwdec!;
    }

    final Map<String, String> httpHeaders = _sanitizeHeaders(
      dataSource.headers,
    );
    // 每次 open 都覆盖缓存，空 headers 必须清掉上一集，不能复用旧值。
    _cachedHeaders = httpHeaders.isEmpty ? null : Map.from(httpHeaders);

    debugPrint('[media_kit] httpHeader names: ${httpHeaders.keys.toList()}');
    debugPrint('[media_kit] videoSource: ${dataSource.videoSource}');

    final String? audioUrl = dataSource.audioSource;

    // ===== 每次 open 前清空 mpv 全局头，避免上一集残留污染本集 =====
    // 背景：mpv 的 referrer/user-agent/http-header-fields 是全局属性，
    // 一旦设置就持续生效。播放 DASH 源后切到非 DASH 源时，若不清理，
    // 残留的 B 站 Referer 会导致新源 CDN 返回 403。
    // 清理后：
    //   - 非 DASH 源：仅 Media.httpHeaders 生效，与原逻辑完全等价
    //   - DASH 源：referrer/user-agent 随后被重新设置（见下），供 audio-add 使用
    if (player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      try {
        await nativePlayer.setProperty('referrer', '');
        await nativePlayer.setProperty('user-agent', '');
        await nativePlayer.setProperty('http-header-fields', '');
      } catch (e) {
        debugPrint('[media_kit] 清理全局 headers 失败: $e');
      }
    }

    // ===== 仅 DASH 时设置 referrer/user-agent（供 audio-add 命令复用）=====
    // 注意：http-header-fields 不在这里设置！
    // 主视频请求的请求头必须走 Media.httpHeaders（与原逻辑完全一致），
    // audio-add 请求会复用 open 时设置的 http-header-fields，
    // 因此这里只需补 referrer/user-agent 即可。
    if (audioUrl != null &&
        audioUrl.isNotEmpty &&
        player.platform is NativePlayer) {
      final nativePlayer = player.platform as NativePlayer;
      try {
        final referer = _findHeader(httpHeaders, 'Referer');
        if (referer != null) {
          await nativePlayer.setProperty('referrer', referer);
        }
        final ua = _findHeader(httpHeaders, 'User-Agent');
        if (ua != null) {
          await nativePlayer.setProperty('user-agent', ua);
        }
      } catch (e) {
        debugPrint('[media_kit] 设置 referrer/user-agent 失败: $e');
      }
    }

    await player.open(
      Media(
        dataSource.videoSource,
        start: seekTo,
        extras: extras,
        httpHeaders: httpHeaders,
      ),
      play: false,
    );
    await _applyPictureAdjust(player, pictureAdjust.value);

    // ===== 外挂音频挂载 =====
    if (audioUrl != null && audioUrl.isNotEmpty) {
      try {
        await player.setAudioTrack(AudioTrack.uri(audioUrl));
        debugPrint('[media_kit] AudioTrack.uri 挂载成功');
      } catch (e) {
        debugPrint('[media_kit] AudioTrack.uri 挂载失败: $e');
      }
    }

    if (onlyPlayAudio.value) {
      _applyOnlyPlayAudioToPlayer();
    }
  }

  Map<String, String>? _cachedHeaders;

  // cache-speed 观察状态
  bool _isObservingCacheSpeed = false;

  Map<String, String> _sanitizeHeaders(Map<String, String>? raw) {
    if (raw == null) return {};
    final cleaned = <String, String>{};
    for (final e in raw.entries) {
      final v = e.value.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
      if (v.isNotEmpty) cleaned[e.key] = v;
    }
    return cleaned;
  }

  String? _findHeader(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == lower) return e.value;
    }
    return null;
  }

  void _initVideoFit() {
    if (_prefFit == VideoFitType.fill && _isVertical) {
      videoFit.value = VideoFitType.contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
    _syncBatteryListener();
  }

  bool get _isCompleted =>
      videoPlayerController!.state.completed ||
      (duration.value - position).inMilliseconds <= 50;

  void _cancelSubForSeek() {
    if (_subForSeek != null) {
      _subForSeek!.cancel();
      _subForSeek = null;
    }
  }

  void _removeListeners() {
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  void _updateTracks() {
    final player = _videoPlayerController;
    if (player == null) return;

    // ===== 音轨过滤 =====
    // media_kit 的 state.tracks.audio 前两项是 id='auto' / id='no' 的虚拟项，
    // codec / title / language 全为 null，不是真实可播放的音轨。
    // 必须过滤掉，否则：
    //   1. 设置页「音轨选择」弹窗会把 auto/no 当普通音轨列出
    //      （顶部已有独立的"自动选择"和"关闭音轨"，造成重复）
    //   2. 底部栏「音轨」按钮的"多音轨"判定会误判（单音轨也会算成 3 条）
    //   3. 真实音轨无 title 时，fallback 到"音轨 N"的编号错乱（从 3 开始）
    // 注：currentAudioTrack.value 仍从 player.state.track.audio 读，
    //    它是"当前激活"的轨道，可以是 auto / no，需要保留；
    //    UI 层通过 currentAudioIndex 的 -2 / -3 特判来区分。
    final newAudio = player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final newVideo = player.state.tracks.video;
    final newSubtitle = player.state.tracks.subtitle
        .where((track) => _isValidSubtitleTrack(track))
        .toList();

    if (!_listEquals(availableAudioTracks, newAudio)) {
      availableAudioTracks.assignAll(newAudio);
    }
    if (!_listEquals(availableVideoTracks, newVideo)) {
      availableVideoTracks.assignAll(newVideo);
    }
    if (!_listEquals(availableSubtitleTracks, newSubtitle)) {
      availableSubtitleTracks.assignAll(newSubtitle);
    }

    currentAudioTrack.value = player.state.track.audio;
    currentVideoTrack.value = player.state.track.video;
    currentSubtitleTrack.value = player.state.track.subtitle;
  }

  void _updateVideoSize() {
    final state = _videoPlayerController?.state;
    if (state != null) {
      final w = state.width ?? 0;
      final h = state.height ?? 0;
      _width = w;
      _height = h;
      _videoWidth.value = w;
      _videoHeight.value = h;
      // 根据视频宽高推断是否竖屏
      if (w > 0 && h > 0) {
        _isVertical = h > w;
      }
    }
  }

  // ============================================================
  // 网速监控：优先使用 mpv cache-speed，失败时回退到 buffered 估算
  // ============================================================

  /// 启动网速监控。
  /// - 网络源：优先尝试 cache-speed 精确观察
  /// - 本地文件：不监控，网速置 0
  void _startSpeedMonitor() {
    _stopSpeedMonitor(); // 先清理旧状态

    // 本地文件无需网速
    if (dataSource is! NetworkSource) {
      _downloadSpeed.value = 0;
      _startFpsObserver();
      return;
    }

    // 尝试精确观察
    final observed = _tryStartCacheSpeedObserver();
    if (!observed) {
      // 观察失败 → 回退到 buffered 估算
      _startFallbackSpeedMonitor();
    }
    _startFpsObserver();
  }

  /// 尝试通过 NativePlayer.observeProperty('cache-speed') 获取精确网速。
  /// 返回 true 表示成功启动观察，false 表示需要回退。
  bool _tryStartCacheSpeedObserver() {
    final player = _videoPlayerController;
    if (player == null) return false;

    // Web 端或非 NativePlayer 不支持 observeProperty
    if (player.platform is! NativePlayer) {
      debugPrint('[MediaKitEngine] 非 NativePlayer，无法观察 cache-speed');
      return false;
    }

    if (_isObservingCacheSpeed) return true;

    try {
      final nativePlayer = player.platform as NativePlayer;
      nativePlayer.observeProperty('cache-speed', (value) async {
        if (value.isEmpty) return;
        try {
          // mpv 以 MPV_FORMAT_INT64 返回，observeProperty 转为字符串
          final bytesPerSecond = double.tryParse(value) ?? 0.0;
          _downloadSpeed.value = bytesPerSecond > 0 ? bytesPerSecond : 0.0;
        } catch (e) {
          debugPrint('[MediaKitEngine] cache-speed 解析失败: $e (raw: $value)');
        }
      });
      _isObservingCacheSpeed = true;
      debugPrint('[MediaKitEngine] cache-speed 观察已启动');
      return true;
    } catch (e) {
      debugPrint('[MediaKitEngine] cache-speed 观察失败: $e');
      return false;
    }
  }

  /// 停止网速监控（同时清理 cache-speed 观察和兜底计时器）
  void _stopSpeedMonitor() {
    // 停止 cache-speed 观察
    if (_isObservingCacheSpeed) {
      final player = _videoPlayerController;
      if (player != null && player.platform is NativePlayer) {
        try {
          (player.platform as NativePlayer).unobserveProperty('cache-speed');
        } catch (e) {
          // 属性可能未被观察，忽略
          debugPrint('[MediaKitEngine] unobserve cache-speed 忽略: $e');
        }
      }
      _isObservingCacheSpeed = false;
    }

    // 停止兜底计时器
    _speedTimer?.cancel();
    _speedTimer = null;

    _stopFpsObserver();
  }

  /// 兜底方案：基于 buffered 增量的估算（仅在 cache-speed 不可用时使用）
  void _startFallbackSpeedMonitor() {
    _lastBuffered = buffered.value;
    _lastSpeedTime = DateTime.now();
    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      final deltaSec = now.difference(_lastSpeedTime).inSeconds;
      if (deltaSec > 0) {
        final deltaBytes =
            (buffered.value.inMilliseconds - _lastBuffered.inMilliseconds) *
            1024 ~/
            8;
        _downloadSpeed.value = deltaBytes / deltaSec;
      }
      _lastBuffered = buffered.value;
      _lastSpeedTime = now;
    });
  }

  /// 启动 fps 观察（mpv estimated-vf-fps，media_kit 1.2.6 无直接 fps 字段）
  void _startFpsObserver() {
    final player = _videoPlayerController;
    if (player == null) return;
    if (player.platform is! NativePlayer) return;
    if (_isObservingFps) return;

    try {
      final nativePlayer = player.platform as NativePlayer;
      nativePlayer.observeProperty('estimated-vf-fps', (value) async {
        if (_isDisposed) return;
        final fps = double.tryParse(value) ?? 0.0;
        if (fps > 0 && fps < 1000) {
          _videoFps.value = fps;
        }
      });
      _isObservingFps = true;
      debugPrint('[MediaKitEngine] fps 观察已启动');
    } catch (e) {
      debugPrint('[MediaKitEngine] fps 观察失败: $e');
    }
  }

  /// 停止 fps 观察
  void _stopFpsObserver() {
    if (!_isObservingFps) return;
    final player = _videoPlayerController;
    if (player != null && player.platform is NativePlayer) {
      try {
        (player.platform as NativePlayer).unobserveProperty('estimated-vf-fps');
      } catch (_) {}
    }
    _isObservingFps = false;
    _videoFps.value = 0;
  }

  bool _isValidSubtitleTrack(SubtitleTrack track) {
    final id = track.id;
    if (id == null || id == '') return false;
    if (track.codec == 'unknown') return false;
    final title = track.title?.toLowerCase() ?? '';
    if (title.contains('hardcoded') || title.contains('burned')) return false;
    if (title.trim().isEmpty) return false;
    if (RegExp(r'^\d+$').hasMatch(title.trim())) return false;
    return true;
  }

  bool _listEquals<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null &&
        (mode == FullScreenMode.none || mode == FullScreenMode.gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == FullScreenMode.vertical ||
            (mode == FullScreenMode.auto && isVertical) ||
            (mode == FullScreenMode.ratio &&
                (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == DeviceOrientation.landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == DeviceOrientation.landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  void _startListeners(Player player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    _subscriptions = [
      stream.playing.listen((event) {
        WakelockPlus.toggle(enable: event);
        if (event) {
          playerStatus.value = PlayerStatus.playing;
        } else {
          playerStatus.value = PlayerStatus.paused;
        }
        for (final element in _statusListeners) {
          element(event ? PlayerStatus.playing : PlayerStatus.paused);
        }
      }),
      stream.completed.listen((event) {
        if (event) {
          playerStatus.value = PlayerStatus.completed;
          for (final element in _statusListeners) {
            element(PlayerStatus.completed);
          }
          // 仅在 playRepeat == pause（播完暂停）时自动退出全屏。
          // 原因：listOrder / listCycle / singleCycle 都会在 completed 后
          // 继续播放（切下一集或单集循环），此时引擎层退出全屏会与
          // 业务层 _handlePlayCompleted 的自动切集逻辑冲突，导致用户
          // 全屏状态下播完一集被强制退出全屏。
          // pause 模式下播完就是真"结束"，退出全屏符合 autoExitFullscreen 预期。
          if (PlayerPref.autoExitFullscreen &&
              isFullScreen.value &&
              playRepeat == PlayRepeat.pause) {
            triggerFullScreen(status: false);
          }
        }
      }),
      stream.position.listen((event) {
        position = event;
        updatePositionSecond();
        if (!isSliderMoving.value) {
          sliderPosition = event;
          updateSliderPositionSecond();
        }
        for (final element in _positionListeners) {
          element(event);
        }
        // ===== 跳过片尾 =====
        // 关键：不能 pause，否则 completed 事件不会触发，自动切集会失效。
        // 改为 seek 到末尾前 500ms，让播放器自然播完，走正常切集流程。
        final endSkip = skipEndDuration.value;
        if (endSkip > 0 && !_skipEndTriggered) {
          final total = duration.value.inSeconds;
          if (total > 0 && event.inSeconds >= total - endSkip) {
            if (playerStatus.isPlaying) {
              _skipEndTriggered = true;
              final nearEnd =
                  Duration(seconds: total) - const Duration(milliseconds: 500);
              if (event < nearEnd) {
                seekTo(nearEnd, isSeek: false);
                SmartDialog.showToast('已跳过片尾');
              }
            }
          }
        }

        if (_videoWidth.value == 0 || _videoHeight.value == 0) {
          _updateVideoSize();
        }
      }),
      stream.duration.listen((Duration event) {
        duration.value = event;
        // mpv 直播流 duration 通常为 0
        isLive.value = event == Duration.zero && playerStatus.value.isPlaying;
      }),
      stream.buffer.listen((Duration event) {
        buffered.value = event;
        updateBufferedSecond();
      }),
      stream.buffering.listen((bool event) {
        isBuffering.value = event;
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            debugPrint('${log.level}: ${log.prefix}: ${log.text}');
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        if (event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            event.startsWith('tcp: ffurl_read returned ')) {
          EasyThrottle.throttle(
            'controllerStream.error.listen',
            const Duration(milliseconds: 10000),
            () {
              Future.delayed(const Duration(milliseconds: 3000), () {
                if (isBuffering.value && buffered.value == Duration.zero) {
                  SmartDialog.showToast(
                    '视频链接打开失败，重试中',
                    displayTime: const Duration(milliseconds: 500),
                  );
                  refreshPlayer();
                }
              });
            },
          );
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (event.startsWith("error running") ||
            event.startsWith("Failed to open .") ||
            event.startsWith("Cannot open") ||
            event.startsWith("Can not open")) {
          return;
        } else {
          debugPrint('Player error: $event');
        }
      }),
      stream.tracks.listen((_) {
        _updateTracks();
      }),
    ];
  }

  // ============================================================
  // 4. 公开方法实现
  // ============================================================

  @override
  Future<void> setDataSource(
    DataSource dataSource, {
    bool autoplay = true,
    Duration? seekTo,
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    bool? isVertical,
    String? vodId,
    VoidCallback? onInit,
    bool autoFullScreenFlag = false,
  }) async {
    // 如果已销毁，重新初始化
    if (_isDisposed) {
      await init();
    }

    _skipEndTriggered = false; // 重置跳过片尾标志

    // 切换源前先停止旧的网速监控
    _stopSpeedMonitor();

    // 取消挂起的"延迟 seek"订阅：duration 未就绪时 seekTo 会记下目标并挂一个
    // duration 监听，等元数据到达后补 seek。若切源时不取消，旧源迟到的
    // duration 事件（或新源刚到达的首个 duration 事件）会把旧的 seek 目标
    // 错误地应用在新源上，导致切集后起始位置错乱。
    _cancelSubForSeek();

    try {
      _processing = true;
      this._width = width;
      this._height = height;
      this.dataSource = dataSource;
      _autoPlay = autoplay;
      _vodId = vodId;

      dataStatus.value = DataStatus.loading;
      _isVertical = isVertical ?? false;

      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }

      await _createVideoController(dataSource, seekTo);

      if (_isDisposed) {
        _removeListeners();
        _videoPlayerController?.dispose();
        _videoPlayerController = null;
        _videoController = null;
        return;
      }

      this.duration.value =
          duration ?? _videoPlayerController!.state.duration ?? Duration.zero;
      position = buffered.value = sliderPosition = seekTo ?? Duration.zero;
      updatePositionSecond();
      updateSliderPositionSecond();
      updateBufferedSecond();

      dataStatus.value = DataStatus.loaded;

      _updateVideoSize();
      _startSpeedMonitor();

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer();
      onInit?.call();
    } catch (err, stackTrace) {
      dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      _processing = false;
    }
  }

  @override
  Future<void> refreshPlayer() async {
    if (dataSource is FileSource) return;

    final player = _videoPlayerController;
    if (player == null) return;

    SmartDialog.dismiss(force: true);

    dataStatus.value = DataStatus.loading;
    isBuffering.value = true;
    buffered.value = Duration.zero;

    try {
      final Map<String, String> extras = {};
      if (dataSource is FileSource) {
        extras['cache'] = 'no';
      } else {
        extras.addAll(_initBuffer());
      }
      extras['video-sync'] = PlayerPref.videoSync;
      if (Platform.isAndroid) {
        extras['ao'] = PlayerPref.audioOutput;
      }
      final autosync = PlayerPref.autosync;
      if (autosync != '0') {
        extras['autosync'] = autosync;
      }
      extras['hwdec'] = hwdec;

      Map<String, String> httpHeaders;
      if (_cachedHeaders != null && _cachedHeaders!.isNotEmpty) {
        httpHeaders = _sanitizeHeaders(_cachedHeaders);
        debugPrint(
          '[media_kit] refreshPlayer 使用缓存的 headers: '
          '${httpHeaders.keys.toList()}',
        );
      } else {
        httpHeaders = _sanitizeHeaders(dataSource.headers);
        debugPrint(
          '[media_kit] refreshPlayer 使用 dataSource.headers: '
          '${httpHeaders.keys.toList()}',
        );
      }

      final String? audioUrl = dataSource.audioSource;

      // ===== 清空上一集残留的全局头 =====
      if (player.platform is NativePlayer) {
        final nativePlayer = player.platform as NativePlayer;
        try {
          await nativePlayer.setProperty('referrer', '');
          await nativePlayer.setProperty('user-agent', '');
          await nativePlayer.setProperty('http-header-fields', '');
        } catch (e) {
          debugPrint('[media_kit] refreshPlayer 清理全局 headers 失败: $e');
        }
      }

      // ===== 仅 DASH 时设置 referrer/user-agent（供 audio-add 用）=====
      if (audioUrl != null &&
          audioUrl.isNotEmpty &&
          player.platform is NativePlayer) {
        final nativePlayer = player.platform as NativePlayer;
        try {
          final referer = _findHeader(httpHeaders, 'Referer');
          if (referer != null) {
            await nativePlayer.setProperty('referrer', referer);
          }
          final ua = _findHeader(httpHeaders, 'User-Agent');
          if (ua != null) {
            await nativePlayer.setProperty('user-agent', ua);
          }
        } catch (e) {
          debugPrint('[media_kit] refreshPlayer 设置 referrer/user-agent 失败: $e');
        }
      }

      await player.open(
        Media(
          dataSource.videoSource,
          start: position,
          extras: extras,
          httpHeaders: httpHeaders,
        ),
        play: true,
      );

      // ===== 外挂音频挂载 =====
      if (audioUrl != null && audioUrl.isNotEmpty) {
        try {
          await player.setAudioTrack(AudioTrack.uri(audioUrl));
          debugPrint('[media_kit] refreshPlayer AudioTrack.uri 挂载成功');
        } catch (e) {
          debugPrint('[media_kit] refreshPlayer AudioTrack.uri 挂载失败: $e');
        }
      }

      if (onlyPlayAudio.value) {
        _applyOnlyPlayAudioToPlayer();
      }

      if (player.state.rate != _playbackSpeed.value) {
        await setPlaybackSpeed(_playbackSpeed.value);
      }

      dataStatus.value = DataStatus.loaded;
      isBuffering.value = false;

      if (_autoPlay) {
        play();
      }
    } catch (e) {
      dataStatus.value = DataStatus.error;
      isBuffering.value = false;
      if (kDebugMode) debugPrint('refreshPlayer error: $e');
    }
  }

  Future<void> _initializePlayer() async {
    if (_videoPlayerController?.state.rate != _playbackSpeed.value) {
      await setPlaybackSpeed(_playbackSpeed.value);
    }
    _initVideoFit();

    if (_autoPlay) {
      play();
    }
  }

  @override
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    controls = !hideControls;
    if (repeat) {
      await seekTo(Duration.zero, isSeek: false);
    }
    await _videoPlayerController?.play();
    playerStatus.value = PlayerStatus.playing;
  }

  @override
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    await _videoPlayerController?.pause();
    playerStatus.value = PlayerStatus.paused;
  }

  @override
  Future<void> seekTo(Duration position, {bool isSeek = true}) async {
    if (position < Duration.zero) {
      position = Duration.zero;
    }
    this.position = position;
    updatePositionSecond();

    Future<void> seek() async {
      if (isSeek) {
        await _videoPlayerController?.stream.buffer.first;
      }
      danmakuController?.clear();
      try {
        await _videoPlayerController?.seek(position);
      } catch (e) {
        if (kDebugMode) debugPrint('seek failed: $e');
      }
    }

    if (duration.value != Duration.zero) {
      seek();
    } else {
      _subForSeek?.cancel();
      _subForSeek = duration.listen((_) {
        seek();
        _cancelSubForSeek();
      });
    }
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    lastPlaybackSpeed = playbackSpeed;
    if (speed == _videoPlayerController?.state.rate) {
      return;
    }
    await _videoPlayerController?.setRate(speed);
    _playbackSpeed.value = speed;
  }

  double playSpeedDefault = PlayerPref.playSpeedDefault;
  @override
  Future<void> setDefaultSpeed() async {
    await _videoPlayerController?.setRate(playSpeedDefault);
    _playbackSpeed.value = playSpeedDefault;
  }

  @override
  void setLongPressStatus(bool val) async {
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        await setPlaybackSpeed(
          enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
        );
      }
    } else {
      longPressStatus.value = val;
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  @override
  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await _videoPlayerController!.setVolume(volume * 100);
        } else {
          FlutterVolumeController.updateShowSystemUI(false);
          await FlutterVolumeController.setVolume(volume);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      }
    });
  }

  @override
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isFullScreen.value == status) return;
    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        enterAppFullscreen(FullscreenOwner.video);
        if (PlatformUtils.isMobile) {
          hideSystemBar(); // 先隐藏系统栏
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          await enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        exitAppFullscreen(FullscreenOwner.video);
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == FullScreenMode.none) {
            return;
          }
          await resetScreenRotation();
        } else {
          await exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  @override
  Future<void> setOrientation(List<DeviceOrientation> orientations) async {
    if (!PlatformUtils.isMobile) return;
    await SystemChrome.setPreferredOrientations(orientations);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    final player = _videoPlayerController;
    if (player == null) return;
    await player.setAudioTrack(track);
    currentAudioTrack.value = track;
    _updateTracks();
  }

  @override
  Future<void> setVideoTrack(VideoTrack track) async {
    final player = _videoPlayerController;
    if (player == null) return;
    await player.setVideoTrack(track);
    currentVideoTrack.value = track;
    _updateTracks();
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    final player = _videoPlayerController;
    if (player == null) return;
    await player.setSubtitleTrack(track);
    currentSubtitleTrack.value = track;
    _updateTracks();
  }

  @override
  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  @override
  void toggleDanmaku() {
    enableShowDanmaku.value = !enableShowDanmaku.value;
    if (!tempPlayerConf) {
      PlayerPref.enableShowDanmaku = enableShowDanmaku.value;
    }
  }

  @override
  void refreshDanmakuConfig() {
    // 如果弹幕控制器存在，刷新其配置
  }

  @override
  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  @override
  Future<void> takeScreenshot() async {
    SmartDialog.showToast('截图中');
    final imageBytes = await videoPlayerController?.screenshot();
    if (imageBytes != null) {
      SmartDialog.showToast('点击弹窗保存截图');
      showDialog(
        context: Get.context!,
        builder: (context) => GestureDetector(
          onTap: () async {
            try {
              await ImageUtils.saveByteImg(
                bytes: imageBytes,
                fileName: 'screenshot_${ImageUtils.time}',
              );
            } catch (e) {
              debugPrint('saveByteImg failed: $e');
            }
            if (Get.context != null) {
              Get.back();
            }
          },
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      width: 5,
                      color: Theme.of(context).colorScheme.surface,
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
    } else {
      SmartDialog.showToast('截图失败');
    }
  }

  @override
  Future<void> enterDesktopPip() async {
    if (isFullScreen.value) return;
    if (_isDesktopPip.value) return;

    _isDesktopPip.value = true;
    _lastWindowBounds = await windowManager.getBounds();

    if (showWindowTitleBar) {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    }

    final state = videoPlayerController!.state;
    int width = state.width ?? 0;
    int height = state.height ?? 0;
    if (width == 0) {
      width = this._width ?? 16;
    }
    if (height == 0) {
      height = this._height ?? 9;
    }
    final Size size;
    if (height > width) {
      size = Size(280.0, 280.0 * height / width);
    } else {
      size = Size(280.0 * width / height, 280.0);
    }

    await windowManager.setMinimumSize(size);
    await setAlwaysOnTop(true);
    await windowManager.setSize(size);
    await windowManager.setAspectRatio(width / height);
  }

  Future<void> exitDesktopPip() async {
    if (!_isDesktopPip.value) return;
    // 先恢复窗口（全部 await 完成）
    if (showWindowTitleBar) {
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    }
    await windowManager.setMinimumSize(const Size(400, 700));
    await windowManager.setBounds(_lastWindowBounds);
    await setAlwaysOnTop(false);
    await windowManager.setAspectRatio(0);
    _lastWindowBounds = Rect.zero;
    // 窗口恢复完成后，最后才标记退出 PiP
    _isDesktopPip.value = false;
  }

  @override
  void toggleDesktopPip() {
    if (_isDesktopPip.value) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  @override
  void toggleFlipX() {
    flipX.value = !flipX.value;
  }

  @override
  void toggleFlipY() {
    flipY.value = !flipY.value;
  }

  @override
  void setOnlyPlayAudio() {
    onlyPlayAudio.value = !onlyPlayAudio.value;
    _applyOnlyPlayAudioToPlayer();
  }

  /// 把 onlyPlayAudio 状态同步到 mpv。
  /// - vid=no：屏蔽视频轨（真正的"听视频"）
  /// - vid=auto：恢复视频轨
  /// 使用 file-local-options 前缀，保证只影响当前文件，
  /// 切换视频后 mpv 会自动重置为 auto，避免污染下一个视频。
  void _applyOnlyPlayAudioToPlayer() {
    final player = _videoPlayerController;
    if (player == null) return;
    try {
      // 将 platform 转换为 NativePlayer 后调用 setProperty
      // 使用 dynamic 可绕过静态类型检查，兼容 Web 等不支持的平台
      if (player.platform is NativePlayer) {
        (player.platform as dynamic).setProperty(
          'file-local-options/vid',
          onlyPlayAudio.value ? 'no' : 'auto',
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('setOnlyPlayAudio error: $e');
    }
  }

  @override
  void setContinuePlayInBackground() {
    continuePlayInBackground.value = !continuePlayInBackground.value;
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  @override
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  @override
  void onDoubleTapCenter() async {
    if (_isCompleted) {
      await videoPlayerController!.seek(Duration.zero);
      videoPlayerController!.play();
    } else {
      videoPlayerController!.playOrPause();
    }
  }

  @override
  void onForward(Duration duration) {
    onForwardBackward(position + duration);
  }

  @override
  void onBackward(Duration duration) {
    onForwardBackward(position - duration);
  }

  @override
  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(
        Duration.zero,
        videoPlayerController!.state.duration ?? Duration.zero,
      ),
      isSeek: false,
    ).whenComplete(play);
  }

  @override
  void onChangedSlider(int v) {
    sliderPosition = Duration(seconds: v);
    updateSliderPositionSecond();
  }

  @override
  void onChangedSliderStart([Duration? value]) {
    if (value != null) {
      sliderTempPosition.value = value;
    }
    isSliderMoving.value = true;
  }

  @override
  void onUpdatedSliderProgress(Duration value) {
    sliderTempPosition.value = value;
    sliderPosition = value;
    updateSliderPositionSecond();
  }

  @override
  void onChangedSliderEnd() {
    if (cancelSeek != true) {
      feedBack();
    }
    cancelSeek = null;
    hasToast = null;
    isSliderMoving.value = false;
    hideTaskControls();
  }

  @override
  void updateSliderPositionSecond() {
    int newSecond = sliderPosition.inSeconds;
    if (sliderPositionSeconds.value != newSecond) {
      sliderPositionSeconds.value = newSecond;
    }
  }

  @override
  void updatePositionSecond() {
    int newSecond = position.inSeconds;
    if (positionSeconds.value != newSecond) {
      positionSeconds.value = newSecond;
    }
  }

  @override
  void updateBufferedSecond() {
    int newSecond = buffered.value.inSeconds;
    if (bufferedSeconds.value != newSecond) {
      bufferedSeconds.value = newSecond;
    }
  }

  // ============================================================
  // 5. getter/setter 实现
  // ============================================================

  @override
  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  @override
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSliderMoving.value && !tripling) {
        controls = false;
      }
      _timer = null;
    });
  }

  @override
  void cancelLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }
      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isPipMode && PlatformUtils.isDesktop) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }

  @override
  void onCloseAll() {
    _isCloseAll = true;
    dispose();
    // 返回首页并清除所有路由
    Get.offAllNamed('/');
  }

  @override
  Duration get positionValue => position;

  @override
  int? get width => _width;
  @override
  int? get height => _height;

  @override
  Timer? get longPressTimer => _longPressTimer;
  @override
  set longPressTimer(Timer? timer) => _longPressTimer = timer;

  @override
  bool get isMuted => _isMuted;
  @override
  set isMuted(bool value) => _isMuted = value;

  // ---- 功能标志 ----
  @override
  bool get supportsAudioTrack => true;
  @override
  bool get supportsVideoTrack => true;
  @override
  bool get supportsEmbeddedSubtitle => true;
  @override
  bool get supportsHardwareAcceleration => true;
  @override
  bool get supportsScreenshot => true;
  @override
  bool get supportsPictureInPicture => true;
  @override
  bool get supportsBufferProgress => true;

  @override
  bool get supportsRecording => false;
  @override
  bool get supportsExternalSubtitle => true;
  @override
  bool get supportsSubtitleExport => true;
  @override
  bool get supportsOnlyPlayAudio => true;
  @override
  bool get supportsHardwareDecodingSetting => true;
  @override
  bool get supportsExternalAudio => true;
  @override
  bool get supportsPictureAdjustment => true;
  @override
  bool get supportsPictureGamma => true;

  @override
  Future<void> setPictureAdjust(
    PictureAdjust value, {
    bool persist = true,
  }) async {
    pictureAdjust.value = value;
    if (persist) PlayerPref.pictureAdjust = value;
    await _applyPictureAdjust(_videoPlayerController, value);
  }

  Future<void> _applyPictureAdjust(Player? player, PictureAdjust value) async {
    if (player == null || player.platform is! NativePlayer) return;
    final nativePlayer = player.platform as NativePlayer;
    for (final (name, number) in value.mediaKitProperties) {
      try {
        await nativePlayer.setProperty(name, '$number');
      } catch (e) {
        debugPrint('[MediaKitEngine] 设置画面参数 $name 失败: $e');
      }
    }
  }

  // ============================================================
  // 6. 附加方法
  // ============================================================
  @override
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  @override
  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        onDoubleTapSeekForward();
        break;
    }
  }

  // ---- 内部辅助 ----
  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void setBackgroundPlay(bool val) {
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  // ============================================================
  // 7. 监听器管理
  // ============================================================
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};
  List<StreamSubscription>? _subscriptions;

  @override
  void addPositionListener(ValueChanged<Duration> listener) {
    _positionListeners.add(listener);
  }

  @override
  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  @override
  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    _statusListeners.add(listener);
  }

  @override
  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // ============================================================
  // 8. 渲染
  // ============================================================
  @override
  Widget buildVideoWidget({
    required BoxFit fit,
    required bool flipX,
    required bool flipY,
  }) {
    final controller = videoController;
    if (controller == null) {
      return const ColoredBox(color: Colors.black);
    }
    // 直接返回 Video，不包裹 Obx，不依赖任何 Rx 变量
    return Transform.flip(
      flipX: flipX,
      flipY: flipY,
      child: Video(
        controller: controller,
        fit: fit,
        controls: (_) => const SizedBox.shrink(),
        subtitleViewConfiguration: const SubtitleViewConfiguration(
          style: TextStyle(
            color: Colors.transparent,
            backgroundColor: Colors.transparent,
            fontSize: 0.1,
          ),
        ),
      ),
    );
  }

  // ============================================================
  // 9. 跳过片头片尾
  // ============================================================
  @override
  Future<void> applySkipStart() async {
    final start = skipStartDuration.value;
    if (start <= 0) return;

    if (duration.value.inSeconds > 0) {
      final total = duration.value.inSeconds;
      if (total > start) {
        await seekTo(Duration(seconds: start), isSeek: false);
      }
      return;
    }

    final completer = Completer<void>();
    _durationSubscription?.cancel();
    _durationSubscription = duration.listen((dur) {
      if (dur.inSeconds > 0 && !completer.isCompleted) {
        completer.complete();
      }
    });

    await completer.future;

    _durationSubscription?.cancel();
    _durationSubscription = null;

    final total = duration.value.inSeconds;
    if (total > start) {
      await seekTo(Duration(seconds: start), isSeek: false);
    }
  }

  // ============================================================
  // 10. 销毁
  // ============================================================
  @override
  void dispose() {
    // 防止重复销毁
    if (_isDisposed) return;
    _isDisposed = true;

    _stopBatteryListener(); // 清理电池监听与轮询，避免内存泄漏

    // 重置听视频状态，避免污染下一个视频
    onlyPlayAudio.value = false;

    resetScreenRotation();
    cancelLongPressTimer();
    _cancelSubForSeek();

    if (removeSafeArea) {
      showSystemBar();
    }
    exitAppFullscreen(FullscreenOwner.video);
    danmakuController = null;
    _stopOrientationListener();

    _timer?.cancel();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      windowManager.setAlwaysOnTop(false);
    }

    if (_isDesktopPip.value) {
      exitDesktopPip();
    }

    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    if (playerStatus.isPlaying) {
      WakelockPlus.disable();
    }
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    _videoPlayerController?.dispose();
    _videoPlayerController = null;
    _videoController = null;
    _cachedHeaders = null;

    _durationSubscriptionForSkip?.cancel();
    _durationSubscriptionForSkip = null;

    _stopSpeedMonitor();
  }
}
