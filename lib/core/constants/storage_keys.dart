abstract final class StorageKeys {
  // Hive Box 名称
  static const String settingBox = 'app_settings';
  static const String cacheBox = 'app_cache';
  static const String tmdbMatchBox = 'tmdb_matches';
  static const String webTabDsBox = 'web_tab_ds_store';

  // T4 相关
  static const String t4Sites = 't4_sites';
  static const String t4CurrentSiteKey = 't4_current_site_key';

  // 历史记录
  static const String historyList = 'history_list';

  // 收藏
  static const String favoriteFolders = 'favorite_folders';

  // 设置 - 主题
  static const String themeMode = 'theme_mode';
  static const String customColor = 'custom_color';
  static const String pureBlackTheme = 'pure_black_theme';
}

/// 存储键值定义
abstract final class SettingBoxKey {
  /// 网盘解析后端策略：auto / localOnly / onlineOnly
  static const String panBackendPolicy = 'pan_backend_policy';
  static const String cloudDownloadConcurrent = 'cloud_download_concurrent';

  static const String desktopVolume = 'desktopVolume';
  static const String enableBackgroundPlay = 'enableBackgroundPlay';
  static const String subtitleFontScale = 'subtitleFontScale';
  static const String subtitleFontScaleFS = 'subtitleFontScaleFS';
  static const String subtitlePaddingH = 'subtitlePaddingH';
  static const String subtitlePaddingB = 'subtitlePaddingB';
  static const String subtitleBgOpacity = 'subtitleBgOpacity';
  static const String subtitleStrokeWidth = 'subtitleStrokeWidth';
  static const String subtitleFontWeight = 'subtitleFontWeight';
  static const String defaultVideoQa = 'defaultVideoQa';
  static const String defaultVideoQaCellular = 'defaultVideoQaCellular';
  static const String superResolutionType = 'superResolutionType';
  static const String continuePlayInBackground = 'continuePlayInBackground';
  static const String tempPlayerConf = 'tempPlayerConf';
  static const String danmakuBlockType = 'danmakuBlockType';
  static const String danmakuShowArea = 'danmakuShowArea';
  static const String danmakuFontScale = 'danmakuFontScale';
  static const String danmakuFontScaleFS = 'danmakuFontScaleFS';
  static const String danmakuDuration = 'danmakuDuration';
  static const String danmakuStaticDuration = 'danmakuStaticDuration';
  static const String danmakuStrokeWidth = 'danmakuStrokeWidth';
  static const String danmakuFontWeight = 'danmakuFontWeight';
  static const String danmakuLineHeight = 'danmakuLineHeight';
  static const String danmakuMassiveMode = 'danmakuMassiveMode';
  static const String danmakuStatic2Scroll = 'danmakuStatic2Scroll';
  static const String danmakuShowTopBottom = 'danmakuShowTopBottom';
  static const String danmakuFixedV = 'danmakuFixedV';
  static const String danmakuWeight = 'danmakuWeight';
  static const String danmakuOpacity = 'danmakuOpacity';
  static const String enableShowDanmaku = 'enableShowDanmaku';
  static const String enableLongShowControl = 'enableLongShowControl';
  static const String bufferSize = 'bufferSize';
  static const String bufferSec = 'bufferSec';
  static const String audioOutput = 'audioOutput';
  static const String videoSync = 'videoSync';
  static const String autosync = 'autosync';
  static const String fullScreenMode = 'fullScreenMode';
  static const String btmProgressBehavior = 'btmProgressBehavior';
  static const String useRelativeSlide = 'useRelativeSlide';
  static const String sliderDuration = 'sliderDuration';
  static const String cacheVideoFit = 'cacheVideoFit';
  static const String pictureAdjust = 'pictureAdjust';
  static const String pictureAdjustPresets = 'pictureAdjustPresets';
  static const String setSystemBrightness = 'setSystemBrightness';
  static const String playerVolume = 'playerVolume';
  static const String maxVolume = 'maxVolume';
  static const String angleDegrees = 'angleDegrees';
  static const String fastForBackwardDuration = 'fastForBackwardDuration';
  static const String enableQuickDouble = 'enableQuickDouble';
  static const String fullScreenGestureReverse = 'fullScreenGestureReverse';
  static const String showSeekPreview = 'showSeekPreview';
  static const String showViewPoints = 'showViewPoints';
  static const String showRelatedVideo = 'showRelatedVideo';
  static const String darkVideoPage = 'darkVideoPage';
  static const String preInitPlayer = 'preInitPlayer';
  static const String removeSafeArea = 'removeSafeArea';
  static const String autoPiP = 'autoPiP';
  static const String enableHA = 'enableHA';
  static const String hardwareDecoding = 'hardwareDecoding';
  static const String playSpeedDefault = 'playSpeedDefault';
  static const String longPressSpeedDefault = 'longPressSpeedDefault';
  static const String showFSActionItem = 'showFSActionItem';
  static const String enableShrinkVideoSize = 'enableShrinkVideoSize';
  static const String enableSlideVolumeBrightness =
      'enableSlideVolumeBrightness';
  static const String enableSlideFS = 'enableSlideFS';
  static const String enableDragSubtitle = 'enableDragSubtitle';
  static const String showFsScreenshotBtn = 'showFsScreenshotBtn';
  static const String showFsLockBtn = 'showFsLockBtn';
  static const String keyboardControl = 'keyboardControl';
  static const String uiScale = 'uiScale';
  static const String autoEnterFullScreen = 'autoEnterFullScreen';
  static const String autoExitFullscreen = 'autoExitFullscreen';
  static const String autoPlayEnable = 'autoPlayEnable';
  static const String enableVerticalExpand = 'enableVerticalExpand';
  static const String pipNoDanmaku = 'pipNoDanmaku';
  static const String showWindowTitleBar = 'showWindowTitleBar';
  static const String feedBackEnable = 'feedBackEnable';
  static const String touchSlopH = 'touchSlopH';
  static const String horizontalScreen = 'horizontalScreen';
  static const String playRepeat = 'playRepeat';
  static const String audioNormalization = 'audioNormalization';
  static const String fallbackNormalization = 'fallbackNormalization';
  static const String historyPause = 'historyPause';
  static const String continuePlayingPart = 'continuePlayingPart';
  static const String enableTapDm = 'enableTapDm';
  static const String mergeDanmaku = 'mergeDanmaku';
  static const String enableAutoLongPressSpeed = 'enableAutoLongPressSpeed';
  static const String horizontalSeasonPanel = 'horizontalSeasonPanel';
  static const String horizontalPreview = 'horizontalPreview';
  static const String reverseFromFirst = 'reverseFromFirst';
  static const String showDmChart = 'showDmChart';

  static const String pageTransition = 'pageTransition';
  static const String dynamicColor = 'dynamicColor';
  static const String schemeVariant = 'schemeVariant';
  static const String windowSize = 'windowSize';
  static const String isWindowMaximized = 'isWindowMaximized';
  static const String closeToTray = 'close_to_tray';
  static const String trayHintShown = 'tray_hint_shown';
  static const String enableLog = 'enableLog';
  static const String badCertificateCallback = 'badCertificateCallback';
  static const String toastOpacity = 'toastOpacity';
  static const String displayMode = 'displayMode';
  static const String downloadPath = 'downloadPath';
  static const String cacheDownloadPath = 'cacheDownloadPath';

  // ===== 外观设置相关 =====
  static const String appFontWeight = 'appFontWeight';
  static const String defaultTextScale = 'textScale';
  static const String floatingNavBar = 'floatingNavBar';
  static const String barHideType = 'barHideType';
  static const String defaultHomePage = 'defaultHomePage';
  static const String springDescription = 'springDescription';
  static const String navBarSort = 'navBarSort';
  static const String mobileNavMaxSlots = 'mobileNavMaxSlots';
  // 导航栏编辑时保存的全部枚举值快照，用于区分"用户主动取消"和"新版本新增枚举"
  static const String navBarSeenValues = 'navBarSeenValues';
  // iOS 曾因平台限制自动移除网盘 Tab；升级后按版本恢复一次，之后尊重用户隐藏选择。
  static const String cloudIosNavigationMigration =
      'cloud_ios_navigation_migration_v1';
  static const String directExitOnBack = 'directExitOnBack';
  static const String smallCardWidth = 'smallCardWidth';
  static const String recommendCardWidth = 'recommendCardWidth';
  static const String hideTopBar = 'hideSearchBar';
  static const String hideBottomBar = 'hideTabBar';
  static const String navigationBarStyle = 'navigation_bar_style';

  // ===== 内置浏览器 =====
  static const String homeBrowserUrl = 'homeBrowserUrl';
  static const String browserSearchEngine = 'browserSearchEngine';
  static const String browserSearchTemplate = 'browserSearchTemplate';
  static const String browserTabs = 'browserTabs';
  static const String browserActiveTab = 'browserActiveTab';
  static const String browserBookmarks = 'browserBookmarks';
  static const String browserHistory = 'browserHistory';
  static const String browserDesktopMode = 'browserDesktopMode';
  static const String browserSiteUa = 'browserSiteUa';
  static const String browserDownloadAsk = 'browserDownloadAsk';
  static const String browserPosterMode = 'browserPosterMode';
  static const String browserPosterHeightPercent = 'browserPosterHeightPercent';
  static const String browserDownloads = 'browserDownloads';

  // ===== Web Tab =====
  static const String webTabCurrentId = 'web_tab_current_id';
  static const String webTabDsUuid = 'web_ds_uuid';

  // ===== 其它设置 =====
  static const String refreshDragPercentage = 'refreshDragPercentage';
  static const String refreshDisplacement = 'refreshDisplacement';
  static const String autoClearCache = 'autoClearCache';
  static const String maxCacheSize = 'maxCacheSize';
  static const String autoUpdate = 'autoUpdate';
  static const String enableHttp2 = 'enableHttp2';
  static const String enableSystemProxy = 'enableSystemProxy';
  static const String systemProxyHost = 'systemProxyHost';
  static const String systemProxyPort = 'systemProxyPort';
  static const String slideDismissReplyPage = 'slideDismissReplyPage';

  // ===== WebDAV 设置 =====
  static const String webdavUri = 'webdav_uri';
  static const String webdavUsername = 'webdav_username';
  static const String webdavPassword = 'webdav_password';
  static const String webdavDirectory = 'webdav_directory';

  // ===== 调试日志总开关 =====
  static const String enableDebugLog = 'enableDebugLog';

  // ===== 悬浮日志 =====
  static const String floatingLogEnabled = 'floatingLogEnabled';
  static const String floatingLogFabPos = 'floatingLogFabPos';
  static const String floatingLogWinRect = 'floatingLogWinRect';
  static const String floatingLogWinPreset = 'floatingLogWinPreset';
  static const String floatingLogWinMode = 'floatingLogWinMode';
  static const String floatingLogFontSize = 'floatingLogFontSize';
  static const String floatingLogOpacity = 'floatingLogOpacity';
  static const String floatingLogBuffer = 'floatingLogBuffer';

  static const String lastSelectedSiteKey = 'last_selected_site_key';

  static const String localFileScanPaths = 'local_file_scan_paths';

  // ===== 弹幕API配置 =====
  static const String danmakuApis = 'danmaku_apis';
  static const String danmakuCurrentKey = 'danmaku_current_key';
  static const String danmakuAutoMatch = 'danmaku_auto_match';

  // ===== 弹幕颜色色盘 =====
  static const String danmakuRandomColors = 'danmaku_random_colors';
  static const String danmakuGradientColors = 'danmaku_gradient_colors';

  // ===== TMDB 配置 =====
  static const String tmdbAccessToken = 'tmdb_access_token';
  static const String tmdbApiProxy = 'tmdb_api_proxy';
  static const String tmdbImageProxy = 'tmdb_image_proxy';
  static const String tmdbEnabled = 'tmdb_enabled'; // 总开关
  static const String tmdbSiteEnabledMap = 'tmdb_site_enabled_map'; // 站点启用状态Map

  // 直播配置
  static const String liveConfigs = 'live_configs';
  static const String liveCurrentKey = 'live_current_key';
  static const String liveDesktopPlayerRatio = 'live_desktop_player_ratio';

  // 小说阅读器设置
  static const String novelFontSize = 'novelFontSize';
  static const String novelLineHeight = 'novelLineHeight';
  static const String novelThemeIndex = 'novelThemeIndex';
  static const String novelParagraphGap = 'novelParagraphGap';
  static const String novelPagedMode = 'novelPagedMode';
  static const String novelLetterSpacing = 'novelLetterSpacing';
  static const String novelPagePadding = 'novelPagePadding';
  static const String novelFontKey = 'novelFontKey';
  static const String novelCustomFontFamily = 'novelCustomFontFamily';
  static const String novelScreenDim = 'novelScreenDim';
  static const String novelPageAnim = 'novelPageAnim';
  static const String ttsRate = 'ttsRate';
  static const String ttsVoiceKey = 'ttsVoiceKey';
  static const String ttsEngine = 'ttsEngine';
  static const String ttsNetworkRate = 'ttsNetworkRate';
  static const String ttsNetworkVoices = 'ttsNetworkVoices';
  static const String ttsNetworkVoiceId = 'ttsNetworkVoiceId';
  static const String novelTtsFollow = 'novelTtsFollow';
  static const String novelBookmarksPrefix = 'novel_bookmarks_';
  static const String novelPurifyRulesPrefix = 'novel_purify_rules_';

  // ===== WiFi 互传 =====
  static const String transferAutoStart = 'transfer_auto_start';

  // ===== 漫画阅读器设置 =====
  static const String mangaReadMode = 'manga_read_mode'; // 0=纵向, 1=横向, 2=条漫
  static const String mangaAutoScroll = 'manga_auto_scroll';
  static const String mangaAutoScrollSpeed = 'manga_auto_scroll_speed';
  static const String mangaZoomLevel = 'manga_zoom_level';
  static const String mangaPageIndex = 'manga_page_index_';
  static const String mangaScrollOffset = 'manga_scroll_offset_';

  // ===== 音乐播放器设置 =====
  static const String musicPlayMode = 'music_play_mode';
  static const String musicPlayerPosition = 'music_player_position';
  static const String globalMusicOverlayPosition =
      'global_music_overlay_position';

  // ===== 智能广告过滤 =====
  static const String enableAdBlock = 'enableAdBlock';

  // ===== 字幕翻译 =====
  static const String subTransEnabled = 'subtitleTranslationEnabled';
  static const String subTransTargetLang = 'subtitleTranslationTargetLang';
  static const String subTransProvider = 'subtitleTranslationProvider';
  static const String subTransBaiduAppId = 'subtitleTranslationBaiduAppId';
  static const String subTransBaiduSecret = 'subtitleTranslationBaiduSecret';
  static const String subTransBaiduModel = 'subtitleTranslationBaiduModel';
  static const String subTransAzureKey = 'subtitleTranslationAzureKey';
  static const String subTransAzureRegion = 'subtitleTranslationAzureRegion';
  static const String subTransAutoApply = 'subtitleTranslationAutoApply';

  // ===== MDK 内核缓冲配置 =====
  static const String mdkBufferMin = 'mdkBufferMin'; // 最小缓冲时长（毫秒）
  static const String mdkBufferMax = 'mdkBufferMax'; // 最大缓冲时长（毫秒）

  // ===== 手动源配置 =====
  static const String manualConfigKey = 'manual_source';

  // ===== AI 助手配置 =====
  static const String aiApiBaseUrl = 'ai_api_base_url';
  static const String aiApiKey = 'ai_api_key';
  static const String aiModel = 'ai_model';
  static const String aiMaxToolCalls = 'ai_max_tool_calls';

  // ===== 背景壁纸 =====
  static const String bgEnabled = 'bgEnabled'; // bool 总开关
  static const String bgSourceType = 'bgSourceType'; // int BgSourceType.index
  static const String bgGradientIndex = 'bgGradientIndex'; // int 0..6
  static const String bgPresetIndex = 'bgPresetIndex'; // int 1..15
  static const String bgCustomPath = 'bgCustomPath'; // String
  static const String bgOpacity = 'bgOpacity'; // double 0..1
  static const String bgBlur = 'bgBlur'; // double 0..1
  static const String bgTint = 'bgTint'; // double 0..1

  // ===== 全屏信息显示位置 =====
  // 位置值：0=关 / 1=左上 / 2=右上 / 3=左下 / 4=右下
  static const String batteryPosition = 'batteryPosition';
  static const String infoTimePosition = 'infoTimePosition';
  static const String infoFpsPosition = 'infoFpsPosition';
  static const String infoResolutionPosition = 'infoResolutionPosition';
  static const String infoProgressPosition = 'infoProgressPosition';
  static const String infoSpeedPosition = 'infoSpeedPosition';
  static const String infoBadgeStyle = 'infoBadgeStyle';
}

abstract final class VideoBoxKey {
  static const String cacheVideoFit = 'cacheVideoFit';
  static const String playRepeat = 'playRepeat';
  static const String playSpeedDefault = 'playSpeedDefault';
  static const String longPressSpeedDefault = 'longPressSpeedDefault';
  static const String speedsList = 'speedsList';
}

abstract final class LocalCacheKey {
  static const String blackMids = 'blackMids';
  static const String danmakuFilterRules = 'danmakuFilterRules';
  static const String buvid = 'buvid';
  static const String historyPause = 'historyPause';
}

abstract final class EmbyStorageKeys {
  static const String servers = 'emby_servers'; // List<Map>
  static const String currentServerId = 'emby_current_server_id';
  // Token 存储，key 为 'emby_token_${serverId}'
  static const String tokenPrefix = 'emby_token_';
  static const String downloadList = 'emby_download_list';
}

abstract final class JellyfinStorageKeys {
  static const String servers = 'jellyfin_servers';
  static const String currentServerId = 'jellyfin_current_server_id';
  static const String tokenPrefix = 'jellyfin_token_';
  static const String downloadList = 'jellyfin_download_list';
}

abstract final class AlistStorageKeys {
  // ===== 服务器配置 =====
  /// 服务器列表存储键（`List<Map<String, dynamic>>`）
  static const String servers = 'alist_servers';

  /// 当前选中的服务器 ID
  static const String currentServerId = 'alist_current_server_id';

  /// Token 前缀，实际存储键为 'alist_token_{serverId}'
  static const String tokenPrefix = 'alist_token_';

  // ===== 下载 =====
  static const String downloadRecords = 'alist_download_records';
  static const String maxRunningTaskCount = 'alist_max_running_task';

  // ===== 文件相关 =====
  static const String filePasswords = 'alist_file_passwords';
  static const String fileViewingRecords = 'alist_file_viewing_records';
  static const String favorites = 'alist_favorites';

  // ===== 设置项 =====
  static const String ignoreSSLError = 'alist_ignore_ssl_error';
  static const String fileNameMaxLines = 'alist_file_name_max_lines';
  static const String fileSortWayIndex = 'alist_file_sort_index';
  static const String fileSortWayUp = 'alist_file_sort_up';
  static const String alistViewMode = 'alist_view_mode';
}

abstract final class WebDavStorageKeys {
  static const String servers = 'webdav_servers';
  static const String currentId = 'webdav_current_id';
}

abstract final class FtpStorageKeys {
  static const String servers = 'ftp_servers';
  static const String currentId = 'ftp_current_id';
}

abstract final class SmbStorageKeys {
  static const String servers = 'smb_servers';
  static const String currentId = 'smb_current_id';
}

abstract final class FnosStorageKeys {
  /// 服务器列表 List<Map>
  static const String servers = 'fnos_servers';

  /// 当前选中的服务器 ID
  static const String currentServerId = 'fnos_current_server_id';

  /// Token 前缀，实际存储键 = 'fnos_token_{serverId}'
  static const String tokenPrefix = 'fnos_token_';
}

// ============================================================================
// 洛雪音乐（LxMusic）存储键
// ============================================================================
abstract final class LxMusicStorageKeys {
  /// 主 box：脚本、激活ID、缓存、搜索历史、收藏
  static const String box = 'lx_music';

  /// 下载 box：下载队列、已下载列表
  static const String downloadBox = 'lx_download';

  // ===== 主 box 内的 key =====
  static const String scripts = 'scripts';
  static const String activeScriptId = 'active_script_id';
  static const String searchHistory = 'search_history';
  static const String favorites = 'lx_favorites';

  // ===== 下载 box 内的 key =====
  static const String downloadQueue = 'download_queue';
  static const String downloadedSongs = 'downloaded_songs';
}

/// 缓存下载相关
abstract final class DownloadStorageKeys {
  /// Hive Box 名称
  static const String boxName = 'download_entries';

  /// 下载目录名（位于 ApplicationSupport 下）
  static const String downloadDirName = 'downloads';
}
