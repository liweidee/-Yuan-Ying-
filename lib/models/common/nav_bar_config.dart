import 'package:flutter/material.dart';
import 'package:yuanying/models/common/enum_with_label.dart';
import 'package:yuanying/modules/home/views/home_page.dart';
import 'package:yuanying/modules/local_file/views/local_file_page.dart';
import 'package:yuanying/modules/live/views/live_page.dart';
import 'package:yuanying/modules/setting/views/setting_page.dart';
import 'package:yuanying/modules/emby/views/lab_page.dart';
import 'package:yuanying/modules/download/views/cache_manager_page.dart';
import 'package:yuanying/modules/browser/views/browser_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';
import 'package:yuanying/modules/web_tab/views/web_tab_page.dart';
import 'package:yuanying/modules/net_cloud/views/cloud_drive_page.dart';

/// 导航栏类型枚举
enum NavigationBarType implements EnumWithLabel {
  home(
    '首页',
    Icon(Icons.home_outlined, size: 24),
    Icon(Icons.home, size: 24),
    HomePage(),
  ),
  live(
    '直播',
    Icon(Icons.live_tv_outlined, size: 24),
    Icon(Icons.live_tv, size: 24),
    LivePage(),
  ),
  web(
    'Web',
    Icon(Icons.language_outlined, size: 24),
    Icon(Icons.language, size: 24),
    WebTabPage(),
  ),
  localFile(
    '文件',
    Icon(Icons.folder_outlined, size: 24),
    Icon(Icons.folder, size: 24),
    LocalFilePage(),
  ),
  download(
    '下载',
    Icon(Icons.download_outlined, size: 24),
    Icon(Icons.download, size: 24),
    CacheManagerPage(),
  ),
  lab(
    '实验室',
    Icon(Icons.science_outlined, size: 24),
    Icon(Icons.science, size: 24),
    LabPage(),
  ),
  setting(
    '设置',
    Icon(Icons.settings_outlined, size: 24),
    Icon(Icons.settings, size: 24),
    SettingPage(),
  ),
  // Appended intentionally to keep persisted enum indexes stable.
  browser(
    '浏览',
    Icon(Icons.explore_outlined, size: 24),
    Icon(Icons.explore, size: 24),
    BrowserPage(),
  ),
  hiker(
    '小程序',
    Icon(Icons.extension_outlined, size: 24),
    Icon(Icons.extension, size: 24),
    HikerWorkspacePage(),
  ),
  // Appended intentionally to keep persisted enum indexes stable.
  cloud(
    '网盘',
    Icon(Icons.cloud_outlined, size: 24),
    Icon(Icons.cloud, size: 24),
    CloudDrivePage(),
  ),
  ;

  @override
  final String label;
  final Icon icon;
  final Icon selectIcon;
  final Widget page;

  const NavigationBarType(this.label, this.icon, this.selectIcon, this.page);
}

const List<NavigationBarType> navigationBarDisplayOrder = [
  NavigationBarType.home,
  NavigationBarType.live,
  NavigationBarType.web,
  NavigationBarType.cloud,
  NavigationBarType.hiker,
  NavigationBarType.browser,
  NavigationBarType.localFile,
  NavigationBarType.download,
  NavigationBarType.lab,
  NavigationBarType.setting,
];

const int maxMobileNavSlots = 8;
const int minMobileNavSlots = 5;

/// 返回导航项是否可在当前平台展示。
///
/// 网盘的内置解析、文件列表和播放能力不依赖 `pan-driver`；本地驱动不可用时
/// 只影响推送后端选择，不能据此隐藏整个平台入口。
bool navigationBarAvailableOnPlatform(
  NavigationBarType type,
  TargetPlatform platform,
) => true;

enum MobileNavEntryKind { tab, more }

class MobileNavEntry {
  const MobileNavEntry.tab({
    required NavigationBarType this.type,
    required this.pageIndex,
  }) : kind = MobileNavEntryKind.tab;

  const MobileNavEntry.more()
    : kind = MobileNavEntryKind.more,
      type = null,
      pageIndex = null;

  final MobileNavEntryKind kind;
  final NavigationBarType? type;
  final int? pageIndex;

  bool get isMore => kind == MobileNavEntryKind.more;
}

class MobileNavPlan {
  const MobileNavPlan({
    required this.entries,
    required this.overflowEntries,
    required this.selectedDisplayIndex,
  });

  final List<MobileNavEntry> entries;
  final List<MobileNavEntry> overflowEntries;
  final int selectedDisplayIndex;

  bool get hasOverflow => overflowEntries.isNotEmpty;
}

/// 解析移动端非悬浮底栏的展示计划。
///
/// 入口按用户排序展示；空间不足时，先显示前 `maxSlots - 2` 项，再显示
/// “更多”，最后一项仍使用用户排序中的最后入口。折叠后的入口保留真实
/// 页面索引，避免底栏显示位置和页面索引混用。
MobileNavPlan resolveMobileNavPlan({
  required List<NavigationBarType> navigationBars,
  required int selectedIndex,
  int maxSlots = maxMobileNavSlots,
}) {
  if (!navigationBars.contains(NavigationBarType.setting)) {
    throw StateError('移动端导航栏必须包含设置入口');
  }
  if (maxSlots < minMobileNavSlots || maxSlots > maxMobileNavSlots) {
    throw RangeError.range(
      maxSlots,
      minMobileNavSlots,
      maxMobileNavSlots,
      'maxSlots',
    );
  }

  final tabs = <MobileNavEntry>[
    for (var i = 0; i < navigationBars.length; i++)
      MobileNavEntry.tab(type: navigationBars[i], pageIndex: i),
  ];

  final List<MobileNavEntry> leadingTabs;
  final List<MobileNavEntry> overflowTabs;
  MobileNavEntry? lastTab;
  if (tabs.length <= maxSlots) {
    leadingTabs = tabs;
    overflowTabs = const [];
  } else {
    final leadingCount = maxSlots - 2;
    leadingTabs = tabs.take(leadingCount).toList(growable: false);
    lastTab = tabs.last;
    overflowTabs = tabs
        .skip(leadingCount)
        .take(tabs.length - leadingCount - 1)
        .toList(growable: false);
  }

  final entries = <MobileNavEntry>[
    ...leadingTabs,
    if (overflowTabs.isNotEmpty) const MobileNavEntry.more(),
    ?lastTab,
  ];

  final selectedType =
      selectedIndex >= 0 && selectedIndex < navigationBars.length
      ? navigationBars[selectedIndex]
      : navigationBars.first;
  var selectedDisplayIndex = entries.indexWhere(
    (entry) => entry.pageIndex == selectedIndex,
  );
  if (selectedDisplayIndex < 0 && overflowTabs.isNotEmpty) {
    final selectedIsOverflow = overflowTabs.any(
      (entry) => entry.type == selectedType,
    );
    if (selectedIsOverflow) {
      selectedDisplayIndex = entries.indexWhere((entry) => entry.isMore);
    }
  }
  if (selectedDisplayIndex < 0) {
    selectedDisplayIndex = entries.indexWhere(
      (entry) => entry.type == selectedType,
    );
  }

  return MobileNavPlan(
    entries: entries,
    overflowEntries: overflowTabs,
    selectedDisplayIndex: selectedDisplayIndex >= 0 ? selectedDisplayIndex : 0,
  );
}

List<NavigationBarType> resolveNavigationBarOrder({
  required List<int>? savedSort,
  required Set<int>? seenIndices,
}) {
  if (savedSort == null || savedSort.isEmpty) {
    return List<NavigationBarType>.of(navigationBarDisplayOrder);
  }

  const allValues = NavigationBarType.values;
  final validIndices = allValues.map((e) => e.index).toSet();
  final savedIndices = savedSort.where(validIndices.contains).toSet();
  final merged = savedIndices
      .toList()
      .map((index) => allValues[index])
      .toList();
  final knownIndices =
      seenIndices ??
      allValues
          .where((e) => e.index <= NavigationBarType.setting.index)
          .map((e) => e.index)
          .toSet();

  for (final item in navigationBarDisplayOrder) {
    if (savedIndices.contains(item.index) ||
        knownIndices.contains(item.index)) {
      continue;
    }
    final displayIndex = navigationBarDisplayOrder.indexOf(item);
    var insertAt = merged.length;
    for (var i = displayIndex - 1; i >= 0; i--) {
      final position = merged.indexOf(navigationBarDisplayOrder[i]);
      if (position >= 0) {
        insertAt = position + 1;
        break;
      }
    }
    if (insertAt == merged.length) {
      for (
        var i = displayIndex + 1;
        i < navigationBarDisplayOrder.length;
        i++
      ) {
        final position = merged.indexOf(navigationBarDisplayOrder[i]);
        if (position >= 0) {
          insertAt = position;
          break;
        }
      }
    }
    merged.insert(insertAt.clamp(0, merged.length), item);
    savedIndices.add(item.index);
  }

  return merged.isEmpty
      ? List<NavigationBarType>.of(navigationBarDisplayOrder)
      : merged;
}

/// 将一次平台迁移需要恢复的入口放回已保存的导航栏排序。
///
/// 已存在时保持原位置；缺失时优先放在默认顺序中它前一个仍可见的入口之后，
/// 其次放在后一个仍可见的入口之前。该函数不改变用户对其他入口的排序和选择。
List<int> restoreSavedNavigationBarType(
  List<int> savedSort,
  NavigationBarType type, {
  List<NavigationBarType> displayOrder = navigationBarDisplayOrder,
}) {
  final restored = List<int>.of(savedSort);
  if (restored.contains(type.index)) return restored;

  final displayIndex = displayOrder.indexOf(type);
  if (displayIndex < 0) return restored;

  for (var i = displayIndex - 1; i >= 0; i--) {
    final position = restored.indexOf(displayOrder[i].index);
    if (position >= 0) {
      restored.insert(position + 1, type.index);
      return restored;
    }
  }
  for (var i = displayIndex + 1; i < displayOrder.length; i++) {
    final position = restored.indexOf(displayOrder[i].index);
    if (position >= 0) {
      restored.insert(position, type.index);
      return restored;
    }
  }
  restored.add(type.index);
  return restored;
}

/// 导航栏样式（移动端）
enum NavigationBarStyle implements EnumWithLabel {
  /// 1. 默认风格：BottomNavigationBar 经典风格
  default_('默认风格', 56),

  /// 2. 默认（紧凑）：关闭 MD3 底栏样式
  defaultCompact('默认（紧凑）', 56),

  /// 3. 胶囊高亮：Material3 NavigationBar 胶囊指示器
  capsule('胶囊高亮', 70),

  /// 4. 悬浮底栏：悬浮圆角卡片
  floating('悬浮底栏', 56),

  /// 5. 极简：仅显示图标，隐藏文字标签
  minimal('极简', 48);

  const NavigationBarStyle(this.label, this.baseHeight);

  @override
  final String label;

  /// 不含系统安全区的基础高度。
  final double baseHeight;
}
