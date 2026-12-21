import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';

void main() {
  late Directory temp;
  late HikerRuleStore ruleStore;
  late HikerWorkspaceStore workspaceStore;
  late HikerContentActivityStore activityStore;
  late HikerController ruleController;
  late HikerWorkspaceController controller;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_workspace_');
    Hive.init(temp.path);
    ruleStore = await HikerRuleStore.open(root: temp);
    workspaceStore = await HikerWorkspaceStore.open();
    activityStore = await HikerContentActivityStore.open();
    await ruleStore.writeRules(const [
      HikerRule(raw: {'title': '番茄听书', 'url': 'https://a.test', 'group': '①'}),
      HikerRule(raw: {'title': '图虫摄影', 'url': 'https://b.test', 'group': '②'}),
    ]);
    ruleController = HikerController(ruleStore);
    await ruleController.load();
    controller = HikerWorkspaceController(
      ruleStore,
      workspaceStore,
      activityStore,
      ruleController,
    )..init();
  });

  tearDown(() async {
    await controller.flush();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('默认首页且主题独立于规则数据', () {
    expect(controller.isHomeActive, isTrue);
    expect(controller.activeTheme.value.id, HikerHomeTheme.defaultThemeId);
    expect(controller.displayedTheme.modules, isNotEmpty);
    expect(controller.allRuleTitles, ['番茄听书', '图虫摄影']);
  });

  test('已持久化的旧版收藏标题转义会在启动时迁移为正确默认文案', () async {
    final defaults = HikerHomeTheme.builtInDefault();
    const legacyTitle =
        r"@js:'我的收藏\n\n\<small>'+collection.length+'条珍藏\</small>'";
    final legacyModules = defaults.modules
        .map(
          (module) => module.name == '收藏卡片'
              ? module.copyWith(title: legacyTitle)
              : module,
        )
        .toList(growable: false);
    await workspaceStore.upsertTheme(
      defaults.copyWith(modules: legacyModules),
    );
    await Hive.box<dynamic>(HikerStorageKeys.workspaceBox).delete(
      'builtin_collection_title_escape_v8',
    );
    await Hive.close();

    workspaceStore = await HikerWorkspaceStore.open();

    final migratedModule = workspaceStore
        .theme(HikerHomeTheme.defaultThemeId)!
        .modules
        .firstWhere((module) => module.name == '收藏卡片');
    expect(migratedModule.title, contains('<small>'));
    expect(migratedModule.title, isNot(contains(r'\<')));
    expect(migratedModule.title, isNot(contains(r'\</')));
    // 迁移只去掉多余转义，不能把无颜色的主题标题强行改成带颜色前缀的默认值。
    expect(migratedModule.title, startsWith("@js:'我的收藏"));
    expect(migratedModule.title, isNot(contains('““””')));
  });

  test('旧版内置默认主题的小程序与设置按钮迁移时移除且不改自定义主题', () async {
    final defaults = HikerHomeTheme.builtInDefault();
    final legacyModules = <HikerHomeModule>[
      ...defaults.modules,
      const HikerHomeModule(
        name: '小程序',
        title: '小程序',
        url: 'hiker://home',
        icon: 'hiker://images/home_pic1',
        type: 'icon_5',
      ),
      const HikerHomeModule(
        name: '小程序设置',
        title: '设置',
        url: 'hiker://hksetting',
        icon: 'hiker://images/icon_setting5',
        type: 'icon_5',
      ),
    ];
    await workspaceStore.upsertTheme(
      defaults.copyWith(modules: legacyModules),
    );
    await workspaceStore.upsertTheme(
      defaults.copyWith(
        id: 'custom_legacy_theme',
        name: '自定义旧主题',
        builtIn: false,
        modules: legacyModules,
      ),
    );
    await Hive.box<dynamic>(HikerStorageKeys.workspaceBox).delete(
      'builtin_home_settings_button_v7',
    );
    await Hive.close();

    workspaceStore = await HikerWorkspaceStore.open();

    final migrated = workspaceStore.theme(HikerHomeTheme.defaultThemeId)!;
    expect(
      migrated.modules.where(
        (module) =>
            module.type == 'icon_5' &&
            (module.url == 'hiker://home' || module.url == 'hiker://hksetting'),
      ),
      isEmpty,
    );

    final custom = workspaceStore.theme('custom_legacy_theme')!;
    expect(
      custom.modules.any(
        (module) =>
            module.type == 'icon_5' && module.url == 'hiker://hksetting',
      ),
      isTrue,
    );
    expect(
      custom.modules.any(
        (module) => module.type == 'icon_5' && module.url == 'hiker://home',
      ),
      isTrue,
    );
  });

  test('全部小程序默认都在 Tab 中，切换与清理不影响 Tab 名单', () async {
    expect(controller.allRuleTitles, ['番茄听书', '图虫摄影']);
    controller.openRule('番茄听书');
    expect(controller.activeRuleTitle, '番茄听书');

    controller.openRule('图虫摄影');
    expect(controller.activeRuleTitle, '图虫摄影');

    controller.clearTabSession('图虫摄影');
    expect(controller.isHomeActive, isTrue);
    expect(controller.allRuleTitles, ['番茄听书', '图虫摄影']);
    controller.selectTab(controller.tabIdForRule('番茄听书'));
    expect(controller.activeRuleTitle, '番茄听书');
    await controller.flush();
  });

  test('顶部 Tab 顺序与“全部”管理列表的分组顺序一致', () async {
    await ruleStore.setGroupOrder(const ['②', '①']);
    await ruleController.load();
    expect(controller.allRuleTitles, ['图虫摄影', '番茄听书']);
    expect(
      controller.rulesInDisplayOrder.map((rule) => rule.title),
      ruleController.filteredRules('').map((rule) => rule.title),
    );
  });

  test('打开规则更新最近使用顺序且排除主页', () async {
    await ruleStore.writeRules(const [
      HikerRule(raw: {'title': '我的主页', 'url': 'hiker://empty'}),
    ]);
    controller.openRule('番茄听书');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    controller.openRule('图虫摄影');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    controller.openRule('番茄听书');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await controller.flush();
    final recent = ruleStore.recentlyUsedRules(count: 12);
    expect(recent.first.title, '番茄听书');
    expect(recent.map((rule) => rule.title), isNot(contains('我的主页')));
  });

  test('主题预览不落盘，应用后才更新当前主题', () async {
    final now = DateTime.now();
    final candidate = HikerHomeTheme.builtInDefault().copyWith(
      id: 'candidate',
      name: '候选主题',
      builtIn: false,
      updatedAt: now,
    );
    await workspaceStore.upsertTheme(candidate);
    controller.setThemePreview(candidate);
    expect(controller.displayedTheme.name, '候选主题');
    expect(workspaceStore.activeTheme.name, '默认主题');

    await controller.cancelThemePreview();
    expect(controller.displayedTheme.name, '默认主题');

    controller.setThemePreview(candidate);
    await controller.applyTheme(candidate);
    expect(workspaceStore.activeTheme.name, '候选主题');
    expect(controller.isPreviewingTheme, isFalse);
    await controller.flush();
  });

  test('主题编辑不改变主题库顺序，预览内快捷语法只改预览副本', () async {
    final first = HikerHomeTheme.empty(
      id: 'first',
      name: '主题一',
      orderIndex: 1,
    );
    final second = HikerHomeTheme.empty(
      id: 'second',
      name: '主题二',
      orderIndex: 2,
    );
    await workspaceStore.upsertTheme(first);
    await workspaceStore.upsertTheme(second);
    await workspaceStore.upsertTheme(
      first.copyWith(updatedAt: DateTime.now()),
    );
    expect(
      workspaceStore.allThemes.map((item) => item.name),
      ['默认主题', '主题一', '主题二'],
    );

    await controller.applyTheme(second);
    final preview = second.copyWith(
      modules: const [HikerHomeModule(name: '预览前', status: true)],
    );
    controller.setThemePreview(preview);
    await controller.updateDisplayedTheme(
      preview.copyWith(
        modules: const [HikerHomeModule(name: '预览前', status: false)],
      ),
    );
    expect(controller.displayedTheme.modules.single.status, isFalse);
    expect(workspaceStore.theme('second')!.modules, isEmpty);
    expect(controller.activeTheme.value.modules, isEmpty);
    await controller.flush();
  });
}
