import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';

/// 工作台偏好：首页主题与已打开小程序 Tab 列表。
///
/// 与小程序规则、内容收藏和历史分离，主题导入导出不会覆盖用户数据。
class HikerWorkspaceStore extends GetxService {
  HikerWorkspaceStore._(this._box, this._themes);

  static const String _activeThemeKey = 'active_theme_id';
  static const String _openTabsKey = 'open_rule_titles';
  static const String _activeTabKey = 'active_tab_id';
  static const String _homeTitleMigrationKey = 'builtin_home_title_v2';
  static const String _homeLayoutMigrationKey = 'builtin_home_layout_v6';
  static const String _legacyMiniProgramButtonMigrationKey =
      'builtin_home_settings_button_v7';
  static const String _builtinCollectionTitleMigrationKey =
      'builtin_collection_title_escape_v8';
  static const String _themeOrderMigrationKey = 'theme_order_v2';
  static const String _builtinThemeSettingsContractMigrationKey =
      'builtin_theme_settings_contract_v10';
  static const String _builtinHomeCoverMigrationKey = 'builtin_home_cover_v11';
  static const String _builtinCollectionCardMigrationKey =
      'builtin_collection_card_v12';

  final Box<dynamic> _box;
  final Box<dynamic> _themes;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<HikerWorkspaceStore> open() async {
    Future<Box<dynamic>> openBox(String name) async {
      if (Hive.isBoxOpen(name)) return Hive.box<dynamic>(name);
      return Hive.openBox<dynamic>(name);
    }

    final store = HikerWorkspaceStore._(
      await openBox(HikerStorageKeys.workspaceBox),
      await openBox(HikerStorageKeys.homeThemesBox),
    );
    await store.ensureDefaultTheme();
    return store;
  }

  Future<void> ensureDefaultTheme() async {
    if (_themes.isEmpty) {
      final theme = HikerHomeTheme.builtInDefault();
      await _themes.put(theme.id, theme.toMap());
      await _box.put(_activeThemeKey, theme.id);
      await _themes.flush();
      await _box.flush();
      revision.value++;
    }
    final active = _box.get(_activeThemeKey)?.toString() ?? '';
    if (active.isEmpty || !_themes.containsKey(active)) {
      final themes = allThemes;
      final fallback = themes.firstOrNull?.id ?? HikerHomeTheme.defaultThemeId;
      await _box.put(_activeThemeKey, fallback);
    }
    if (_box.get(_homeTitleMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        final settings = <String, dynamic>{...builtIn.settings};
        var changed = false;
        if (settings['homeTitle'] == '我的首页') {
          settings['homeTitle'] = '我的主页';
          changed = true;
        }
        final modules = builtIn.modules
            .map((module) {
              if (module.name == '海报' && module.title == '我的首页') {
                changed = true;
                return module.copyWith(title: '我的主页');
              }
              return module;
            })
            .toList(growable: false);
        if (changed) {
          await _themes.put(
            builtIn.id,
            builtIn.copyWith(settings: settings, modules: modules).toMap(),
          );
          await _themes.flush();
        }
      }
      await _box.put(_homeTitleMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_homeLayoutMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      final names = builtIn?.modules.map((module) => module.name).toSet();
      const legacyV2 = <String>{
        '海报',
        '搜索框',
        '收藏',
        '历史',
        '小程序',
        '主页设置',
        'line_blank',
        '常用小程序',
      };
      const legacyV3 = <String>{
        '海报',
        '收藏',
        '历史',
        '下载',
        '小程序',
        '主页设置',
        'line_blank',
        '搜索框',
        '常用小程序',
        '收藏卡片',
        '小程序卡片',
      };
      const legacyV5 = <String>{
        '海报',
        '收藏',
        '历史',
        '下载',
        '小程序',
        '主页设置',
        'line_blank',
        '搜索框',
        '常用小程序',
        '收藏卡片',
        '小程序卡片',
        '本地媒体',
        '论坛',
        '文件管理',
        '新闻',
      };
      final isLegacyDefault =
          names != null &&
          ((names.length == legacyV2.length && names.containsAll(legacyV2)) ||
              (names.length == legacyV3.length &&
                  names.containsAll(legacyV3)) ||
              (names.length == legacyV5.length && names.containsAll(legacyV5)));
      if (builtIn != null && isLegacyDefault) {
        final defaults = HikerHomeTheme.builtInDefault();
        final mergedSettings = <String, dynamic>{
          ...defaults.settings,
          ...builtIn.settings,
        };
        if ((mergedSettings['topPic']?.toString().trim() ?? '').isEmpty) {
          mergedSettings['topPic'] = defaults.settings['topPic'];
        }
        final replacement = defaults.copyWith(
          name: builtIn.name,
          settings: <String, dynamic>{
            ...mergedSettings,
            'homeTitle': mergedSettings['homeTitle'] == '我的首页'
                ? '我的主页'
                : mergedSettings['homeTitle'] ?? '我的主页',
          },
        );
        await _themes.put(replacement.id, replacement.toMap());
        await _themes.flush();
      }
      await _box.put(_homeLayoutMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_legacyMiniProgramButtonMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        final modules = builtIn.modules
            .where((module) => !_isLegacyMiniProgramButton(module))
            .toList(growable: false);
        if (modules.length != builtIn.modules.length) {
          await _themes.put(
            builtIn.id,
            builtIn.copyWith(modules: modules).toMap(),
          );
          await _themes.flush();
          revision.value++;
        }
      }
      await _box.put(_legacyMiniProgramButtonMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_builtinCollectionTitleMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        var changed = false;
        final modules = builtIn.modules
            .map((module) {
              if (module.name != '收藏卡片') return module;
              final normalized = _normalizeLegacyCollectionTitle(module.title);
              if (normalized == module.title) return module;
              changed = true;
              return module.copyWith(title: normalized);
            })
            .toList(growable: false);
        if (changed) {
          await _themes.put(
            builtIn.id,
            builtIn.copyWith(modules: modules).toMap(),
          );
          await _themes.flush();
          revision.value++;
        }
      }
      await _box.put(_builtinCollectionTitleMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_themeOrderMigrationKey) != true) {
      final existing =
          <HikerHomeTheme>[
            for (final key in _themes.keys)
              ?HikerHomeTheme.tryParse(_themes.get(key)),
          ]..sort((a, b) {
            if (a.id == HikerHomeTheme.defaultThemeId) return -1;
            if (b.id == HikerHomeTheme.defaultThemeId) return 1;
            return b.updatedAt.compareTo(a.updatedAt);
          });
      var order = 1;
      for (final theme in existing) {
        final nextOrder = theme.id == HikerHomeTheme.defaultThemeId
            ? 0
            : order++;
        if (theme.orderIndex != nextOrder) {
          await _themes.put(
            theme.id,
            theme.copyWith(orderIndex: nextOrder).toMap(),
          );
        }
      }
      await _themes.flush();
      await _box.put(_themeOrderMigrationKey, true);
      await _box.flush();
      revision.value++;
    }
    if (_box.get(_builtinThemeSettingsContractMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        final settings = <String, dynamic>{...builtIn.settings};
        var changed = false;
        final hasLegacyPoster = builtIn.modules.any(
          (module) =>
              module.name == '海报' &&
              module.title == '我的主页' &&
              module.url == 'hiker://empty' &&
              module.icon == '@js:logoPic',
        );
        // 只迁移源影旧内置主题未经修改的默认值，不能覆盖用户自己选择的图片。
        if (hasLegacyPoster &&
            settings['topPic'] == 'hiker://images/home_pic2') {
          settings['topPic'] = 'hiker://images/logo';
          changed = true;
        }
        final modules = builtIn.modules
            .map((module) {
              if (module.name == '海报和一言' &&
                  module.pattern == 2 &&
                  module.code == '#{Front}\n#{top_Pic}') {
                changed = true;
                return module.copyWith(code: '#{Front};\n#{top_Pic};');
              }
              if (module.name != '海报' ||
                  module.title != '我的主页' ||
                  module.url != 'hiker://empty' ||
                  module.icon != '@js:logoPic') {
                return module;
              }
              changed = true;
              return module.copyWith(
                name: '海报和一言',
                title: '',
                url: '',
                icon: '',
                desc: '',
                type: 'card_pic_1',
                pattern: 2,
                code: '#{Front};\n#{top_Pic};',
              );
            })
            .toList(growable: false);
        if (changed) {
          await _themes.put(
            builtIn.id,
            builtIn.copyWith(settings: settings, modules: modules).toMap(),
          );
          await _themes.flush();
          revision.value++;
        }
      }
      await _box.put(_builtinThemeSettingsContractMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_builtinHomeCoverMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        final hasPreviousHeader = builtIn.modules.any(
          (module) =>
              module.name == '海报和一言' &&
              module.pattern == 2 &&
              module.code == '#{Front};\n#{top_Pic};',
        );
        if (hasPreviousHeader) {
          final settings = <String, dynamic>{...builtIn.settings};
          var changed = false;
          if (settings['topPic'] == 'hiker://images/logo') {
            settings['topPic'] = 'hiker://images/home_bg';
            changed = true;
          }
          if (settings['logoType'] == 'pic_1_card') {
            settings['logoType'] = 'card_pic_1';
            changed = true;
          }
          final modules = builtIn.modules
              .map((module) {
                if (module.name != '海报和一言' ||
                    module.pattern != 2 ||
                    module.code != '#{Front};\n#{top_Pic};') {
                  return module;
                }
                if (module.desc == '0') return module;
                changed = true;
                return module.copyWith(desc: '0');
              })
              .toList(growable: false);
          if (changed) {
            await _themes.put(
              builtIn.id,
              builtIn.copyWith(settings: settings, modules: modules).toMap(),
            );
            await _themes.flush();
            revision.value++;
          }
        }
      }
      await _box.put(_builtinHomeCoverMigrationKey, true);
      await _box.flush();
    }
    if (_box.get(_builtinCollectionCardMigrationKey) != true) {
      final builtIn = theme(HikerHomeTheme.defaultThemeId);
      if (builtIn != null) {
        var changed = false;
        final modules = builtIn.modules
            .map((module) {
              if (module.name != '收藏卡片' ||
                  module.icon != '@js:colPicUrl' ||
                  !module.title.contains('我的收藏')) {
                return module;
              }
              changed = true;
              return module.copyWith(
                title: "@js:'收藏\\n\\n<small>'+collection.length+'条珍藏</small>'",
                icon: 'hiker://images/card_bg',
              );
            })
            .toList(growable: false);
        if (changed) {
          await _themes.put(
            builtIn.id,
            builtIn.copyWith(modules: modules).toMap(),
          );
          await _themes.flush();
          revision.value++;
        }
      }
      await _box.put(_builtinCollectionCardMigrationKey, true);
      await _box.flush();
    }
  }

  static bool _isLegacyMiniProgramButton(HikerHomeModule module) {
    if (module.type != 'icon_5') return false;
    final url = module.url.trim();
    final rawName = module.name.trim();
    final title = module.title.trim();
    if (url == 'hiker://home') {
      return rawName == '小程序' || title == '小程序';
    }
    return url == 'hiker://hksetting' && (rawName == '小程序设置' || title == '设置');
  }

  /// 仅清理旧内置主题在 `<small>` / `</small>` 前多写的一层转义。
  ///
  /// JavaScript 字符串里 `\<` 与 `<` 等价，但首页快速求值不会走 JS 引擎。
  /// 这里按反斜杠奇偶决定是否去掉一个转义，保留主题颜色前缀和其它内容；
  /// 双反斜杠在 JS 中代表字面反斜杠，因此不能被误删。
  static String _normalizeLegacyCollectionTitle(String title) {
    if (!title.contains("@js:'") ||
        !title.contains('collection.length') ||
        !title.contains('条珍藏')) {
      return title;
    }
    var result = title;
    for (final tag in const <String>['<small>', '</small>']) {
      var searchFrom = 0;
      while (true) {
        final tagIndex = result.indexOf(tag, searchFrom);
        if (tagIndex < 0) break;
        var backslashCount = 0;
        var cursor = tagIndex - 1;
        while (cursor >= 0 && result.codeUnitAt(cursor) == 0x5C) {
          backslashCount++;
          cursor--;
        }
        if (backslashCount.isOdd) {
          result =
              result.substring(0, tagIndex - 1) + result.substring(tagIndex);
          searchFrom = tagIndex - 1 + tag.length;
        } else {
          searchFrom = tagIndex + tag.length;
        }
      }
    }
    return result;
  }

  List<HikerHomeTheme> get allThemes {
    final result = <HikerHomeTheme>[];
    for (final key in _themes.keys) {
      final theme = HikerHomeTheme.tryParse(_themes.get(key));
      if (theme != null) result.add(theme);
    }
    result.sort((a, b) {
      if (a.id == HikerHomeTheme.defaultThemeId) return -1;
      if (b.id == HikerHomeTheme.defaultThemeId) return 1;
      final byOrder = a.orderIndex.compareTo(b.orderIndex);
      if (byOrder != 0) return byOrder;
      final byTime = a.updatedAt.compareTo(b.updatedAt);
      if (byTime != 0) return byTime;
      return a.id.compareTo(b.id);
    });
    return result;
  }

  HikerHomeTheme? theme(String id) => HikerHomeTheme.tryParse(_themes.get(id));

  HikerHomeTheme get activeTheme {
    final id = _box.get(_activeThemeKey)?.toString() ?? '';
    return theme(id) ??
        theme(HikerHomeTheme.defaultThemeId) ??
        HikerHomeTheme.builtInDefault();
  }

  Future<void> setActiveTheme(String id) async {
    if (!_themes.containsKey(id)) return;
    await _box.put(_activeThemeKey, id);
    await _box.flush();
    revision.value++;
  }

  Future<void> upsertTheme(HikerHomeTheme theme) async {
    await _themes.put(theme.id, theme.toMap());
    await _themes.flush();
    revision.value++;
  }

  Future<void> deleteTheme(String id) async {
    if (id == activeTheme.id) return;
    await _themes.delete(id);
    await _themes.flush();
    revision.value++;
  }

  Future<void> restoreDefaultTheme() async {
    final current = activeTheme;
    final defaults = HikerHomeTheme.builtInDefault();
    final next = current.copyWith(
      modules: defaults.modules,
      settings: <String, dynamic>{...defaults.settings},
      updatedAt: DateTime.now(),
    );
    await _themes.put(next.id, next.toMap());
    await _themes.flush();
    revision.value++;
  }

  HikerHomeTheme duplicateTheme(HikerHomeTheme source) {
    final now = DateTime.now();
    final order = allThemes.fold<int>(
      -1,
      (current, item) => item.orderIndex > current ? item.orderIndex : current,
    );
    return source.copyWith(
      id: 'theme_${now.microsecondsSinceEpoch}',
      name: _uniqueThemeName('${source.name} 副本'),
      builtIn: false,
      orderIndex: order + 1,
      updatedAt: now,
    );
  }

  int nextThemeOrder() {
    return allThemes.fold<int>(
          0,
          (current, item) =>
              item.orderIndex > current ? item.orderIndex : current,
        ) +
        1;
  }

  String _uniqueThemeName(String desired) {
    final names = allThemes.map((theme) => theme.name).toSet();
    if (!names.contains(desired)) return desired;
    var index = 2;
    while (names.contains('$desired $index')) {
      index++;
    }
    return '$desired $index';
  }

  List<String> get openRuleTitles {
    final raw = _box.get(_openTabsKey);
    if (raw is! List) return const <String>[];
    return raw
        .map((value) => value.toString())
        .where((value) => value.trim().isNotEmpty)
        .toList(growable: false);
  }

  String? get activeTabId {
    final value = _box.get(_activeTabKey)?.toString() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<void> saveTabs({
    required Iterable<String> ruleTitles,
    required String activeTabId,
  }) async {
    await _box.put(
      _openTabsKey,
      ruleTitles.toSet().toList(growable: false),
    );
    await _box.put(_activeTabKey, activeTabId);
    await _box.flush();
  }
}
