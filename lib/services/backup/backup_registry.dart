import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/core/constants/pan_driver_storage_keys.dart';
import 'package:yuanying/services/backup/backup_category.dart';
import 'package:yuanying/services/backup/backup_entry.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';

/// 备份清单
///
/// 新增需要备份的 Hive Box 时，只需在 [entries] 里加一行。
/// 未在此声明的 Box 不会被导出。
abstract final class BackupRegistry {
  static const List<BackupEntry> entries = <BackupEntry>[
    // ============================================================
    // settings
    // ============================================================
    BackupEntry(
      boxName: 'setting',
      category: BackupCategory.settings,
      displayName: '基础设置',
    ),
    BackupEntry(
      boxName: 'app_settings',
      category: BackupCategory.settings,
      displayName: '应用设置',
      localOnlyKeys: <String>{
        EmbyStorageKeys.downloadList, // 'emby_download_list'
        JellyfinStorageKeys.downloadList, // 'jellyfin_download_list'
        AlistStorageKeys.downloadRecords, // 'alist_download_records'
        SettingBoxKey.localFileScanPaths, // 'local_file_scan_paths'
        SettingBoxKey.downloadPath, // 'downloadPath'（设备专属绝对路径）
        SettingBoxKey.browserTabs,
        SettingBoxKey.browserActiveTab,
        SettingBoxKey.browserDownloads,
        SettingBoxKey.floatingLogFabPos,
        SettingBoxKey.floatingLogWinRect,
        SettingBoxKey.webTabDsUuid,
      },
    ),
    BackupEntry(
      boxName: 'video_settings',
      category: BackupCategory.settings,
      displayName: '播放器设置',
    ),
    BackupEntry(
      boxName: 'player_settings',
      category: BackupCategory.settings,
      displayName: '播放器设置(旧)',
    ),
    BackupEntry(
      boxName: 'sandbox_pref',
      category: BackupCategory.settings,
      displayName: '沙盒偏好',
    ),
    BackupEntry(
      boxName: StorageKeys.webTabDsBox,
      category: BackupCategory.settings,
      displayName: 'Web Tab 持久化',
    ),
    BackupEntry(
      boxName: PanDriverStorageKeys.box,
      category: BackupCategory.cloud,
      displayName: '本地网盘账号与配置',
    ),

    // ============================================================
    // media
    // ============================================================
    BackupEntry(
      boxName: 'video',
      category: BackupCategory.media,
      displayName: '收藏',
    ),
    BackupEntry(
      boxName: 'historyWord',
      category: BackupCategory.media,
      displayName: '搜索历史',
    ),
    BackupEntry(
      boxName: 'watchProgress',
      category: BackupCategory.media,
      displayName: '观看进度',
    ),
    BackupEntry(
      boxName: 'tmdb_matches',
      category: BackupCategory.media,
      displayName: 'TMDB 匹配记录',
    ),

    // ============================================================
    // sources
    // ============================================================
    BackupEntry(
      boxName: 'custom_sites',
      category: BackupCategory.sources,
      displayName: '自定义站点',
    ),
    BackupEntry(
      boxName: 'config_package',
      category: BackupCategory.sources,
      displayName: '本地配置包',
    ),
    BackupEntry(
      boxName: 'plugin_market',
      category: BackupCategory.sources,
      displayName: '插件市场',
    ),
    BackupEntry(
      boxName: 'lx_music',
      category: BackupCategory.sources,
      displayName: '洛雪音乐',
    ),
    BackupEntry(
      boxName: 'manual_source_meta',
      category: BackupCategory.sources,
      displayName: '手动源元信息',
    ),
    BackupEntry(
      boxName: 'manual_source_order',
      category: BackupCategory.sources,
      displayName: '手动源排序',
    ),
    BackupEntry(
      boxName: 'manual_source_disabled',
      category: BackupCategory.sources,
      displayName: '手动源禁用',
    ),
    BackupEntry(
      boxName: WebHomeStore.configBoxName,
      category: BackupCategory.sources,
      displayName: 'WebHome 全局扩展',
    ),
    BackupEntry(
      boxName: WebHomeStore.userSourceBoxName,
      category: BackupCategory.sources,
      displayName: 'WebHome 用户扩展',
    ),
    BackupEntry(
      boxName: WebHomeStore.settingsBoxName,
      category: BackupCategory.sources,
      displayName: 'WebHome 扩展开关',
      localOnlyKeys: <String>{WebHomeStore.extensionLogsKey},
    ),
    BackupEntry(
      boxName: 'py_source_meta',
      category: BackupCategory.sources,
      displayName: 'PY 源元信息',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.rulesBox,
      category: BackupCategory.sources,
      displayName: '海阔小程序规则',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.groupsBox,
      category: BackupCategory.sources,
      displayName: '海阔小程序分组',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.subscriptionsBox,
      category: BackupCategory.sources,
      displayName: '海阔小程序订阅',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.settingsBox,
      category: BackupCategory.settings,
      displayName: '海阔小程序设置',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.historyBox,
      category: BackupCategory.media,
      displayName: '海阔小程序历史',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.favoritesBox,
      category: BackupCategory.media,
      displayName: '海阔小程序收藏',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.contentHistoryBox,
      category: BackupCategory.media,
      displayName: '海阔小程序内容历史',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.contentCollectionBox,
      category: BackupCategory.media,
      displayName: '海阔小程序内容收藏',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.workspaceBox,
      category: BackupCategory.settings,
      displayName: '海阔小程序工作台',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.homeThemesBox,
      category: BackupCategory.settings,
      displayName: '海阔小程序首页主题',
    ),
    BackupEntry(
      boxName: HikerStorageKeys.ticketsBox,
      category: BackupCategory.settings,
      displayName: '海阔小程序票据',
    ),
  ];

  static List<BackupEntry> byCategory(BackupCategory category) =>
      entries.where((e) => e.category == category).toList();

  static BackupEntry? byName(String boxName) {
    for (final e in entries) {
      if (e.boxName == boxName) return e;
    }
    return null;
  }

  static String fileDisplayName(String id) => switch (id) {
    'net_cloud' => '文析网盘登录与配置',
    _ => id,
  };

  static List<String> displayNamesFor(BackupCategory category) => [
    for (final entry in byCategory(category)) entry.displayName,
    if (category == BackupCategory.cloud) fileDisplayName('net_cloud'),
  ];
}
