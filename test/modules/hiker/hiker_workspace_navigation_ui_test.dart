import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  late Directory temp;
  late HikerRuleStore rules;
  late HikerWorkspaceStore workspace;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_workspace_nav_ui_');
    Hive.init(temp.path);
    rules = await HikerRuleStore.open(root: temp);
    workspace = await HikerWorkspaceStore.open();
    activity = await HikerContentActivityStore.open();
    await StorageManager.init();
    Get
      ..put(rules)
      ..put(workspace)
      ..put(activity);
  });

  tearDown(() async {
    Get.deleteAll(force: true);
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<void> pumpWorkspace(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: HikerWorkspacePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('默认主题底部四个源影快捷入口可切换到对应主模块', (tester) async {
    final mainController = MainController();
    Get.put<MainController>(mainController);
    await pumpWorkspace(tester);
    final homeScroll = find
        .descendant(
          of: find.byType(HikerHomeRenderer),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('直播'),
      240,
      scrollable: homeScroll,
    );
    await tester.pump();
    expect(find.text('影视首页'), findsOneWidget);
    expect(find.text('直播'), findsOneWidget);
    expect(find.text('浏览'), findsOneWidget);
    expect(find.text('本地文件'), findsOneWidget);

    await tester.tap(find.text('直播'));
    await tester.pump();
    expect(
      mainController.selectedIndex.value,
      mainController.indexOfNavigationBarType(NavigationBarType.live),
    );
  });

  testWidgets('默认主题头图下四个快捷按钮均匀铺满整行', (tester) async {
    await pumpWorkspace(tester);
    final group = find.byKey(const ValueKey('hiker-full-row-icon-group'));
    await _pumpUntil(tester, group);
    expect(group, findsOneWidget);

    final centers = [
      for (final title in const ['收藏', '历史', '下载', '主题'])
        tester
            .getCenter(
              find.descendant(of: group, matching: find.text(title)),
            )
            .dx,
    ];
    final width = tester.getSize(group).width;
    final interval = width / centers.length;
    expect(centers.first, closeTo(interval / 2, 0.6));
    for (var index = 1; index < centers.length; index++) {
      expect(centers[index] - centers[index - 1], closeTo(interval, 0.6));
    }
    expect(width - centers.last, closeTo(centers.first, 0.6));
  });

  testWidgets('工作台普通详情返回先恢复小程序根页并保留当前 Tab', (tester) async {
    await _verifyDetailBack(tester, rules, lazy: false);
  });

  testWidgets('工作台 lazyRule 详情返回先恢复小程序根页', (tester) async {
    await _verifyDetailBack(tester, rules, lazy: true);
  });

  testWidgets('带 noHistory 的动态当前页仍先返回小程序根页', (tester) async {
    await _verifyDetailBack(
      tester,
      rules,
      lazy: false,
      dynamicNoHistoryPage: true,
    );
  });
}

Future<void> _verifyDetailBack(
  WidgetTester tester,
  HikerRuleStore rules, {
  required bool lazy,
  bool dynamicNoHistoryPage = false,
}) async {
  final ruleTitle = dynamicNoHistoryPage
      ? '动态无历史详情返回测试'
      : lazy
      ? '懒加载详情返回测试'
      : '普通详情返回测试';
  final entryTitle = dynamicNoHistoryPage
      ? '进入动态无历史详情'
      : lazy
      ? '进入懒加载详情'
      : '进入详情';
  final detailTitle = dynamicNoHistoryPage
      ? '动态无历史详情内容'
      : lazy
      ? '懒加载详情内容'
      : '详情内容';
  final rule = HikerRule(
    raw: {
      'title': ruleTitle,
      'url': dynamicNoHistoryPage
          ? 'hiker://empty##fypage'
          : 'https://example.com/home',
      'find_rule': 'js:setResult([])',
      'detail_find_rule': 'js:setResult([])',
    },
  );
  await tester.runAsync(() => rules.writeRules([rule]));
  final mainController = MainController();
  Get.put<MainController>(mainController);
  mainController.selectedIndex.value = mainController.indexOfNavigationBarType(
    NavigationBarType.hiker,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: HikerWorkspacePage(
        runtimeFactory: () => _NavigationDetailRuntime(
          rules,
          lazy: lazy,
          dynamicNoHistoryPage: dynamicNoHistoryPage,
          entryTitle: entryTitle,
          detailTitle: detailTitle,
        ),
      ),
    ),
  );
  await _pumpUntil(tester, find.byTooltip('小程序管理'));
  final workspaceController = Get.find<HikerWorkspaceController>();
  workspaceController.selectTab(workspaceController.tabIdForRule(ruleTitle));
  await _pumpUntil(tester, find.text(entryTitle));
  await tester.tap(find.text(entryTitle));
  await _pumpUntil(tester, find.text(detailTitle));
  await tester.pump();
  expect(mainController.isHikerSecondaryPageVisible.value, isTrue);
  expect(mainController.bottomContentInset, 0);
  expect(
    Get.find<HikerContentActivityStore>().queryHistory(ruleTitle: ruleTitle),
    isEmpty,
    reason: '不写持久历史不等于丢弃小程序内部返回栈',
  );

  await tester.tap(find.byTooltip('返回'));
  await _pumpUntil(tester, find.text(entryTitle));
  await tester.pump();
  expect(mainController.isHikerSecondaryPageVisible.value, isFalse);
  expect(
    mainController.bottomContentInset,
    mainController.bottomBarHeight.value,
  );

  expect(find.text(detailTitle), findsNothing);
  expect(workspaceController.activeRuleTitle, ruleTitle);
  expect(find.byTooltip('小程序管理'), findsOneWidget);
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var index = 0; index < 80; index++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
}

class _NavigationDetailRuntime extends HikerRuntimeService {
  _NavigationDetailRuntime(
    super.store, {
    required this.lazy,
    required this.dynamicNoHistoryPage,
    required this.entryTitle,
    required this.detailTitle,
  });

  final bool lazy;
  final bool dynamicNoHistoryPage;
  final String entryTitle;
  final String detailTitle;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.eval && lazy) {
      return const HikerExecutionResult(
        rawResult: 'https://example.com/detail',
      );
    }
    if (context.type == HikerExecutionType.detail) {
      return HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': detailTitle,
              'desc': '正文',
              'col_type': 'long_text',
            },
          ),
        ],
      );
    }
    return HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': entryTitle,
            'url': dynamicNoHistoryPage
                ? r'hiker://empty$page{fypage}/#/推荐#noHistory#'
                : lazy
                ? 'https://example.com/detail#noRecordHistory#@lazyRule=js:detail()'
                : 'https://example.com/detail#noRecordHistory#',
            'col_type': 'movie_3',
          },
        ),
      ],
    );
  }
}
