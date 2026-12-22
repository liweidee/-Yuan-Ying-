import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_system_navigator.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_miniapp_settings_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_records_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late HikerRuleStore rules;
  late HikerWorkspaceStore workspace;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_miniapp_settings_');
    Hive.init(temp.path);
    rules = await HikerRuleStore.open(root: temp);
    workspace = await HikerWorkspaceStore.open();
    activity = await HikerContentActivityStore.open();
    await rules.writeRules([
      for (final title in ['甲', '乙', '丙'])
        HikerRule(
          raw: {
            'title': title,
            'group': '测试组',
            'url': 'hiker://empty',
            'find_rule': 'js:setResult([])',
          },
        ),
    ]);
    Get
      ..put(rules)
      ..put(workspace)
      ..put(activity)
      ..put(HikerController(rules));
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets('小程序设置页集中提供管理、导入、主题与维护入口', (tester) async {
    tester.view.physicalSize = const Size(430, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        home: const HikerMiniProgramSettingsPage(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(bottom: 34),
            viewPadding: const EdgeInsets.only(bottom: 34),
          ),
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('小程序设置'), findsOneWidget);
    expect(find.text('小程序库'), findsNothing);
    expect(find.text('分组管理'), findsNothing);
    expect(find.text('从剪贴板导入'), findsOneWidget);
    expect(find.text('从文件导入'), findsOneWidget);
    expect(find.text('从链接导入合集'), findsOneWidget);
    expect(find.text('刷新规则库'), findsOneWidget);
    expect(find.text('首页主题管理'), findsOneWidget);
    expect(find.text('开发者手册'), findsOneWidget);

    final title = tester.widget<Text>(find.text('导入与更新'));
    final description = tester.widget<Text>(
      find.text('管理弹窗顶部保留剪贴板与文件快捷入口'),
    );
    expect(title.textAlign ?? TextAlign.start, TextAlign.start);
    expect(description.textAlign, TextAlign.end);
    final roundedCards = tester
        .widgetList<Material>(find.byType(Material))
        .where((material) => material.borderRadius != null)
        .toList();
    expect(roundedCards, isNotEmpty);
    for (final card in roundedCards) {
      expect(card.borderRadius, Style.mdRadius);
    }
    final settingsList = tester.widget<ListView>(find.byType(ListView));
    // 独立设置类页面：移动端也不叠加系统安全区，统一 12dp。
    expect(
      (settingsList.padding! as EdgeInsets).bottom,
      Style.safeSpace,
    );
  });

  testWidgets('小程序内容收藏与历史页底部统一为标准 12dp', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026, 1, 1);
    final record = HikerContentRecord(
      ruleTitle: '甲',
      ruleGroup: '测试组',
      kind: HikerContentRecordKind.detailList,
      url: 'https://example.com/collection',
      title: '收藏内容',
      group: '测试组',
      createdAt: now,
      updatedAt: now,
      lastViewedAt: now,
    );
    await tester.runAsync(() async {
      await activity.saveCollection(record);
      await activity.recordHistory(record);
    });
    for (final mode in HikerContentRecordsMode.values) {
      await tester.pumpWidget(
        GetMaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(bottom: 34),
              viewPadding: EdgeInsets.only(bottom: 34),
            ),
            child: HikerContentRecordsPage(
              mode: mode,
              store: activity,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.byType(ListView));
      expect((list.padding! as EdgeInsets).bottom, Style.safeSpace);
    }
  });

  testWidgets('hiker://setting 进入应用设置页，不进入小程序设置页', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => const Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: HikerSystemNavigator.openAppSettings,
                child: Text('打开应用设置'),
              ),
            ),
          ),
        ),
        getPages: [
          GetPage(
            name: AppPages.setting,
            page: () => const Scaffold(body: Text('源影应用设置')),
          ),
        ],
      ),
    );
    await tester.tap(find.text('打开应用设置'));
    await tester.pumpAndSettle();
    expect(find.text('源影应用设置'), findsOneWidget);
    expect(find.byType(HikerMiniProgramSettingsPage), findsNothing);
  });

  testWidgets('设置页链接导入保持独立输入步骤，不进入统一导入页', (tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: HikerMiniProgramSettingsPage()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从链接导入合集'));
    await tester.pumpAndSettle();
    expect(find.text('从链接导入'), findsWidgets);
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(HikerMiniProgramSettingsPage), findsOneWidget);
  });

  testWidgets('设置页剪贴板包含多个小程序时使用底部选择弹窗', (tester) async {
    final text = jsonEncode(const [
      {
        'title': '设置页导入规则一',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
      {
        'title': '设置页导入规则二',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    ]);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') return {'text': text};
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      const GetMaterialApp(home: HikerMiniProgramSettingsPage()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('从剪贴板导入'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('hiker-import-selection-sheet')),
      findsOneWidget,
    );
    expect(find.text('检测到 2 个小程序'), findsOneWidget);
    expect(find.text('设置页导入规则一'), findsOneWidget);
  });
}
