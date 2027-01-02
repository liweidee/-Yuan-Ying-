import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart' as media_kit;
import 'package:fvp/fvp.dart' as fvp;
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:yuanying/modules/music/overlay/global_player_overlay_controller.dart';
import 'package:yuanying/modules/music/overlay/global_player_overlay_host.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:yuanying/common/widgets/back_detector.dart';
import 'package:yuanying/common/widgets/custom_toast.dart';
import 'package:yuanying/common/widgets/route_aware_mixin.dart';
import 'package:yuanying/common/widgets/scale_app.dart';
import 'package:yuanying/common/widgets/scroll_behavior.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/danmaku/controllers/danmaku_controller.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/t4/services/t4_api_service.dart';
import 'package:yuanying/t4/services/drpy2_api_service.dart';
import 'package:yuanying/t4/services/qjs_drpy2_service.dart';
import 'package:yuanying/t4/services/drpy3_api_service.dart';
import 'package:yuanying/t4/services/qjs_drpy3_service.dart';
import 'package:yuanying/utils/app_version.dart';
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/utils/theme_utils.dart';
import 'package:yuanying/modules/action/services/action_service.dart';
import 'package:yuanying/modules/action/widgets/action_renderer.dart';
import 'package:yuanying/services/search_filter_service.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/utils/cache_manager.dart';
import 'package:yuanying/utils/update.dart';
import 'package:yuanying/http/init.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/t4/services/catvod_open_service.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';
import 'package:yuanying/t4/services/python_runtime.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/nodejs/nodejs_service.dart';
import 'package:yuanying/t4/services/nodejs_spider_service.dart';
import 'package:yuanying/services/catvod_log_service.dart';
import 'package:yuanying/services/system_log_service.dart';
import 'package:yuanying/modules/novel/services/novel_tts_service.dart';
import 'package:yuanying/modules/novel/services/novel_font_service.dart';

import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:audio_service/audio_service.dart';

import 'package:yuanying/modules/emby/controllers/emby_server_controller.dart';
import 'package:yuanying/modules/emby/controllers/emby_home_controller.dart';

import 'package:yuanying/modules/jellyfin/controllers/jellyfin_server_controller.dart';
import 'package:yuanying/modules/jellyfin/controllers/jellyfin_home_controller.dart';

import 'package:yuanying/modules/ftp_drive/controllers/ftp_server_controller.dart';

import 'package:yuanying/modules/smb_drive/controllers/smb_server_controller.dart';

import 'package:yuanying/modules/fnos/controllers/fnos_server_controller.dart';

import 'package:yuanying/services/ad_block_proxy_service.dart';

import 'package:yuanying/services/tmdb_match_cache_service.dart';

import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/pan_driver/pan_account_repository.dart';
import 'package:yuanying/services/pan_driver/pan_cleanup_service.dart';
import 'package:yuanying/services/pan_driver/pan_settings.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';
import 'package:yuanying/modules/web_tab/services/web_tab_ds_store.dart';
import 'package:yuanying/modules/floating_log/views/floating_log_overlay_host.dart';
import 'package:yuanying/services/runtime_log/floating_log_settings.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart'
    show exitAllAppFullscreen;

import 'package:yuanying/modules/download/services/cache_service.dart';
import 'package:yuanying/services/magnet/magnet_cache_manager.dart';
import 'package:yuanying/services/desktop/desktop_close_coordinator.dart';
import 'package:yuanying/services/desktop/desktop_tray_service.dart';

import 'package:yuanying/core/constants/plugin_storage_keys.dart';
import 'package:yuanying/core/constants/pan_driver_storage_keys.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_center_bootstrap.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_created_rule_prompt_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';

import 'dart:async' show unawaited;
import 'package:yuanying/modules/sandbox/services/sandbox_service_manager.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_service_store.dart';

import 'package:yuanying/modules/setting/controllers/bg_config_controller.dart';
import 'package:yuanying/common/widgets/app_background_layer.dart';
import 'package:yuanying/utils/android_pip_helper.dart';
import 'package:yuanying/utils/ios_pip_helper.dart';
import 'package:yuanying/modules/video/controllers/video_controller.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_storage_keys.dart';
import 'package:yuanying/modules/privacy/services/gesture_lock_store.dart';
import 'package:yuanying/modules/privacy/widgets/gesture_lock_overlay_host.dart';

// ============================================================================
// 全局变量
// ============================================================================
// ===== WebView 环境（用于 Windows 平台） =====
WebViewEnvironment? webViewEnvironment;

/// ===== 桌面端窗口尺寸约束 =====
/// 最小宽度：下发给原生的硬限制，向左拖到 400 卡住（与原逻辑一致）。
const double _kMinWindowWidth = 400;

/// 最小高度：下发给原生的硬限制。
/// 原值 720 过高（1080p 笔记本上几乎无法非最大化使用），
/// 但完全取消会让侧栏 / 首页 Column 在极矮窗口下 RenderFlex overflow，
/// 故降到 500。若实测仍有页面溢出，只调这一个值即可。
const double _kMinWindowHeight = 500;

/// 单实例锁的文件句柄。持有期间该文件被独占锁定，
/// 后续启动的实例会因拿不到锁而 exit(0)。进程退出时操作系统自动释放。
RandomAccessFile? _appLockFile;

/// 桌面端单实例锁：防止用户关闭未完成时重开导致双开冲突。
///
/// - 首次启动：拿到锁，正常启动
/// - 已有实例在运行：拿不到锁，exit(0) 直接退出，不进入 Hive 初始化
///
/// 只用于桌面端。Android 天然单实例（Activity 栈），不需要锁。
///
/// 为什么不主动寻找已有窗口并激活：
/// window_manager 没有提供跨进程激活 API，需要 Windows FindWindow
/// 之类的平台调用；在当前场景（关闭本身已秒退）下用户极难触发
/// "关闭中重开"，简单 exit(0) 已足够。
Future<bool> _acquireAppLock() async {
  if (!PlatformUtils.isDesktop) return true;
  try {
    final supportDir = await getApplicationSupportDirectory();
    final lockPath = path.join(supportDir.path, 'yuanying.lock');
    _appLockFile = File(lockPath).openSync(mode: FileMode.write);
    _appLockFile!.lockSync(FileLock.exclusive);
    return true;
  } on FileSystemException catch (e) {
    // 锁已被另一实例持有
    debugPrint('[AppLock] 已有实例在运行: $e');
    return false;
  } catch (e) {
    // 文件系统异常（如目录无权限）→ 保守策略：允许启动
    // 避免"权限问题导致 App 完全无法启动"的极端情况
    debugPrint('[AppLock] 获取锁失败: $e');
    return true;
  }
}

// ============================================================================
// 自定义 HttpOverrides
// ============================================================================
class _CustomHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    // 兜底：如果 Dio 未配置 SSL，使用此设置
    if (SettingPref.badCertificateCallback) {
      client.badCertificateCallback = (cert, host, port) => true;
    }
    return client;
  }
}

class _AppLifecycleObserver extends WidgetsBindingObserver {
  @override
  Future<bool> didPopRoute() async {
    return FloatingLogSettings.consumeBack();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      exitAllAppFullscreen();
      PythonRuntime.dispose();

      // 停止 MediaProxy
      unawaited(MediaProxyBackend.instance.stop());

      // 沙盒服务关闭（异步不阻塞）
      unawaited(
        SandboxServiceManager.instance.shutdown(includeKeepAlive: false),
      );

      // 插件中心服务关闭（fire-and-forget）：
      // detached 生命周期钩子极短（Android 随时会杀进程），
      // 用 waitForExit: false 只发 sigterm 立即返回。
      // keepForeground 服务由 ServiceHostService 保活，不在此处理。
      unawaited(PluginCenterBootstrap.shutdown(waitForExit: false));
    }
  }
}

void main() async {
  // ==========================================================================
  // 第零步：桌面端单实例锁
  // 必须在 Hive.init / 任何文件操作之前，否则双开会导致 LevelDB 文件锁冲突
  // ==========================================================================
  if (PlatformUtils.isDesktop) {
    final locked = await _acquireAppLock();
    if (!locked) {
      // 已有实例在运行 → 直接退出，避免与已有实例争抢 Hive/窗口/端口
      exit(0);
    }
  }

  // ==========================================================================
  // 第一步：Hive 初始化（必须在任何存储操作之前）
  // ==========================================================================
  if (!kIsWeb) {
    final appDocumentDir = await getApplicationDocumentsDirectory();
    Hive.init(appDocumentDir.path);
  }

  // ==========================================================================
  // 第二步：存储初始化（必须在任何 getSetting 之前）
  // ==========================================================================
  await GStorage.init();
  await StorageManager.init();
  await SettingPref.repairBackgroundWallpaperStorage();

  // 打开播放器相关 Box
  await Hive.openBox('player_settings');
  await Hive.openBox('app_settings');
  await Hive.openBox('video_settings');
  await Hive.openBox(GestureLockStorageKeys.box);

  // ===== Web Tab 桥接存储 =====
  await WebTabDsStore.ensureReady();

  // ===== 插件中心 Box =====
  await Hive.openBox(PluginStorageKeys.marketBox);
  await Hive.openBox(PluginStorageKeys.installedBox);
  await Hive.openBox(PluginStorageKeys.serviceBox);
  await Hive.openBox(PanDriverStorageKeys.box);
  await Hive.openBox('py_source_meta');
  // ===== 插件中心启动引导 =====
  await PluginCenterBootstrap.init();

  // ===== 缓存下载 Box =====
  await Hive.openBox(DownloadStorageKeys.boxName);

  await Hive.openBox('manual_source_disabled');
  await Hive.openBox('manual_source_meta');
  await Hive.openBox('manual_source_order');
  await Hive.openBox(WebHomeStore.configBoxName);
  await Hive.openBox(WebHomeStore.userSourceBoxName);
  await Hive.openBox(WebHomeStore.settingsBoxName);

  // 洛雪音乐 Box
  await Hive.openBox('lx_music');
  await Hive.openBox('lx_download');

  // ===== 沙盒服务 Box =====
  await SandboxServiceStore.init();
  await Hive.openBox('sandbox_pref');

  // ==========================================================================
  // 第三步：UI 缩放适配（现在可以安全调用 getSetting）
  // ==========================================================================
  ScaledWidgetsFlutterBinding.ensureInitialized(
    scaleFactor:
        StorageManager.getSetting<double>(SettingBoxKey.uiScale) ?? 1.0,
  );

  AndroidPipHelper.init();
  if (Platform.isIOS) {
    await IosPipHelper.instance.initialize(
      onRestorePage: _restoreIosPipPage,
    );
  }

  // 配置 iOS 音频会话（Android 上也有益，但 iOS 上是必须的）
  final session = await AudioSession.instance;
  await session.configure(
    const AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions: null, // null 表示无额外选项
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
      avAudioSessionRouteSharingPolicy:
          AVAudioSessionRouteSharingPolicy.defaultPolicy,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      androidAudioAttributes: const AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked: true,
    ),
  );

  // ==========================================================================
  // 第四步：媒体播放器初始化
  // ==========================================================================
  media_kit.MediaKit.ensureInitialized();

  JustAudioMediaKit.ensureInitialized(
    android: false, // 改为 false，让 just_audio 使用其原生 Android 实现
    iOS: true,
    windows: true,
    linux: true,
    macOS: true,
  );

  if (!kIsWeb) {
    fvp.registerWith(
      options: {
        /// 全平台接管核心
        /// 不设置或置空时，FVP 会自动无缝接管全部 5+1 个移动与桌面端平台。
        // 'platforms': ['windows', 'macos', 'linux', 'android', 'ios'],

        /// ============================================================
        /// 关于硬解链（video.decoders）—— 故意不再手动指定
        /// ============================================================
        /// 曾经的做法：手动返回 ['D3D11', 'NVDEC', ...] 之类的列表，
        ///              试图覆盖各平台的最优硬解。
        ///
        /// 为什么改回不设置：
        ///   1. fvp 内部默认就会启用硬件解码（Hardware decoders are enabled by default），
        ///      并根据平台/GPU 自动选择最优解码器；
        ///   2. 官方在 0.3.0 版本已专门修复了 Android 模拟器黑屏问题，
        ///      内部会检测模拟器并自动强制使用软解；
        ///   3. 手动指定静态列表，反而会绕过官方的动态自适应逻辑，
        ///      可能导致模拟器黑屏、跳帧、重复帧等异常。
        ///
        /// 参考实现见文件底部的 _getGlobalOptimalDecoders()（未使用）。
        // 'video.decoders': _getGlobalOptimalDecoders(),

        /// 极速寻帧优化
        /// 默认为 false（即精确寻帧，但高码率视频拖动进度条会卡顿）。
        /// 设置为 true 后，开启关键帧快速寻帧，进度条瞬间响应，体验极佳。
        'fastSeek': true,

        /// 网络流低延迟优化
        /// 专为直播流、RTMP/RTSP、监控等网络视频流设计。
        /// 显著降低首帧加载时间，若只做本地点播可将此行注释。
        'lowLatency': 1,
      },
    );
  }

  // ==========================================================================
  // 第五步：窗口管理器初始化（桌面端）
  // ==========================================================================
  if (PlatformUtils.isDesktop) {
    await windowManager.ensureInitialized();

    final savedSize = StorageManager.getSetting<String>(
      SettingBoxKey.windowSize,
    );
    final isMaximized =
        StorageManager.getSetting<bool>(SettingBoxKey.isWindowMaximized) ??
        false;

    Size? windowSize;
    if (savedSize != null && savedSize.isNotEmpty) {
      try {
        final parts = savedSize.split('×');
        if (parts.length == 2) {
          final width = double.tryParse(parts[0]);
          final height = double.tryParse(parts[1]);
          // 旧版本可能存过 < 500 高的尺寸，这类记录视为无效，回落到默认 1100×720，
          // 避免下次启动直接撞上原生最小高度约束导致窗口尺寸异常。
          if (width != null &&
              height != null &&
              width >= _kMinWindowWidth &&
              height >= _kMinWindowHeight) {
            windowSize = Size(width, height);
          }
        }
      } catch (_) {}
    }

    final windowOptions = WindowOptions(
      // 首次启动的默认尺寸，保持不变（这是默认大小，不是约束）
      size: windowSize ?? const Size(1100, 720),
      // 宽 400 保持原样；高从 720 降到 500，放开可缩空间
      minimumSize: const Size(_kMinWindowWidth, _kMinWindowHeight),
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.normal,
      title: '源影',
    );

    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      if (isMaximized) {
        await windowManager.maximize();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    });

    // 拦截窗口关闭：用户点关闭按钮时先触发 onWindowClose，
    // 窗口不立即关闭，等清理完成后再由 _WindowListener 主动 destroy。
    // 没有这一行，onWindowClose 里的 await 都执行不完就被进程终止，
    // 导致 Node/PHP/Python/MediaProxy 等子进程残留（Windows 端常见）。
    await windowManager.setPreventClose(true);

    windowManager.addListener(_WindowListener());
    if (Platform.isWindows && SettingPref.closeToTray) {
      final trayReady = await DesktopTrayService.instance.enable();
      if (!trayReady) {
        SettingPref.closeToTray = false;
        debugPrint('[DesktopTray] startup fallback to normal close');
      }
    }

    if (Platform.isWindows) {
      final appSupportDir = await getApplicationSupportDirectory();
      if (await WebViewEnvironment.getAvailableVersion() != null) {
        webViewEnvironment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: path.join(
              appSupportDir.path,
              'flutter_inappwebview',
            ),
          ),
        );
      }
    }
  }

  // ==========================================================================
  // 第六步：主题初始化
  // ==========================================================================
  ThemeUtils.themeMode = ThemeUtils.getThemeType().toThemeMode;
  ThemeUtils.refreshTheme();

  // ==========================================================================
  // 第七步：系统 UI 配置
  // ==========================================================================
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      statusBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  // ==========================================================================
  // 第八步：设置全局 HttpOverrides
  // ==========================================================================
  HttpOverrides.global = _CustomHttpOverrides();

  // ===== 初始化 HTTP 客户端 =====
  HttpClientFactory.init();

  // ===== 缓存清理与更新检查 =====
  CacheManager.autoClearCache();

  // 延迟执行更新检查
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (SettingPref.autoUpdate) {
      Update.checkUpdate(true);
    }
  });

  // ==========================================================================
  // 第九步：注册全局控制器
  // ==========================================================================
  // 1、通用系统日志服务
  await Get.putAsync<SystemLogService>(() async {
    final service = SystemLogService();
    await service.init();
    service.setEnabled(SettingPref.enableDebugLog);
    return service;
  });
  // 猫影视日志服务（必须先初始化，供 NodeJSService 使用）
  await Get.putAsync<CatVodLogService>(() async {
    final service = CatVodLogService();
    await service.init();
    return service;
  });
  try {
    await Get.putAsync<HikerRuleStore>(
      HikerRuleStore.open,
      permanent: true,
    );
  } catch (error, stack) {
    debugPrint('[Hiker] rule storage initialization failed: $error\n$stack');
  }
  try {
    await Get.putAsync<HikerContentActivityStore>(
      HikerContentActivityStore.open,
      permanent: true,
    );
    await Get.putAsync<HikerWorkspaceStore>(
      HikerWorkspaceStore.open,
      permanent: true,
    );
  } catch (error, stack) {
    debugPrint(
      '[Hiker] workspace storage initialization failed: $error\n$stack',
    );
  }
  Get.put(HikerCreatedRulePromptStore(), permanent: true);

  // 2. 其他服务
  Get.put(T4ApiService(), permanent: true);
  Get.put(Drpy2ApiService(), permanent: true);
  Get.put(QjsDrpy2Service(), permanent: true);
  Get.put(Drpy3ApiService(), permanent: true);
  Get.put(QjsDrpy3Service(), permanent: true);
  if (!QjsPlatformHelper.isSupported) {
    Get.put(CatvodOpenService(), permanent: true);
  }
  Get.put(NodeJSService(), permanent: true);
  Get.put(NodeJSSpiderService(), permanent: true);
  Get.put(ManualSourceController(), permanent: true);
  Get.put(SourceManager(), permanent: true);
  Get.put(DanmakuController(), permanent: true);
  Get.put(ActionService(), permanent: true);
  Get.put(ActionRenderer(), permanent: true);
  Get.put(SearchFilterService(), permanent: true);
  Get.put(DebugLogService());
  RuntimeLogBuffer.instance.install();
  Get.put(NovelTtsService(), permanent: true);
  await NovelFontService.init();

  // 背景壁纸
  Get.put(BgConfigController(), permanent: true);

  // 缓存服务
  Get.put(CacheService(), permanent: true);
  if (Platform.isAndroid) {
    try {
      await MagnetCacheManager.instance.init();
    } catch (_) {
      // 磁力缓存初始化失败不能阻断应用其它功能。
    }
  }

  // Emby 控制器（懒加载）
  Get.lazyPut(() => EmbyServerController(), fenix: true);
  Get.lazyPut(() => EmbyHomeController(), fenix: true);

  // Jellyfin 控制器（懒加载）
  Get.lazyPut(() => JellyfinServerController(), fenix: true);
  Get.lazyPut(() => JellyfinHomeController(), fenix: true);

  // FTP 控制器（懒加载）
  Get.lazyPut(() => FtpServerController(), fenix: true);

  // SMB 控制器（懒加载）
  Get.lazyPut(() => SmbServerController(), fenix: true);

  // FnOS 控制器（懒加载）
  Get.lazyPut(() => FnosServerController(), fenix: true);

  // 音乐播放器初始化
  final musicController = Get.put(MusicPlayerController(), permanent: true);
  await musicController.init();
  Get.put(GlobalPlayerOverlayController(), permanent: true);

  // 初始化智能广告过滤代理
  await AdBlockProxyService.instance.init(
    enabled: SettingPref.enableAdBlock,
  );

  // 初始化 AudioService（全平台：移动端锁屏/通知栏 + 桌面端媒体控制）
  await AudioService.init(
    builder: () => musicController.handler,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.yuanying.music.channel',
      androidNotificationChannelName: '音乐播放',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false, // 暂停时通知栏依然常驻
      androidNotificationIcon: 'mipmap/ic_launcher',
    ),
  );

  // 初始化 TMDB 匹配缓存
  await Get.putAsync<TmdbMatchCacheService>(() async {
    final service = TmdbMatchCacheService();
    await service.init();
    return service;
  }, permanent: true);

  // ==========================================================================
  // 启动 MediaProxy。Android / Windows 优先插件，失败自动回退内置实现。
  // ==========================================================================
  // 插件启动包含最长 15 秒的探活，不应阻塞首屏；Web Tab 创建时会等待
  // MediaProxyBackend.start() 的同一个 Future。
  unawaited(
    MediaProxyBackend.instance
        .start()
        .then((_) {
          debugPrint(
            '[MediaProxy] 已启动: '
            'http://127.0.0.1:${MediaProxyBackend.instance.port}'
            '${ProxyContract.mediaProxyPath}',
          );
        })
        .catchError((Object e) {
          debugPrint('[MediaProxy] 启动失败: $e');
        }),
  );

  // ===== 沙盒服务管理器（全局单例，常驻）=====
  Get.put(SandboxServiceManager.instance, permanent: true);
  if (Platform.isWindows || Platform.isAndroid) {
    final panSettings = PanSettings.instance;
    final panAccounts = PanAccountRepository.instance;
    final panCleanup = PanCleanupService.instance;
    Get
      ..put(panSettings, permanent: true)
      ..put(panAccounts, permanent: true)
      ..put(panCleanup, permanent: true);
    Future<void>.microtask(panCleanup.drain).catchError((_) {});
    Future<void>(() async {
      try {
        await CloudDriveService.instance.initialize(
          webEnvironmentProvider: () async => webViewEnvironment,
        );
        await panCleanup.drain();
      } catch (error) {
        debugPrint('[NetCloud] 启动初始化失败: $error');
      }
    });
  }

  // Android 13+ 需要运行时请求通知权限
  if (Platform.isAndroid) {
    try {
      // 用 platform_interface 直接检查（避免引入 permission_handler 的额外依赖）
      // 如果已引入 permission_handler，可直接用 Permission.notification.request()
      await PermissionHandlerPlatform.instance.requestPermissions(
        [Permission.notification],
      );
    } catch (e) {
      debugPrint('请求通知权限失败: $e');
    }
  }

  // ==========================================================================
  // 第十步：启动应用
  // ==========================================================================
  await AppVersion.load();
  Get.put(
    GestureLockController(
      HiveGestureLockStore(Hive.box<dynamic>(GestureLockStorageKeys.box)),
    ),
    permanent: true,
  );
  WidgetsBinding.instance.addObserver(_AppLifecycleObserver());
  runApp(const MyApp());
}

// ============================================================================
// WindowListener 实现
// ============================================================================
class _WindowListener extends WindowListener {
  @override
  void onWindowResized() {
    windowManager.getSize().then((size) {
      // 与 minimumSize 使用同一组常量，保证"能拖到的尺寸"必然能被保存，
      // 不会出现拖到 500 却因为阈值写死 720 而记不住的情况。
      if (size.width >= _kMinWindowWidth && size.height >= _kMinWindowHeight) {
        StorageManager.setSetting(
          SettingBoxKey.windowSize,
          '${size.width.toInt()}×${size.height.toInt()}',
        );
      }
    });
  }

  @override
  void onWindowMaximized() {
    StorageManager.setSetting(SettingBoxKey.isWindowMaximized, true);
  }

  @override
  void onWindowUnmaximized() {
    StorageManager.setSetting(SettingBoxKey.isWindowMaximized, false);
  }

  @override
  void onWindowMoved() {}

  @override
  void onWindowClose() async {
    await DesktopCloseCoordinator.handleWindowClose();
  }

  @override
  void onWindowMinimized() {}

  @override
  void onWindowRestored() {}

  @override
  void onWindowBlur() {}

  @override
  void onWindowFocus() {}

  @override
  void onWindowEnterFullscreen() {}

  @override
  void onWindowLeaveFullscreen() {}

  @override
  void onWindowFocused() {}

  @override
  void onWindowUnfocused() {}
}

Future<bool> _restoreIosPipPage(Map<String, dynamic> arguments) async {
  final navigator = Get.key.currentState;
  if (navigator == null) return false;
  final tag = DetailController.generateTag(prefix: 'detail_pip_restore');
  navigator.pushNamed(
    AppPages.detail,
    arguments: <String, dynamic>{
      ...arguments,
      '_controllerTag': tag,
    },
  );
  return true;
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  static final GlobalPlayerRouteObserver _playerRouteObserver =
      GlobalPlayerRouteObserver();

  static void _onBack() {
    if (Get.isRegistered<GestureLockController>() &&
        Get.find<GestureLockController>().isLocked.value) {
      return;
    }
    if (FloatingLogSettings.consumeBack()) {
      return;
    }
    if (SmartDialog.checkExist()) {
      SmartDialog.dismiss();
      return;
    }
    final navigator = Get.key.currentState;
    if (navigator?.canPop() == true) {
      navigator!.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: '源影',
      debugShowCheckedModeBanner: false,

      // ===== 主题 =====
      theme: ThemeUtils.lightTheme,
      darkTheme: ThemeUtils.darkTheme,
      themeMode: ThemeUtils.themeMode,

      // ===== 滚动行为 =====
      scrollBehavior: PlatformUtils.isDesktop
          ? const AppScrollBehavior()
          : null,

      // ===== 路由 =====
      initialRoute: '/',
      getPages: AppPages.routes,

      // ===== 页面过渡动画 - 从 SettingPref 读取，类型安全 =====
      defaultTransition: SettingPref.pageTransition,

      // ===== 字体大小 - 应用 textScaleFactor =====
      builder: (context, child) {
        // 获取字体大小设置
        final textScale = SettingPref.defaultTextScale;
        // 获取界面缩放设置

        final baseContent = Stack(
          children: [
            Positioned.fill(child: child ?? const SizedBox.shrink()),
            const GlobalPlayerOverlayPortal(),
          ],
        );
        Widget app = FlutterSmartDialog.init(
          toastBuilder: CustomToast.new,
          loadingBuilder: LoadingWidget.new,
          notifyStyle: const FlutterSmartNotifyStyle(
            warningBuilder: NotifyWarning.new,
          ),
        )(context, baseContent);

        // 应用字体大小；悬浮日志必须位于本层 MediaQuery 覆盖之内。
        app = MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: FloatingLogOverlayHost(child: app),
        );

        if (PlatformUtils.isDesktop) {
          app = BackDetector(
            onBack: _onBack,
            child: app,
          );
        }

        // 全局背景壁纸（最外层）
        app = AppBackgroundLayer(child: app);

        return GestureLockOverlayHost(child: app);
      },

      navigatorObservers: [
        routeObserver,
        _playerRouteObserver,
        FlutterSmartDialog.observer,
      ],

      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('zh', 'CN'), // 中文
        Locale('en', 'US'), // 英文（可选，用于未来切换）
      ],
      locale: const Locale('zh', 'CN'), // 强制默认中
    );
  }
}

/// ============================================================
/// 【参考保留】全平台最优底层硬件解码矩阵
/// ============================================================
///
/// 说明：
///   - 本函数当前不再被 fvp.registerWith 调用。
///   - 保留原因：方便未来在特定设备上排查解码问题时参考，
///     或临时恢复到"手动指定解码器"的旧行为。
///   - 为什么不再使用：fvp 内部已内置硬解自动选择与回退机制，
///     并已修复 Android 模拟器黑屏问题。手动覆盖反而会绕过这些优化。
///
/// 如需临时恢复手动指定，在 fvp.registerWith 里取消注释：
///   'video.decoders': _getGlobalOptimalDecoders(),
///
/// 生效范围提醒：本函数属于"全局生效"，一旦启用会影响所有平台，
///              不适用于"仅对某个平台做特殊处理"的场景。
///
List<String> _getGlobalOptimalDecoders() {
  // 1. Windows 端：优先使用 D3D11 渲染架构，追加 NVDEC 压榨 NVIDIA 独显性能
  if (Platform.isWindows) {
    return ['D3D11', 'NVDEC', 'DXVA', 'FFmpeg'];
  }
  // 2. 苹果生态 (macOS & iOS)：强制优先走 Apple 官方原生 VideoToolbox (VT) 核心硬解
  else if (Platform.isMacOS || Platform.isIOS) {
    return ['VT', 'FFmpeg'];
  }
  // 3. 安卓端：强制优先走系统级 AMediaCodec 硬解（完美融合新版 Flutter 的 Impeller 引擎渲染）
  else if (Platform.isAndroid) {
    return ['AMediaCodec', 'FFmpeg'];
  }
  // 4. Linux 端：兼容常见的 VAAPI 与 VDPAU 显卡硬解方案
  else if (Platform.isLinux) {
    return ['VAAPI', 'VDPAU', 'FFmpeg'];
  }
  // 5. 鸿蒙等其他平台兜底
  return ['FFmpeg'];
}
