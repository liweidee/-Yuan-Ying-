import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_created_rule_prompt_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_created_rule_bar.dart';

void main() {
  late Directory temp;
  late HikerRuleStore rules;
  late HikerWorkspaceStore workspace;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_created_prompt_');
    Hive.init(temp.path);
    rules = await HikerRuleStore.open(root: temp);
    workspace = await HikerWorkspaceStore.open();
    activity = await HikerContentActivityStore.open();
    Get
      ..put(rules)
      ..put(workspace)
      ..put(activity)
      ..put(HikerCreatedRulePromptStore(), permanent: true);
  });

  tearDown(() async {
    SmartDialog.dismiss(status: SmartStatus.toast, force: true);
    Get.deleteAll(force: true);
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<void> pumpWorkspace(
    WidgetTester tester, {
    MediaQueryData media = const MediaQueryData(size: Size(430, 860)),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: media,
          child: FlutterSmartDialog.init()(context, child),
        ),
        home: const HikerWorkspacePage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  test('单条新增与更新分别写入提示，连续新增以最后一次为准', () {
    final store = Get.put(HikerCreatedRulePromptStore());
    const existing = HikerRule(raw: {'title': '原有小程序'});
    const created = HikerRule(raw: {'title': '新增小程序'});
    const createdLater = HikerRule(raw: {'title': '后新增小程序'});

    store.reportSaved(existing, created: false);
    expect(store.takePending()?.message, '已更新“原有小程序”');

    store
      ..reportSaved(created, created: true)
      ..reportSaved(createdLater, created: true);
    expect(store.takePending()?.rule?.title, '后新增小程序');
    expect(store.hasPending, isFalse);
  });

  test('单条导入与更新分别生成打开提示', () {
    final store = Get.put(HikerCreatedRulePromptStore());
    const imported = HikerRule(raw: {'title': '导入的小程序'});

    store.reportSaved(imported, created: true, imported: true);
    final single = store.takePending();
    expect(single?.message, '已导入“导入的小程序”');

    store.reportSaved(imported, created: false);
    final updated = store.takePending();
    expect(updated?.message, '已更新“导入的小程序”');
    expect(updated?.subtitle, '已保存最新规则内容');
    expect(store.hasPending, isFalse);
  });

  test('浮窗避让实测底栏总高度，桌面端只保留底部间距', () {
    expect(
      HikerCreatedRuleBarLayout.resolveBottomInset(
        bodyBottomPadding: 106,
        systemBottomPadding: 34,
        usesMobileBottomNavigation: true,
      ),
      114,
    );
    expect(
      HikerCreatedRuleBarLayout.resolveBottomInset(
        bodyBottomPadding: 0,
        systemBottomPadding: 0,
        usesMobileBottomNavigation: false,
      ),
      12,
    );
  });

  testWidgets('操作条使用主题表面色、主色操作按钮和关闭图标', (tester) async {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF145D3A));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 390,
              child: HikerCreatedRuleBar.created(
                ruleTitle: '测试小程序',
                onIgnore: _noop,
                onOpen: _noop,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final material = tester.widget<Material>(
      find.byKey(const ValueKey('hiker-created-rule-bar')),
    );
    expect(material.color, scheme.surface);
    expect(material.color!.a, 1);
    expect(
      (material.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(16),
    );
    final openButton = tester.widget<TextButton>(
      find.byKey(const ValueKey('hiker-created-rule-open')),
    );
    expect(openButton.style!.backgroundColor!.resolve({}), scheme.primary);
    expect(openButton.style!.foregroundColor!.resolve({}), scheme.onPrimary);
    expect(find.byTooltip('关闭'), findsOneWidget);
    expect(find.text('已新增“测试小程序”'), findsOneWidget);
    expect(find.text('已加入小程序列表'), findsOneWidget);
  });

  testWidgets('新增提示支持忽略和六秒自动收起', (tester) async {
    const rule = HikerRule(raw: {'title': '刚新增的小程序'});
    await tester.runAsync(() => rules.writeRules(const [rule]));
    await pumpWorkspace(tester);
    final prompts = Get.find<HikerCreatedRulePromptStore>();
    final workspaceController = Get.find<HikerWorkspaceController>();
    expect(prompts.hasPresentationHost, isTrue);
    expect(find.byTooltip('小程序管理'), findsOneWidget);
    expect(rules.rule(rule.title), isNotNull);

    prompts.reportSaved(rule, created: true);
    expect(prompts.hasPending, isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(prompts.hasPending, isFalse);
    expect(find.text('已新增“刚新增的小程序”'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('hiker-created-rule-ignore')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('已新增“刚新增的小程序”'), findsNothing);
    expect(workspaceController.isHomeActive, isTrue);

    prompts.reportSaved(rule, created: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('已新增“刚新增的小程序”'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('已新增“刚新增的小程序”'), findsNothing);
  });

  testWidgets('目标规则是当前小程序 Tab 时不提示，切换规则后仍按目标判断', (tester) async {
    const current = HikerRule(raw: {'title': '当前规则'});
    const other = HikerRule(raw: {'title': '另一规则'});
    await tester.runAsync(() => rules.writeRules(const [current, other]));
    await pumpWorkspace(tester);
    final workspace = Get.find<HikerWorkspaceController>();
    final prompts = Get.find<HikerCreatedRulePromptStore>();
    workspace.selectTab(workspace.tabIdForRule(current.title));
    await tester.pump();

    prompts.reportSaved(current, created: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('hiker-created-rule-bar')), findsNothing);
    expect(prompts.hasPending, isFalse);
    // 打开条因“目标就是当前 Tab”被抑制时，普通保存反馈仍然保留。
    expect(find.text('小程序已保存'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    prompts.reportSaved(other, created: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('已更新“另一规则”'), findsOneWidget);
  });

  test('工作台卸载后保存提示回到独立 toast 通道', () {
    final prompts = Get.find<HikerCreatedRulePromptStore>();
    expect(prompts.hasPresentationHost, isFalse);
    final host = Object();
    var visible = false;
    prompts.attachPresentationHost(host, isVisible: () => visible);
    expect(prompts.hasPresentationHost, isFalse);
    visible = true;
    expect(prompts.hasPresentationHost, isTrue);
    prompts.detachPresentationHost(host);
    expect(prompts.hasPresentationHost, isFalse);
  });

  testWidgets('操作条的打开与忽略按钮分别回调', (tester) async {
    var ignored = 0;
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerCreatedRuleBar.created(
            ruleTitle: '测试小程序',
            onIgnore: () => ignored++,
            onOpen: () => opened++,
          ),
        ),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('hiker-created-rule-ignore')),
    );
    expect(ignored, 1);
    await tester.tap(find.text('打开'));
    expect(opened, 1);
  });

  testWidgets('宽屏浮窗居中且不超过最大宽度', (tester) async {
    const rule = HikerRule(raw: {'title': '宽屏小程序'});
    await tester.runAsync(() => rules.writeRules(const [rule]));
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpWorkspace(
      tester,
      media: const MediaQueryData(size: Size(1200, 800)),
    );
    Get.find<HikerCreatedRulePromptStore>().reportSaved(
      rule,
      created: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final bar = find.byKey(const ValueKey('hiker-created-rule-bar'));
    expect(tester.getSize(bar).width, HikerCreatedRuleBar.maxWidth);
    expect(tester.getCenter(bar).dx, closeTo(600, 0.1));
    expect(tester.getBottomRight(bar).dy, closeTo(788, 0.1));
  });

  testWidgets('手机浮窗按 Scaffold 实测高度避让悬浮底栏', (tester) async {
    const rule = HikerRule(raw: {'title': '悬浮底栏避让'});
    await tester.runAsync(() => rules.writeRules(const [rule]));
    tester.view
      ..physicalSize = const Size(430, 860)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpWorkspace(
      tester,
      media: const MediaQueryData(
        size: Size(430, 860),
        padding: EdgeInsets.only(bottom: 106),
        viewPadding: EdgeInsets.only(bottom: 34),
      ),
    );
    Get.find<HikerCreatedRulePromptStore>().reportSaved(
      rule,
      created: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final bar = find.byKey(const ValueKey('hiker-created-rule-bar'));
    expect(tester.getBottomRight(bar).dy, closeTo(746, 0.1));
  });
}

void _noop() {}
