import 'package:flutter/material.dart';
import 'package:yuanying/models/common/enum_with_label.dart';
import 'package:yuanying/modules/home/views/home_page.dart';
import 'package:yuanying/modules/local_file/views/local_file_page.dart';
import 'package:yuanying/modules/live/views/live_page.dart';
import 'package:yuanying/modules/setting/views/setting_page.dart';
import 'package:yuanying/modules/emby/views/lab_page.dart';
import 'package:yuanying/modules/download/views/cache_manager_page.dart';
import 'package:yuanying/modules/browser/views/browser_page.dart';
import 'package:yuanying/modules/web_tab/views/web_tab_page.dart';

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
  NavigationBarType.browser,
  NavigationBarType.localFile,
  NavigationBarType.download,
  NavigationBarType.lab,
  NavigationBarType.setting,
];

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
