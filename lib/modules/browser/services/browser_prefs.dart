/// Browser preference and persistence facade.
///
/// All browser-owned storage keys are read and written through this class.
library;

import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/modules/browser/models/browser_bookmarks.dart';
import 'package:yuanying/modules/browser/models/browser_download.dart';
import 'package:yuanying/modules/browser/models/browser_history.dart';
import 'package:yuanying/modules/browser/models/browser_limits.dart';
import 'package:yuanying/modules/browser/models/browser_session.dart';
import 'package:yuanying/modules/browser/models/search_engines.dart';
import 'package:yuanying/utils/storage_manager.dart';

abstract final class BrowserPrefs {
  static String get _engineKey =>
      StorageManager.getSetting<String>(
        SettingBoxKey.browserSearchEngine,
      ) ??
      'baidu';

  static String get _engineTemplate =>
      StorageManager.getSetting<String>(
        SettingBoxKey.browserSearchTemplate,
      ) ??
      '';

  static List<dynamic> get _tabs =>
      StorageManager.getSetting<List<dynamic>>(
        SettingBoxKey.browserTabs,
      ) ??
      const [];

  static List<dynamic> get _bookmarks =>
      StorageManager.getSetting<List<dynamic>>(
        SettingBoxKey.browserBookmarks,
      ) ??
      const [];

  static List<dynamic> get _history =>
      StorageManager.getSetting<List<dynamic>>(
        SettingBoxKey.browserHistory,
      ) ??
      const [];

  static List<dynamic> get _downloads =>
      StorageManager.getSetting<List<dynamic>>(
        SettingBoxKey.browserDownloads,
      ) ??
      const [];

  // ── 搜索引擎 ──
  static SearchEngine get engine => SearchEngines.resolve(
    key: _engineKey,
    customTemplate: _engineTemplate,
  );

  static String get engineKey => _engineKey;
  static String get engineTemplate => _engineTemplate;

  static void setEngine(SearchEngine engine) {
    StorageManager.setSetting(SettingBoxKey.browserSearchEngine, engine.key);
    if (engine.key == SearchEngines.customKey) {
      StorageManager.setSetting(
        SettingBoxKey.browserSearchTemplate,
        engine.template,
      );
    }
  }

  static void setEngineKey(String key) =>
      StorageManager.setSetting(SettingBoxKey.browserSearchEngine, key);

  static void setCustomTemplate(String template) => StorageManager.setSetting(
    SettingBoxKey.browserSearchTemplate,
    template,
  );

  // ── 起始地址 ──
  static String get startUrl =>
      (StorageManager.getSetting<String>(SettingBoxKey.homeBrowserUrl) ?? '')
          .trim();

  static void setStartUrl(String url) =>
      StorageManager.setSetting(SettingBoxKey.homeBrowserUrl, url.trim());

  // ── 会话 ──
  static BrowserSession loadSession() => decodeBrowserSession(
    _tabs,
    limit: BrowserLimits.sessionTabs,
    activeIndex:
        StorageManager.getSetting<int>(
          SettingBoxKey.browserActiveTab,
        ) ??
        0,
  );

  static void saveSession(List<BrowserSessionTab> tabs, int activeIndex) {
    StorageManager.setSetting(
      SettingBoxKey.browserTabs,
      encodeBrowserSession(tabs),
    );
    StorageManager.setSetting(
      SettingBoxKey.browserActiveTab,
      clampBrowserActiveIndex(activeIndex, tabs.length.clamp(0, 1 << 30)),
    );
  }

  // ── 书签 ──
  static List<BrowserBookmark> loadBookmarks() => [
    for (final raw in _bookmarks) ?BrowserBookmark.fromMap(raw),
  ];

  static void saveBookmarks(List<BrowserBookmark> bookmarks) {
    StorageManager.setSetting(
      SettingBoxKey.browserBookmarks,
      [
        for (final b in BrowserLimits.trimTo(
          bookmarks.toList(),
          BrowserLimits.bookmarks,
        ))
          b.toMap(),
      ],
    );
  }

  // ── 历史 ──
  static List<BrowserHistoryEntry> loadHistory() => [
    for (final raw in _history) ?BrowserHistoryEntry.fromMap(raw),
  ];

  static void saveHistory(List<BrowserHistoryEntry> history) {
    StorageManager.setSetting(
      SettingBoxKey.browserHistory,
      [
        for (final e in BrowserLimits.trimTo(
          history.toList(),
          BrowserLimits.history,
        ))
          e.toMap(),
      ],
    );
  }

  // ── 下载 ──
  static bool get downloadAsk =>
      StorageManager.getSetting<bool>(
        SettingBoxKey.browserDownloadAsk,
      ) ??
      true;

  static set downloadAsk(bool v) =>
      StorageManager.setSetting(SettingBoxKey.browserDownloadAsk, v);

  // ── 起始页海报（'builtin'=内置随机 / 'bing'=必应在线）──
  static bool get posterOnline =>
      (StorageManager.getSetting<String>(
            SettingBoxKey.browserPosterMode,
          ) ??
          'bing') ==
      'bing';

  static set posterOnline(bool v) => StorageManager.setSetting(
    SettingBoxKey.browserPosterMode,
    v ? 'bing' : 'builtin',
  );

  static int get posterHeightPercent =>
      BrowserLimits.normalizePosterHeightPercent(
        StorageManager.getSetting<int>(
          SettingBoxKey.browserPosterHeightPercent,
        ),
      );

  static set posterHeightPercent(int value) => StorageManager.setSetting(
    SettingBoxKey.browserPosterHeightPercent,
    BrowserLimits.normalizePosterHeightPercent(value),
  );

  static List<BrowserDownloadRecord> loadDownloads() => [
    for (final raw in _downloads) ?BrowserDownloadRecord.fromMap(raw),
  ];

  static void saveDownloads(List<BrowserDownloadRecord> records) {
    StorageManager.setSetting(
      SettingBoxKey.browserDownloads,
      [
        for (final d in BrowserLimits.trimTo(
          records.toList(),
          BrowserLimits.downloads,
        ))
          d.toMap(),
      ],
    );
  }

  // ── UA ──
  static bool get globalDesktop =>
      StorageManager.getSetting<bool>(
        SettingBoxKey.browserDesktopMode,
      ) ??
      false;

  static set globalDesktop(bool v) =>
      StorageManager.setSetting(SettingBoxKey.browserDesktopMode, v);

  static Map<String, String> get siteUa {
    final out = <String, String>{};
    final raw =
        StorageManager.getSetting<Map<dynamic, dynamic>>(
          SettingBoxKey.browserSiteUa,
        ) ??
        const <dynamic, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final value = entry.value?.toString() ?? '';
      if (key.isNotEmpty && (value == 'desktop' || value == 'mobile')) {
        out[key] = value;
      }
    }
    return out;
  }

  static void setSiteUa(Map<String, String> value) => StorageManager.setSetting(
    SettingBoxKey.browserSiteUa,
    Map<String, dynamic>.from(value),
  );

  static void setSiteUaFor(String host, String? mode) {
    final map = siteUa;
    if (mode == 'desktop' || mode == 'mobile') {
      map[host] = mode!;
    } else {
      map.remove(host);
    }
    setSiteUa(map);
  }
}
