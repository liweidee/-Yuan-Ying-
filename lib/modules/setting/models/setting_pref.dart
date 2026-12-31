import 'package:get/get.dart';
import 'package:yuanying/common/assets.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/models/common/bar_hide_type.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/models/common/bg_source_type.dart';

/// 外观设置偏好管理
abstract final class SettingPref {
  // ============================================================
  // Windows 桌面关闭行为
  // ============================================================

  static bool get closeToTray =>
      StorageManager.getSetting<bool>(SettingBoxKey.closeToTray) ?? false;

  static set closeToTray(bool value) =>
      StorageManager.setSetting(SettingBoxKey.closeToTray, value);

  static bool get trayHintShown =>
      StorageManager.getSetting<bool>(SettingBoxKey.trayHintShown) ?? false;

  static set trayHintShown(bool value) =>
      StorageManager.setSetting(SettingBoxKey.trayHintShown, value);

  // ============================================================
  // 字体
  // ============================================================

  static int get appFontWeight {
    final dynamic raw = StorageManager.getSetting<dynamic>(
      SettingBoxKey.appFontWeight,
    );
    if (raw is int) return raw;
    if (raw is bool) {
      final fixed = raw ? 4 : -1;
      StorageManager.setSetting(SettingBoxKey.appFontWeight, fixed);
      return fixed;
    }
    return -1;
  }

  static set appFontWeight(int v) {
    StorageManager.setSetting(SettingBoxKey.appFontWeight, v);
  }

  static double get defaultTextScale =>
      StorageManager.getSetting<double>(SettingBoxKey.defaultTextScale) ?? 1.0;
  static set defaultTextScale(double v) =>
      StorageManager.setSetting(SettingBoxKey.defaultTextScale, v);

  // ============================================================
  // 界面缩放
  // ============================================================

  static double get uiScale =>
      StorageManager.getSetting<double>(SettingBoxKey.uiScale) ?? 1.0;
  static set uiScale(double v) =>
      StorageManager.setSetting(SettingBoxKey.uiScale, v);

  // ============================================================
  // 页面过渡动画
  // ============================================================

  static Transition get pageTransition {
    // 修复：从存储读取 int，安全转换为 Transition
    final index = StorageManager.getSetting<int>(SettingBoxKey.pageTransition);
    if (index == null || index < 0 || index >= Transition.values.length) {
      return Transition.cupertino;
    }
    return Transition.values[index];
  }

  static set pageTransition(Transition v) =>
      StorageManager.setSetting(SettingBoxKey.pageTransition, v.index);

  // ============================================================
  // 列表宽度
  // ============================================================

  static double get recommendCardWidth =>
      StorageManager.getSetting<double>(SettingBoxKey.recommendCardWidth) ??
      240.0;
  static set recommendCardWidth(double v) =>
      StorageManager.setSetting(SettingBoxKey.recommendCardWidth, v);

  static double get smallCardWidth =>
      StorageManager.getSetting<double>(SettingBoxKey.smallCardWidth) ?? 240.0;
  static set smallCardWidth(double v) =>
      StorageManager.setSetting(SettingBoxKey.smallCardWidth, v);

  // ============================================================
  // 底栏
  // ============================================================

  static bool get floatingNavBar =>
      StorageManager.getSetting<bool>(SettingBoxKey.floatingNavBar) ?? false;
  static set floatingNavBar(bool v) =>
      StorageManager.setSetting(SettingBoxKey.floatingNavBar, v);

  // ============================================================
  // 播放页
  // ============================================================

  static bool get removeSafeArea =>
      StorageManager.getSetting<bool>(SettingBoxKey.removeSafeArea) ?? false;
  static set removeSafeArea(bool v) =>
      StorageManager.setSetting(SettingBoxKey.removeSafeArea, v);

  static bool get darkVideoPage =>
      StorageManager.getSetting<bool>(SettingBoxKey.darkVideoPage) ?? false;
  static set darkVideoPage(bool v) =>
      StorageManager.setSetting(SettingBoxKey.darkVideoPage, v);

  // ============================================================
  // 顶/底栏收齐
  // ============================================================

  static BarHideType get barHideType {
    final index = StorageManager.getSetting<int>(SettingBoxKey.barHideType);
    return BarHideType.values[index ?? BarHideType.sync.index];
  }

  static set barHideType(BarHideType v) =>
      StorageManager.setSetting(SettingBoxKey.barHideType, v.index);

  static bool get hideTopBar =>
      StorageManager.getSetting<bool>(SettingBoxKey.hideTopBar) ?? true;
  static set hideTopBar(bool v) =>
      StorageManager.setSetting(SettingBoxKey.hideTopBar, v);

  static bool get hideBottomBar =>
      StorageManager.getSetting<bool>(SettingBoxKey.hideBottomBar) ?? false;
  static set hideBottomBar(bool v) =>
      StorageManager.setSetting(SettingBoxKey.hideBottomBar, v);

  // ============================================================
  // 默认启动页
  // ============================================================

  static NavigationBarType get defaultHomePage {
    final index = StorageManager.getSetting<int>(SettingBoxKey.defaultHomePage);
    if (index == null ||
        index < 0 ||
        index >= NavigationBarType.values.length) {
      return NavigationBarType.home;
    }
    return NavigationBarType.values[index];
  }

  static set defaultHomePage(NavigationBarType v) =>
      StorageManager.setSetting(SettingBoxKey.defaultHomePage, v.index);

  // ============================================================
  // 弹簧参数
  // ============================================================

  static List<double> get springDescription =>
      StorageManager.getSetting<List<double>>(
        SettingBoxKey.springDescription,
      ) ??
      [0.5, 100.0, 2.2 * 7.071];
  static set springDescription(List<double> v) =>
      StorageManager.setSetting(SettingBoxKey.springDescription, v);

  // ============================================================
  // Navbar排序
  // ============================================================

  static List<int>? get navBarSort =>
      StorageManager.getSetting<List<int>>(SettingBoxKey.navBarSort);
  static set navBarSort(List<int>? v) =>
      StorageManager.setSetting(SettingBoxKey.navBarSort, v);

  static int get mobileNavMaxSlots {
    final value = StorageManager.getSetting<int>(
      SettingBoxKey.mobileNavMaxSlots,
    );
    return (value ?? maxMobileNavSlots)
        .clamp(minMobileNavSlots, maxMobileNavSlots)
        .toInt();
  }

  static set mobileNavMaxSlots(int value) => StorageManager.setSetting(
    SettingBoxKey.mobileNavMaxSlots,
    value.clamp(minMobileNavSlots, maxMobileNavSlots).toInt(),
  );

  // ============================================================
  // 其它设置
  // ============================================================

  static bool get badCertificateCallback =>
      StorageManager.getSetting<bool>(SettingBoxKey.badCertificateCallback) ??
      false;
  static set badCertificateCallback(bool v) =>
      StorageManager.setSetting(SettingBoxKey.badCertificateCallback, v);

  static bool get enableHttp2 =>
      StorageManager.getSetting<bool>(SettingBoxKey.enableHttp2) ?? false;
  static set enableHttp2(bool v) =>
      StorageManager.setSetting(SettingBoxKey.enableHttp2, v);

  static double get touchSlopH =>
      StorageManager.getSetting<double>(SettingBoxKey.touchSlopH) ?? 40.0;
  static set touchSlopH(double v) =>
      StorageManager.setSetting(SettingBoxKey.touchSlopH, v);

  static double get refreshDragPercentage =>
      StorageManager.getSetting<double>(SettingBoxKey.refreshDragPercentage) ??
      0.25;
  static set refreshDragPercentage(double v) =>
      StorageManager.setSetting(SettingBoxKey.refreshDragPercentage, v);

  static double get refreshDisplacement =>
      StorageManager.getSetting<double>(SettingBoxKey.refreshDisplacement) ??
      40.0;
  static set refreshDisplacement(double v) =>
      StorageManager.setSetting(SettingBoxKey.refreshDisplacement, v);

  static bool get autoClearCache =>
      StorageManager.getSetting<bool>(SettingBoxKey.autoClearCache) ?? false;
  static set autoClearCache(bool v) =>
      StorageManager.setSetting(SettingBoxKey.autoClearCache, v);

  static num get maxCacheSize =>
      StorageManager.getSetting<num>(SettingBoxKey.maxCacheSize) ?? 0;
  static set maxCacheSize(num v) =>
      StorageManager.setSetting(SettingBoxKey.maxCacheSize, v);

  static bool get autoUpdate =>
      StorageManager.getSetting<bool>(SettingBoxKey.autoUpdate) ?? true;
  static set autoUpdate(bool v) =>
      StorageManager.setSetting(SettingBoxKey.autoUpdate, v);

  static bool get slideDismissReplyPage =>
      StorageManager.getSetting<bool>(SettingBoxKey.slideDismissReplyPage) ??
      false;
  static set slideDismissReplyPage(bool v) =>
      StorageManager.setSetting(SettingBoxKey.slideDismissReplyPage, v);

  static bool get enableShrinkVideoSize =>
      StorageManager.getSetting<bool>(SettingBoxKey.enableShrinkVideoSize) ??
      true;
  static set enableShrinkVideoSize(bool v) =>
      StorageManager.setSetting(SettingBoxKey.enableShrinkVideoSize, v);

  static bool get feedBackEnable =>
      StorageManager.getSetting<bool>(SettingBoxKey.feedBackEnable) ?? false;
  static set feedBackEnable(bool v) =>
      StorageManager.setSetting(SettingBoxKey.feedBackEnable, v);

  // ============================================================
  // 代理设置
  // ============================================================

  static bool get enableSystemProxy =>
      StorageManager.getSetting<bool>(SettingBoxKey.enableSystemProxy) ?? false;
  static set enableSystemProxy(bool v) =>
      StorageManager.setSetting(SettingBoxKey.enableSystemProxy, v);

  static String get systemProxyHost =>
      StorageManager.getSetting<String>(SettingBoxKey.systemProxyHost) ?? '';
  static set systemProxyHost(String v) =>
      StorageManager.setSetting(SettingBoxKey.systemProxyHost, v);

  static String get systemProxyPort =>
      StorageManager.getSetting<String>(SettingBoxKey.systemProxyPort) ?? '';
  static set systemProxyPort(String v) =>
      StorageManager.setSetting(SettingBoxKey.systemProxyPort, v);

  // ============================================================
  // WebDAV 设置
  // ============================================================

  static String get webdavUri =>
      StorageManager.getSetting<String>(SettingBoxKey.webdavUri) ?? '';
  static set webdavUri(String v) =>
      StorageManager.setSetting(SettingBoxKey.webdavUri, v);

  static String get webdavUsername =>
      StorageManager.getSetting<String>(SettingBoxKey.webdavUsername) ?? '';
  static set webdavUsername(String v) =>
      StorageManager.setSetting(SettingBoxKey.webdavUsername, v);

  static String get webdavPassword =>
      StorageManager.getSetting<String>(SettingBoxKey.webdavPassword) ?? '';
  static set webdavPassword(String v) =>
      StorageManager.setSetting(SettingBoxKey.webdavPassword, v);

  static String get webdavDirectory =>
      StorageManager.getSetting<String>(SettingBoxKey.webdavDirectory) ?? '/';
  static set webdavDirectory(String v) =>
      StorageManager.setSetting(SettingBoxKey.webdavDirectory, v);

  // ============================================================
  // 返回时直接退出
  // ============================================================

  static bool get directExitOnBack =>
      StorageManager.getSetting<bool>(SettingBoxKey.directExitOnBack) ?? false;
  static set directExitOnBack(bool v) =>
      StorageManager.setSetting(SettingBoxKey.directExitOnBack, v);

  static const NavigationBarStyle defaultNavigationBarStyle =
      NavigationBarStyle.defaultCompact;

  static NavigationBarStyle resolveNavigationBarStyle(int? index) {
    if (index == null ||
        index < 0 ||
        index >= NavigationBarStyle.values.length) {
      return defaultNavigationBarStyle;
    }
    return NavigationBarStyle.values[index];
  }

  static NavigationBarStyle get navigationBarStyle {
    final index = StorageManager.getSetting<int>(
      SettingBoxKey.navigationBarStyle,
    );
    return resolveNavigationBarStyle(index);
  }

  static set navigationBarStyle(NavigationBarStyle v) =>
      StorageManager.setSetting(SettingBoxKey.navigationBarStyle, v.index);

  static bool get enableDebugLog =>
      StorageManager.getSetting<bool>(SettingBoxKey.enableDebugLog) ?? false;
  static set enableDebugLog(bool v) =>
      StorageManager.setSetting(SettingBoxKey.enableDebugLog, v);

  // ============================================================
  // 悬浮日志
  // ============================================================

  static bool get floatingLogEnabled =>
      StorageManager.getSetting<bool>(SettingBoxKey.floatingLogEnabled) ??
      false;
  static set floatingLogEnabled(bool v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogEnabled,
      v,
    ).catchError((Object _) {});
  }

  static List<double>? get floatingLogFabPos {
    final value = StorageManager.getSetting<List>(
      SettingBoxKey.floatingLogFabPos,
    );
    if (value == null || value.length != 2) return null;
    try {
      return value.map((e) => (e as num).toDouble()).toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  static set floatingLogFabPos(List<double>? v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogFabPos,
      v,
    ).catchError((Object _) {});
  }

  static List<double>? get floatingLogWinRect {
    final value = StorageManager.getSetting<List>(
      SettingBoxKey.floatingLogWinRect,
    );
    if (value == null || value.length != 4) return null;
    try {
      return value.map((e) => (e as num).toDouble()).toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  static set floatingLogWinRect(List<double>? v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogWinRect,
      v,
    ).catchError((Object _) {});
  }

  static String get floatingLogWinPreset =>
      StorageManager.getSetting<String>(
        SettingBoxKey.floatingLogWinPreset,
      ) ??
      'half';
  static set floatingLogWinPreset(String v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogWinPreset,
      v,
    ).catchError((Object _) {});
  }

  static String get floatingLogWinMode =>
      StorageManager.getSetting<String>(
        SettingBoxKey.floatingLogWinMode,
      ) ??
      'pro';
  static set floatingLogWinMode(String v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogWinMode,
      v,
    ).catchError((Object _) {});
  }

  static int get floatingLogFontSize =>
      StorageManager.getSetting<int>(SettingBoxKey.floatingLogFontSize) ?? 1;
  static set floatingLogFontSize(int v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogFontSize,
      v,
    ).catchError((Object _) {});
  }

  static int get floatingLogOpacity =>
      StorageManager.getSetting<int>(SettingBoxKey.floatingLogOpacity) ?? 2;
  static set floatingLogOpacity(int v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogOpacity,
      v,
    ).catchError((Object _) {});
  }

  static int get floatingLogBuffer =>
      StorageManager.getSetting<int>(SettingBoxKey.floatingLogBuffer) ?? 2;
  static set floatingLogBuffer(int v) {
    StorageManager.setSetting(
      SettingBoxKey.floatingLogBuffer,
      v,
    ).catchError((Object _) {});
  }

  // ============================================================
  // 弹幕API配置
  // ============================================================

  static List<Map<String, dynamic>> get danmakuApis {
    final data = StorageManager.getSetting<List<dynamic>>(
      SettingBoxKey.danmakuApis,
    );
    if (data == null) return [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static set danmakuApis(List<Map<String, dynamic>> v) =>
      StorageManager.setSetting(SettingBoxKey.danmakuApis, v);

  static String get danmakuCurrentKey =>
      StorageManager.getSetting<String>(SettingBoxKey.danmakuCurrentKey) ?? '';
  static set danmakuCurrentKey(String v) =>
      StorageManager.setSetting(SettingBoxKey.danmakuCurrentKey, v);

  static bool get danmakuAutoMatch =>
      StorageManager.getSetting<bool>(SettingBoxKey.danmakuAutoMatch) ?? false;
  static set danmakuAutoMatch(bool v) =>
      StorageManager.setSetting(SettingBoxKey.danmakuAutoMatch, v);

  // ============================================================
  // 直播桌面布局
  // ============================================================

  static double get liveDesktopPlayerRatio {
    final value =
        StorageManager.getSetting<double>(
          SettingBoxKey.liveDesktopPlayerRatio,
        ) ??
        0.62;
    return value.isFinite ? value : 0.62;
  }

  static set liveDesktopPlayerRatio(double v) =>
      StorageManager.setSetting(SettingBoxKey.liveDesktopPlayerRatio, v);

  // ============================================================
  // TMDB 配置
  // ============================================================

  static String get tmdbAccessToken =>
      StorageManager.getSetting<String>(SettingBoxKey.tmdbAccessToken) ?? '';
  static set tmdbAccessToken(String v) =>
      StorageManager.setSetting(SettingBoxKey.tmdbAccessToken, v);

  static String get tmdbApiProxy =>
      StorageManager.getSetting<String>(SettingBoxKey.tmdbApiProxy) ??
      'https://api.tmdb.org';
  static set tmdbApiProxy(String v) =>
      StorageManager.setSetting(SettingBoxKey.tmdbApiProxy, v);

  static String get tmdbImageProxy =>
      StorageManager.getSetting<String>(SettingBoxKey.tmdbImageProxy) ??
      'https://images.tmdb.org/t/p';
  static set tmdbImageProxy(String v) =>
      StorageManager.setSetting(SettingBoxKey.tmdbImageProxy, v);

  // ============================================================
  // 智能广告过滤
  // ============================================================

  /// 是否启用 M3U8 广告过滤（实验性功能，默认关闭）
  static bool get enableAdBlock =>
      StorageManager.getSetting<bool>(SettingBoxKey.enableAdBlock) ?? false;
  static set enableAdBlock(bool v) =>
      StorageManager.setSetting(SettingBoxKey.enableAdBlock, v);

  // ===== 背景壁纸 =====
  static bool get bgEnabled =>
      StorageManager.getSetting<bool>(SettingBoxKey.bgEnabled) ?? false;
  static set bgEnabled(bool v) =>
      StorageManager.setSetting(SettingBoxKey.bgEnabled, v);

  static int get bgSourceTypeIndex =>
      StorageManager.getSetting<int>(SettingBoxKey.bgSourceType) ?? 0;
  static set bgSourceTypeIndex(int v) =>
      StorageManager.setSetting(SettingBoxKey.bgSourceType, v);

  static int get bgGradientIndex =>
      StorageManager.getSetting<int>(SettingBoxKey.bgGradientIndex) ?? 0;
  static set bgGradientIndex(int v) =>
      StorageManager.setSetting(SettingBoxKey.bgGradientIndex, v);

  static int normalizeBgPresetIndex(int value) =>
      value.clamp(1, Assets.bgCount);

  static int _readBgPresetIndex(dynamic raw) {
    if (raw is int) return normalizeBgPresetIndex(raw);
    if (raw is double && raw.isFinite) {
      return normalizeBgPresetIndex(raw.toInt());
    }
    return 1;
  }

  static int get bgPresetIndex => _readBgPresetIndex(
    StorageManager.getSetting<dynamic>(SettingBoxKey.bgPresetIndex),
  );

  static set bgPresetIndex(int v) => StorageManager.setSetting(
    SettingBoxKey.bgPresetIndex,
    normalizeBgPresetIndex(v),
  );

  /// 修正旧版本可能写入 Hive 的无效预设索引。
  ///
  /// 16..21 收敛到最后一张真实存在的 15 号背景；非正数或错误类型回退到
  /// 1 号。值已经正确时不写 Hive，避免每次启动产生无意义写入。
  static Future<void> repairBackgroundWallpaperStorage() async {
    final raw = StorageManager.getSetting<dynamic>(
      SettingBoxKey.bgPresetIndex,
    );
    if (raw == null) return;
    final normalized = _readBgPresetIndex(raw);
    if (raw is int && raw == normalized) return;
    await StorageManager.setSetting(
      SettingBoxKey.bgPresetIndex,
      normalized,
    );
  }

  static String get bgCustomPath =>
      StorageManager.getSetting<String>(SettingBoxKey.bgCustomPath) ?? '';
  static set bgCustomPath(String v) =>
      StorageManager.setSetting(SettingBoxKey.bgCustomPath, v);

  static double get bgOpacity =>
      StorageManager.getSetting<double>(SettingBoxKey.bgOpacity) ?? 0.6;
  static set bgOpacity(double v) =>
      StorageManager.setSetting(SettingBoxKey.bgOpacity, v);

  static double get bgBlur =>
      StorageManager.getSetting<double>(SettingBoxKey.bgBlur) ?? 0.0;
  static set bgBlur(double v) =>
      StorageManager.setSetting(SettingBoxKey.bgBlur, v);

  static double get bgTint =>
      StorageManager.getSetting<double>(SettingBoxKey.bgTint) ?? 0.0;
  static set bgTint(double v) =>
      StorageManager.setSetting(SettingBoxKey.bgTint, v);

  /// 是否真的激活（开关 + 类型不为空 + 类型对应的数据齐全）
  static bool get bgActive {
    if (!bgEnabled) return false;
    final idx = bgSourceTypeIndex.clamp(0, BgSourceType.values.length - 1);
    final t = BgSourceType.values[idx];
    return switch (t) {
      BgSourceType.none => false,
      BgSourceType.gradient => true,
      BgSourceType.preset => true,
      BgSourceType.custom => bgCustomPath.isNotEmpty,
    };
  }
}
