import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_records_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_search_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_icon.dart';
import 'package:yuanying/modules/hiker/views/hiker_search_results_page.dart';
import 'package:yuanying/core/routes/app_pages.dart';

void main() {
  late Directory temp;
  late HikerRuleStore rules;
  late HikerWorkspaceStore workspace;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_workspace_ui_');
    Hive.init(temp.path);
    rules = await HikerRuleStore.open(root: temp);
    workspace = await HikerWorkspaceStore.open();
    activity = await HikerContentActivityStore.open();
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

  Future<void> pumpWorkspace(
    WidgetTester tester, {
    HikerRuntimeService Function()? runtimeFactory,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(430, 860)),
          child: HikerWorkspacePage(runtimeFactory: runtimeFactory),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('工作台默认显示我的主页和核心模块', (tester) async {
    await pumpWorkspace(tester);
    expect(find.text('我的主页'), findsWidgets);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('历史'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);
  });

  testWidgets('长按小程序 Tab 的底部弹窗可直接进入编辑此小程序', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '可编辑小程序',
            'url': 'hiker://empty',
            'find_rule': 'js:setResult([])',
          },
        ),
      ]),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: const HikerWorkspacePage(),
        getPages: [
          GetPage(
            name: AppPages.hikerRuleEdit,
            page: () => const Scaffold(body: Text('EDIT_RULE_MARKER')),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.longPress(find.text('可编辑小程序').last);
    await tester.pumpAndSettle();
    expect(find.text('编辑小程序'), findsOneWidget);
    expect(find.text('收藏此小程序'), findsNothing);
    expect(find.text('取消收藏此小程序'), findsNothing);
    await tester.tap(find.text('编辑小程序'));
    await tester.pumpAndSettle();
    expect(find.text('EDIT_RULE_MARKER'), findsOneWidget);
  });

  test('小程序滚动底部仅固定底栏追加 12dp，桌面与悬浮底栏不追加', () {
    expect(
      HikerPageInsets.resolve(mainBarInset: 80, systemBottom: 34),
      92,
    );
    expect(
      HikerPageInsets.resolve(mainBarInset: 0, systemBottom: 34),
      34,
    );
    expect(
      HikerPageInsets.resolve(mainBarInset: 0, systemBottom: 0),
      0,
    );
    expect(
      HikerPageInsets.resolve(
        mainBarInset: 80,
        systemBottom: 34,
        fixedBarHeight: 48,
      ),
      94,
    );
  });

  testWidgets('顶部双层栏展示五个固定入口且管理弹窗不再重复新增导入', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(raw: {'title': '测试小程序A', 'url': 'https://a.test'}),
        HikerRule(raw: {'title': '测试小程序B', 'url': 'https://b.test'}),
      ]),
    );
    await pumpWorkspace(tester);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey('hiker-workspace-home-logo')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('hiker-workspace-home-logo')),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('hiker-workspace-home-logo')),
        matching: find.byType(InkResponse),
      ),
      findsOneWidget,
    );
    expect(find.text('我的主页'), findsWidgets);
    expect(find.text('测试小程序A'), findsOneWidget);
    expect(find.text('测试小程序B'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-workspace-title')),
      findsOneWidget,
    );
    final topBar = find.byKey(const ValueKey('hiker-workspace-top-bar'));
    final tabRow = find.byKey(const ValueKey('hiker-workspace-tab-row'));
    expect(tester.getRect(topBar).bottom, tester.getRect(tabRow).top);
    final homeTabLabel = find
        .descendant(of: tabRow, matching: find.text('我的主页'))
        .first;
    expect(
      tester.getTopLeft(homeTabLabel).dx - tester.getTopLeft(tabRow).dx,
      lessThan(30),
    );
    expect(find.byTooltip('搜索小程序'), findsOneWidget);
    expect(find.byTooltip('历史记录'), findsOneWidget);
    expect(find.byTooltip('收藏'), findsOneWidget);
    expect(find.byTooltip('导入小程序'), findsOneWidget);
    expect(find.byTooltip('新增小程序'), findsOneWidget);
    expect(find.byTooltip('小程序管理'), findsOneWidget);
    await tester.tap(find.byTooltip('小程序管理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('小程序'), findsWidgets);
    expect(find.byType(DraggableScrollableSheet), findsNothing);
    expect(find.byType(HikerDraggableSheet), findsOneWidget);
    final sheetContext = tester.element(find.byType(HikerAdaptiveSheet));
    expect(
      tester.getSize(find.byType(HikerAdaptiveSheet)).height,
      closeTo(MediaQuery.sizeOf(sheetContext).height * 0.65, 0.01),
    );
    expect(find.byTooltip('关闭'), findsNothing);
    final managerHandle = find.descendant(
      of: find.byKey(const ValueKey('hiker-sheet-resize-handle')),
      matching: find.byType(BottomSheetDragHandle),
    );
    final managerTitle = find
        .descendant(
          of: find.byType(HikerDraggableSheet),
          matching: find.text('小程序'),
        )
        .first;
    expect(
      tester.getRect(managerTitle).top - tester.getRect(managerHandle).bottom,
      closeTo(BottomSheetLayout.contentGap, 0.1),
    );
    final managerSheet = tester.widget<HikerDraggableSheet>(
      find.byType(HikerDraggableSheet),
    );
    expect(managerSheet.initialFactor, 0.65);
    expect(managerSheet.minFactor, 0.4);
    expect(managerSheet.maxFactor, 0.85);
    final manager = find.byType(HikerDraggableSheet);
    expect(
      find.descendant(of: manager, matching: find.byTooltip('新增小程序')),
      findsNothing,
    );
    expect(
      find.descendant(of: manager, matching: find.byTooltip('从剪贴板导入')),
      findsNothing,
    );
    expect(
      find.descendant(of: manager, matching: find.byTooltip('导入文件')),
      findsNothing,
    );
    expect(
      find.descendant(of: manager, matching: find.byTooltip('小程序设置')),
      findsOneWidget,
    );
    expect(find.byTooltip('更多'), findsNothing);
    expect(find.text('分组管理'), findsOneWidget);
    expect(find.text('批量管理'), findsOneWidget);
    expect(find.text('调整顺序'), findsOneWidget);
  });

  testWidgets('首页收藏入口进入内容收藏页且不混入规则收藏', (tester) async {
    await pumpWorkspace(tester);
    await tester.tap(find.text('收藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('内容收藏'), findsOneWidget);
    expect(find.text('还没有收藏内容'), findsOneWidget);
  });

  testWidgets('顶部小程序 Tab 使用主题色同字号且不显示规则图标', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '样式小程序',
            'url': 'https://style.test',
            'icon': 'https://example.com/icon.png',
          },
        ),
      ]),
    );
    await pumpWorkspace(
      tester,
      runtimeFactory: () => _RootDetailRuntime(rules),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final colors = Theme.of(
      tester.element(find.byType(HikerWorkspacePage)),
    ).colorScheme;
    final selectedTitle = tester.widget<Text>(find.text('我的主页').first);
    final unselectedTitle = tester.widget<Text>(find.text('样式小程序'));
    expect(selectedTitle.style?.fontSize, 14);
    expect(selectedTitle.style?.fontWeight, FontWeight.w500);
    expect(selectedTitle.style?.color, colors.primary);
    expect(unselectedTitle.style?.fontSize, selectedTitle.style?.fontSize);
    expect(unselectedTitle.style?.color, colors.onSurface);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('样式小程序'),
          matching: find.byType(InkWell),
        ),
        matching: find.byType(HikerRuleIcon),
      ),
      findsNothing,
    );
    final indicator = tester.widget<Container>(
      find.byKey(const ValueKey('hiker-workspace-tab-indicator-我的主页')).first,
    );
    final decoration = indicator.decoration! as BoxDecoration;
    expect(decoration.color, colors.primary);
    expect(
      decoration.borderRadius,
      const BorderRadius.only(
        topLeft: Radius.circular(3),
        topRight: Radius.circular(3),
      ),
    );
    expect(
      tester
          .getSize(
            find
                .byKey(
                  const ValueKey('hiker-workspace-tab-indicator-我的主页'),
                )
                .first,
          )
          .width,
      inInclusiveRange(14, 56),
    );

    // 选中态切换的第一帧就应由业务选中 Tab 决定下划线归属，
    // 不能等 PageView 动画收尾后才从旧小程序跳过来。
    final workspace = Get.find<HikerWorkspaceController>();
    workspace.selectTab(workspace.tabIdForRule('样式小程序'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('hiker-workspace-tab-indicator-样式小程序')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hiker-workspace-tab-indicator-我的主页')),
      findsNothing,
    );
  });

  testWidgets('无图标规则与有图标规则在顶部 Tab 都只显示文字', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(raw: {'title': '无图标小程序', 'url': 'https://none.test'}),
      ]),
    );
    await pumpWorkspace(tester);
    await tester.pump(const Duration(milliseconds: 200));
    final tab = find.ancestor(
      of: find.text('无图标小程序'),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: tab, matching: find.byType(HikerRuleIcon)),
      findsNothing,
    );
  });

  testWidgets('搜索组件打开专属底部弹窗并返回聚合搜索请求', (tester) async {
    HikerHomeSearchRequest? captured;
    const searchRules = [
      HikerRule(
        raw: {
          'title': '影视甲',
          'url': 'https://a.test',
          'group': '甲',
          'searchFind': 'js:setResult([])',
        },
      ),
      HikerRule(
        raw: {
          'title': '影视乙',
          'url': 'https://b.test',
          'group': '乙',
          'searchFind': 'js:setResult([])',
        },
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  captured = await showHikerHomeSearchSheet(
                    context: context,
                    rules: searchRules,
                  );
                },
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-home-search-mode-toggle')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hiker-home-search-all-groups')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hiker-home-search-group-all')),
      findsOneWidget,
    );
    final searchSheet = tester.widget<HikerDraggableSheet>(
      find.byType(HikerDraggableSheet),
    );
    expect(searchSheet.initialFactor, 0.65);
    expect(searchSheet.minFactor, 0.4);
    expect(searchSheet.maxFactor, 0.85);
    expect(
      find.byKey(const ValueKey('hiker-sheet-resize-handle')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(HikerHomeSearchSheet),
        matching: find.byType(VerticalDivider),
      ),
      findsNothing,
    );
    expect(
      tester.widget<Text>(find.text('搜索小程序')).style?.fontSize,
      20,
    );
    final searchHandle = find.descendant(
      of: find.byKey(const ValueKey('hiker-sheet-resize-handle')),
      matching: find.byType(BottomSheetDragHandle),
    );
    final searchTitle = find.descendant(
      of: find.byType(HikerHomeSearchSheet),
      matching: find.text('搜索小程序'),
    );
    expect(
      tester.getRect(searchTitle).top - tester.getRect(searchHandle).bottom,
      closeTo(BottomSheetLayout.contentGap, 0.1),
    );
    final sheetSafeAreas = tester.widgetList<SafeArea>(
      find.descendant(
        of: find.byType(HikerHomeSearchSheet),
        matching: find.byType(SafeArea),
      ),
    );
    expect(
      sheetSafeAreas.any(
        (area) => !area.top && area.minimum.bottom >= 12,
      ),
      isTrue,
    );
    final submit = find.byKey(const ValueKey('hiker-home-search-submit'));
    await tester.tap(submit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('请输入搜索关键词'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    SmartDialog.dismiss(status: SmartStatus.toast);
    await tester.pump(const Duration(seconds: 3));

    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-search-keyword')),
      '测试关键词',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('hiker-home-search-selected-影视甲')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey('hiker-home-search-mode-toggle')),
    );
    await tester.pump();
    expect(find.text('已选 2'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-home-search-selected-影视甲')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hiker-home-search-selected-影视乙')),
      findsOneWidget,
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.keyword, '测试关键词');
    expect(captured!.mode, HikerHomeSearchMode.aggregate);
    expect(captured!.rules.map((rule) => rule.title), ['影视甲', '影视乙']);
  });

  testWidgets('搜索弹窗拖拽到最小高度后聚合操作区仍完整可用', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const searchRules = [
      HikerRule(
        raw: {
          'title': '影视甲',
          'url': 'https://a.test',
          'group': '影视',
          'searchFind': 'js:setResult([])',
        },
      ),
      HikerRule(
        raw: {
          'title': '影视乙',
          'url': 'https://b.test',
          'group': '影视',
          'searchFind': 'js:setResult([])',
        },
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showHikerHomeSearchSheet(
                  context: context,
                  rules: searchRules,
                ),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final sheet = find.byType(HikerDraggableSheet);
    final handle = find.byKey(const ValueKey('hiker-sheet-resize-handle'));
    expect(tester.getSize(sheet).height, closeTo(844 * 0.65, 0.01));

    await tester.drag(handle, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, closeTo(844 * 0.4, 0.01));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('hiker-home-search-submit')),
      findsOneWidget,
    );
    expect(
      tester
          .getRect(
            find.byKey(const ValueKey('hiker-home-search-submit')),
          )
          .bottom,
      lessThanOrEqualTo(844),
    );
    final compactInput = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('hiker-home-search-input-frame')),
        matching: find.byType(InputDecorator),
      ),
    );
    final compactSubmit = tester.getRect(
      find.byKey(const ValueKey('hiker-home-search-submit-surface')),
    );
    expect(compactSubmit.center.dy, closeTo(compactInput.center.dy, 0.01));

    await tester.tap(
      find.byKey(const ValueKey('hiker-home-search-mode-toggle')),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('已选 2'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);
  });

  testWidgets('聚合搜索结果在独立页面按来源小程序分组展示', (tester) async {
    const searchRules = [
      HikerRule(raw: {'title': '来源甲', 'url': 'https://a.test'}),
      HikerRule(raw: {'title': '来源乙', 'url': 'https://b.test'}),
      HikerRule(raw: {'title': '来源丙', 'url': 'https://c.test'}),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '关键词',
          mode: HikerHomeSearchMode.aggregate,
          rules: searchRules,
          ruleStore: rules,
          activityStore: activity,
          searchRunner: (rule, keyword, page) async {
            if (rule.title == '来源乙') {
              return const HikerExecutionResult(items: []);
            }
            if (rule.title == '来源丙') throw StateError('模拟来源失败');
            return HikerExecutionResult(
              items: [
                HikerItem(
                  raw: {
                    'title': '${rule.title}-$keyword-结果',
                    'url': 'https://example.com/detail',
                    'col_type': 'text_1',
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('来源甲'), findsOneWidget);
    expect(find.text('来源甲-关键词-结果'), findsOneWidget);
    expect(find.text('来源乙-关键词-结果'), findsNothing);
    expect(find.textContaining('来源丙-关键词'), findsNothing);
    expect(find.text('1 个来源搜索失败，已自动忽略'), findsOneWidget);
    expect(find.text('来源丙 · 失败'), findsOneWidget);
  });

  testWidgets('搜索结果支持滚动分页、去重并在无新数据时停止', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '分页来源',
        'url': 'https://a.test',
        'search_url': 'https://a.test/search?q=**&page=fypage',
        'searchFind': 'js:setResult([])',
      },
    );
    final pages = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '分页',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          searchRunner: (rule, keyword, page) async {
            pages.add(page);
            if (page == 1) {
              return const HikerExecutionResult(
                items: [
                  HikerItem(
                    raw: {
                      'title': '第一页结果',
                      'url': 'https://example.com/1',
                      'col_type': 'text_1',
                    },
                  ),
                ],
              );
            }
            if (page == 2) {
              return const HikerExecutionResult(
                items: [
                  HikerItem(
                    raw: {
                      'title': '第二页结果',
                      'url': 'https://example.com/2',
                      'col_type': 'text_1',
                    },
                  ),
                ],
              );
            }
            return const HikerExecutionResult(items: []);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一页结果'), findsOneWidget);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    expect(find.text('第二页结果'), findsOneWidget);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 3]);
    expect(find.text('没有更多结果'), findsOneWidget);
    expect(find.text('第一页结果'), findsOneWidget);
    expect(find.text('第二页结果'), findsOneWidget);
  });

  testWidgets('搜索卡片过滤占位文案、控制项和无跳转链接', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '结果清洗来源',
        'url': 'https://a.test',
        'search_url': 'https://a.test/search?q=**&page=fypage',
        'searchFind': 'js:setResult([])',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '测试',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          searchRunner: (rule, keyword, page) async {
            return const HikerExecutionResult(
              items: [
                HikerItem(raw: {'title': '没有搜索到内容', 'col_type': 'text_1'}),
                HikerItem(raw: {'title': '没搜到「测试」', 'col_type': 'text_1'}),
                HikerItem(
                  raw: {
                    'title': '没有找到「测试」相关影片',
                    'col_type': 'text_1',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '🔍 测试',
                    'url': 'hiker://empty',
                    'col_type': 'text_1',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '清除重搜',
                    'url': '#noLoading#@lazyRule=js:back()',
                    'col_type': 'scroll_button',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '搜索',
                    'url': '(()=>{return hikerEmpty})()',
                    'col_type': 'input',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '',
                    'url': '',
                    'col_type': 'blank_block',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '有效结果',
                    'url': 'https://a.test/detail/1',
                    'col_type': 'movie_3',
                  },
                ),
                HikerItem(
                  raw: {
                    'title': '搜索 => 测试',
                    'desc': '高级搜索',
                    'url': 'hiker://empty#page=fypage#@rule=js:search()',
                    'col_type': 'text_1',
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('有效结果'), findsOneWidget);
    expect(find.text('搜索 => 测试'), findsNothing);
    expect(find.text('没有搜索到内容'), findsNothing);
    expect(find.text('没搜到「测试」'), findsNothing);
    expect(find.text('没有找到「测试」相关影片'), findsNothing);
    expect(find.text('🔍 测试'), findsNothing);
    expect(find.text('清除重搜'), findsNothing);
    expect(find.text('搜索'), findsNothing);
  });

  testWidgets('不支持页码的搜索规则不显示加载更多', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '单页来源',
        'url': 'https://a.test',
        'searchFind': 'js:setResult([])',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '测试',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          searchRunner: (rule, keyword, page) async {
            return const HikerExecutionResult(
              items: [
                HikerItem(
                  raw: {
                    'title': '单页结果',
                    'url': 'https://a.test/detail/1',
                    'col_type': 'movie_3',
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('单页结果'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    expect(find.text('没有更多结果'), findsOneWidget);
  });

  testWidgets('聚合搜索首屏先执行规则预处理再运行搜索脚本', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '预处理搜索来源',
        'url': 'https://a.test',
        'preRule': 'js:putMyVar("search_ready","1");',
        'search_url': 'https://a.test/search?q=**&page=fypage',
        'searchFind': 'js:setResult([])',
      },
    );
    final runtime = _SearchPreRuleRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '预处理',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          runtimeFactory: () => runtime,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(runtime.types, [
      HikerExecutionType.preHome,
      HikerExecutionType.search,
    ]);
    expect(runtime.contexts.last.keyword, '预处理');
    expect(runtime.contexts.last.pageNumber, 1);
    expect(find.text('预处理后搜索结果'), findsOneWidget);
  });

  testWidgets('搜索结果列表滚动接近底部时自动加载下一页', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '滚动分页来源',
        'url': 'https://a.test',
        'search_url': 'https://a.test/search?q=**&page=fypage',
        'searchFind': 'js:setResult([])',
      },
    );
    final pages = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '滚动',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          searchRunner: (rule, keyword, page) async {
            pages.add(page);
            if (page == 1) {
              return HikerExecutionResult(
                items: [
                  for (var index = 0; index < 24; index++)
                    HikerItem(
                      raw: {
                        'title': '第一页-$index',
                        'url': 'https://a.test/1/$index',
                        'col_type': 'movie_3',
                      },
                    ),
                ],
              );
            }
            return HikerExecutionResult(
              items: [
                for (var index = 0; index < 8; index++)
                  HikerItem(
                    raw: {
                      'title': '第二页-$index',
                      'url': 'https://a.test/2/$index',
                      'col_type': 'movie_3',
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final resultList = find.byKey(
      const PageStorageKey('hiker-search-results'),
    );
    await tester.drag(resultList, const Offset(0, -6000));
    await tester.pumpAndSettle();

    expect(pages.take(2), [1, 2]);
    expect(find.textContaining('第二页-'), findsWidgets);
  });

  testWidgets('首页最近访问按钮点击后进入对应小程序', (tester) async {
    await tester.runAsync(() async {
      await rules.writeRules(const [
        HikerRule(raw: {'title': '100%短剧', 'url': 'https://percent.test'}),
      ]);
      await rules.markRuleUsed('100%短剧');
    });
    HikerItem? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: HikerHomeRenderer(
          theme: HikerHomeTheme.builtInDefault(),
          ruleStore: rules,
          activityStore: activity,
          onOpenItem: (item) async => opened = item,
          onOpenUrl: (_) async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final recentButton = find.text('100%短剧');
    expect(recentButton, findsOneWidget);
    await tester.tap(recentButton);
    await tester.pump();
    expect(opened, isNotNull);
    expect(opened!.url, 'hiker://home@${Uri.encodeComponent('100%短剧')}');
    expect(
      Uri.decodeComponent(opened!.url.substring('hiker://home@'.length)),
      '100%短剧',
    );
  });

  testWidgets('主题入口可打开主题管理页', (tester) async {
    await pumpWorkspace(tester);
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    expect(find.text('首页主题'), findsOneWidget);
    expect(find.text('默认主题'), findsOneWidget);
  });

  testWidgets('默认主题与其他主题均在小程序我的主页内预览', (tester) async {
    final candidate =
        HikerHomeTheme.empty(
          id: 'preview_other',
          name: '候选主题',
          orderIndex: 1,
        ).copyWith(
          modules: const [
            HikerHomeModule(
              name: '候选区块',
              title: '候选主题预览内容',
              type: 'text_1',
            ),
          ],
        );
    await tester.runAsync(() => workspace.upsertTheme(candidate));
    await pumpWorkspace(tester);

    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    expect(find.text('首页主题'), findsOneWidget);
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    expect(find.text('正在预览「默认主题」，尚未应用'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.textContaining('正在预览'), findsNothing);

    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('候选主题'));
    await tester.pumpAndSettle();
    expect(find.text('正在预览「候选主题」，尚未应用'), findsOneWidget);
    expect(find.text('候选主题预览内容'), findsOneWidget);
    expect(workspace.activeTheme.name, '默认主题');
  });

  testWidgets('工作台根页面隐藏重复顶部栏，详情顶部为返回、收藏和更多', (tester) async {
    // 该用例只验证顶部栏契约；移除记录存储避免在测试假时钟中等待 Hive 写盘。
    Get.delete<HikerContentActivityStore>(force: true);
    HikerContentController? contentController;
    const rule = HikerRule(
      raw: {
        'title': '顶部栏测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerContentPage(
          rule: rule,
          runtime: _RootDetailRuntime(rules),
          embeddedInWorkspace: true,
          hideRootAppBar: true,
          onControllerCreated: (value) => contentController = value,
          onNavigateBack: () async => contentController?.goBack(),
        ),
      ),
    );
    await _pumpUntil(tester, find.text('进入详情'));
    expect(find.byType(AppBar), findsNothing);

    await tester.tap(find.text('进入详情'));
    await _pumpUntil(tester, find.text('详情内容'));
    expect(find.byTooltip('返回'), findsOneWidget);
    expect(find.byTooltip('收藏'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byTooltip('页面菜单'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsNothing);
    expect(find.byTooltip('刷新'), findsNothing);

    await tester.tap(find.byTooltip('页面菜单'));
    await tester.pumpAndSettle();
    expect(find.text('返回首页'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('返回'));
    await _pumpUntil(tester, find.text('进入详情'));
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('工作台详情菜单提供退出且不再显示搜索', (tester) async {
    Get.delete<HikerContentActivityStore>(force: true);
    const rule = HikerRule(
      raw: {
        'title': '沉浸式菜单测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    var exited = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: HikerContentPage(
          rule: rule,
          runtime: _RootDetailRuntime(rules),
          embeddedInWorkspace: true,
          hideRootAppBar: true,
          onNavigateBack: () async => exited++,
        ),
      ),
    );
    await _pumpUntil(tester, find.text('进入详情'));
    await tester.tap(find.text('进入详情'));
    await _pumpUntil(tester, find.text('详情内容'));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('退出页面'), findsOneWidget);
    expect(find.text('搜索'), findsNothing);
    await tester.tap(find.text('退出页面'));
    await tester.pumpAndSettle();
    expect(exited, 1);
  });

  testWidgets('工作台支持左右滑动切换小程序 Tab', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '滑动测试',
            'url': 'https://example.com/home',
            'find_rule': 'js:setResult([])',
          },
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _RootDetailRuntime(rules),
        ),
      ),
    );
    await _pumpUntil(tester, find.text('收藏'));
    final initialIndicator = find.byKey(
      const ValueKey('hiker-workspace-tab-indicator-我的主页'),
    );
    final initialLeft = tester.getRect(initialIndicator).left;
    final pageView = find.byType(PageView).first;
    final swipeLeft = await tester.startGesture(
      tester.getCenter(pageView),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await swipeLeft.moveBy(const Offset(-25, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final pageController = tester.widget<PageView>(pageView).controller!;
    expect(pageController.page, greaterThan(0));
    expect(pageController.page, lessThan(1));
    final movingLeft = tester.getRect(initialIndicator).left;
    expect(movingLeft, greaterThan(initialLeft));
    expect(movingLeft, lessThan(initialLeft + 40));
    for (var i = 0; i < 16; i++) {
      await swipeLeft.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await swipeLeft.up();
    await tester.pumpAndSettle();
    await _pumpUntil(tester, find.text('进入详情'));
    expect(find.text('进入详情'), findsOneWidget);
    final selectedIndicator = find.byKey(
      const ValueKey('hiker-workspace-tab-indicator-滑动测试'),
    );
    expect(selectedIndicator, findsOneWidget);
    expect(tester.getRect(selectedIndicator).left, greaterThan(movingLeft));

    final swipeRight = await tester.startGesture(
      tester.getCenter(pageView),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    for (var i = 0; i < 16; i++) {
      await swipeRight.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await swipeRight.up();
    await tester.pumpAndSettle();
    await _pumpUntil(tester, find.text('收藏'));
    expect(find.text('收藏'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-workspace-tab-indicator-我的主页')),
      findsOneWidget,
    );
  });

  testWidgets('已加载的小程序在下拉刷新及管理弹窗后保持会话缓存', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '缓存测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    final runtime = _RootDetailRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: HikerWorkspacePage(runtimeFactory: () => runtime),
      ),
    );
    await _pumpUntil(tester, find.text('缓存测试'));
    final workspace = Get.find<HikerWorkspaceController>();
    workspace.selectTab(workspace.tabIdForRule('缓存测试'));
    await tester.pump();
    await _pumpUntil(tester, find.text('进入详情'));
    expect(runtime.homeExecutions, 1);

    await tester.runAsync(() => rules.markRuleUsed('缓存测试'));
    await tester.tap(find.byTooltip('小程序管理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('关闭'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('进入详情'), findsOneWidget);
    expect(runtime.homeExecutions, 1);

    await tester.runAsync(() => rules.setRuleGroup('缓存测试', '管理分组'));
    await tester.runAsync(() => Get.find<HikerController>().load());
    await tester.pump();
    expect(runtime.homeExecutions, 1);

    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '缓存测试',
            'url': 'https://example.com/home-v2',
            'find_rule': 'js:setResult([])',
          },
        ),
      ]),
    );
    await tester.runAsync(() => Get.find<HikerController>().load());
    await _pumpUntil(tester, find.text('进入详情'));
    expect(runtime.homeExecutions, 2);
  });

  testWidgets('进入详情立即切到最终顶部坐标，不通过高度动画下移进度条和退出按钮', (
    tester,
  ) async {
    const rule = HikerRule(
      raw: {
        'title': '即时详情坐标测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    final runtime = _DelayedRootDetailRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(430, 860)),
          child: HikerWorkspacePage(runtimeFactory: () => runtime),
        ),
      ),
    );
    await _pumpUntil(tester, find.text('即时详情坐标测试'));
    final workspace = Get.find<HikerWorkspaceController>();
    workspace.selectTab(workspace.tabIdForRule('即时详情坐标测试'));
    await tester.pump();
    await _pumpUntil(tester, find.text('进入沉浸详情'));

    final page = find.byType(HikerContentPage);
    final beforeTop = tester.getTopLeft(page).dy;
    expect(beforeTop, greaterThan(0));
    expect(
      find.ancestor(of: page, matching: find.byType(AnimatedSize)),
      findsNothing,
    );

    await tester.tap(find.text('进入沉浸详情'));
    await tester.pump();

    final progress = find.byKey(const ValueKey('hiker-top-page-progress'));
    expect(progress, findsOneWidget);
    final atEntry = tester.getTopLeft(page).dy;
    final progressAtEntry = tester.getTopLeft(progress).dy;
    expect(atEntry, 0);
    expect(progressAtEntry, atEntry);
    expect(
      tester.getTopLeft(find.byTooltip('页面菜单')).dy,
      lessThan(80),
      reason: '右上角退出/菜单入口从首帧起就在沉浸页最终顶部区域',
    );

    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getTopLeft(page).dy, atEntry);
    expect(tester.getTopLeft(progress).dy, progressAtEntry);
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getTopLeft(page).dy, atEntry);
    expect(tester.getTopLeft(progress).dy, progressAtEntry);
  });

  testWidgets('切到远端小程序 Tab 后返回我的主页不重建首页渲染状态', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '缓存一号',
            'url': 'https://example.com/one',
            'find_rule': 'js:setResult([])',
          },
        ),
        HikerRule(
          raw: {
            'title': '缓存二号',
            'url': 'https://example.com/two',
            'find_rule': 'js:setResult([])',
          },
        ),
        HikerRule(
          raw: {
            'title': '缓存三号',
            'url': 'https://example.com/three',
            'find_rule': 'js:setResult([])',
          },
        ),
      ]),
    );
    final runtime = _RootDetailRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: HikerWorkspacePage(runtimeFactory: () => runtime),
      ),
    );
    await _pumpUntil(tester, find.text('收藏'));
    final homeStateBefore = tester.state(find.byType(HikerHomeRenderer));
    final workspace = Get.find<HikerWorkspaceController>();

    workspace.selectTab(workspace.tabIdForRule('缓存三号'));
    await tester.pump();
    await _pumpUntil(tester, find.text('进入详情'));
    expect(find.byType(HikerHomeRenderer), findsNothing);

    workspace.selectTab(HikerWorkspaceController.homeTabId);
    await tester.pump();
    await _pumpUntil(tester, find.text('收藏'));
    final homeStateAfter = tester.state(find.byType(HikerHomeRenderer));
    expect(identical(homeStateBefore, homeStateAfter), isTrue);
    expect(
      workspace.activeTabId.value,
      HikerWorkspaceController.homeTabId,
    );
  });

  testWidgets('短内容小程序支持鼠标下拉刷新', (tester) async {
    await tester.runAsync(
      () => rules.writeRules(const [
        HikerRule(
          raw: {
            'title': '刷新测试',
            'url': 'https://example.com/home',
            'find_rule': 'js:setResult([])',
          },
        ),
      ]),
    );
    final runtime = _RootDetailRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: HikerWorkspacePage(runtimeFactory: () => runtime),
      ),
    );
    await _pumpUntil(tester, find.text('刷新测试'));
    final workspace = Get.find<HikerWorkspaceController>();
    workspace.selectTab(workspace.tabIdForRule('刷新测试'));
    await tester.pump();
    await _pumpUntil(tester, find.text('进入详情'));
    expect(runtime.homeExecutions, 1);

    final scrollView = find.byType(CustomScrollView).first;
    final pull = await tester.startGesture(
      tester.getCenter(scrollView),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    for (var i = 0; i < 18; i++) {
      await pull.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await pull.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(runtime.homeExecutions, greaterThan(1));
  });

  testWidgets('历史记录直接进入详情而不切换或重建小程序 Tab', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '历史测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    final now = DateTime.now();
    final record = HikerContentRecord(
      ruleTitle: rule.title,
      ruleGroup: rule.group,
      ruleBaseUrl: rule.url,
      ruleSnapshot: rule.raw,
      kind: HikerContentRecordKind.detailList,
      url: 'https://example.com/detail',
      title: '已看详情',
      createdAt: now,
      updatedAt: now,
    );
    await tester.runAsync(() => activity.recordHistory(record));
    final runtime = _RootDetailRuntime(rules);
    await tester.pumpWidget(
      MaterialApp(
        home: HikerWorkspacePage(runtimeFactory: () => runtime),
      ),
    );
    await _pumpUntil(tester, find.text('历史'));
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('内容历史'), findsOneWidget);
    // 记录页持有 store 引用；详情页不再重复写历史，避免测试假时钟等待 Hive。
    Get.delete<HikerContentActivityStore>(force: true);
    await tester.tap(find.text('已看详情'));
    await _pumpUntil(tester, find.text('详情内容'));
    expect(find.byType(HikerContentPage), findsOneWidget);
    expect(Get.find<HikerWorkspaceController>().isHomeActive, isTrue);
  });

  testWidgets('收藏与历史卡片展示大封面、来源、分组、位置和类型', (tester) async {
    final now = DateTime.now();
    final record = HikerContentRecord(
      ruleTitle: '卡片样式测试',
      ruleGroup: '影视',
      ruleBaseUrl: 'https://example.com',
      kind: HikerContentRecordKind.detailList,
      url: 'https://example.com/detail/42',
      title: '带封面的收藏内容',
      picUrl: 'https://example.com/cover.jpg',
      group: '影视',
      createdAt: now,
      updatedAt: now,
      lastViewedAt: now,
    );
    await tester.runAsync(() => activity.toggleCollection(record));
    await tester.pumpWidget(
      MaterialApp(
        home: HikerContentRecordsPage(
          mode: HikerContentRecordsMode.collection,
          store: activity,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('带封面的收藏内容'), findsOneWidget);
    expect(find.text('卡片样式测试'), findsOneWidget);
    expect(find.text('影视'), findsOneWidget);
    expect(find.text('二级列表'), findsOneWidget);
    expect(find.text('https://example.com/detail/42'), findsOneWidget);
    expect(find.textContaining('今天 '), findsOneWidget);
    expect(find.byTooltip('移除记录'), findsOneWidget);
    final cover = find.byKey(
      ValueKey('hiker-record-cover-${record.storageKey}'),
    );
    expect(tester.getSize(cover), const Size(80, 110));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('动态详情记录完整展示地址、标识、规则图标并补出旧记录封面', (tester) async {
    final now = DateTime.now();
    const dynamicUrl =
        'hiker://empty#page=fypageautoCache#@rule=js:erji("vod/detail?id=7","http://img.test.com/cover.webp")';
    final record = HikerContentRecord(
      ruleTitle: '4K河豚',
      ruleGroup: '影视',
      kind: HikerContentRecordKind.detailList,
      ruleSnapshot: const {'title': '4K河豚', 'icon': '#FF336699'},
      url: dynamicUrl,
      title: '“”<small>灵魂巡逻队\n未知</small>',
      createdAt: now,
      updatedAt: now,
      lastViewedAt: now,
    );
    final noCover = HikerContentRecord(
      ruleTitle: '无封面测试',
      kind: HikerContentRecordKind.detailList,
      url: 'https://example.com/no-cover',
      title: '没有封面',
      createdAt: now,
      updatedAt: now,
      lastViewedAt: now,
    );
    await tester.runAsync(() async {
      await activity.saveCollection(record);
      await activity.saveCollection(noCover);
    });
    String? copiedUrl;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedUrl = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        home: HikerContentRecordsPage(
          mode: HikerContentRecordsMode.collection,
          store: activity,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('灵魂巡逻队 未知'), findsOneWidget);
    expect(find.textContaining('<small>'), findsNothing);
    expect(find.text(dynamicUrl), findsOneWidget);
    expect(find.textContaining('#page=fypageautoCache#'), findsOneWidget);
    final icons = tester.widgetList<HikerRuleIcon>(
      find.byType(HikerRuleIcon),
    );
    expect(icons.any((icon) => icon.icon == '#FF336699'), isTrue);
    expect(icons.length, 2);
    final image = tester.widget<HikerNetworkImage>(
      find.byType(HikerNetworkImage),
    );
    expect(image.url, 'http://img.test.com/cover.webp');
    expect(
      find.byIcon(Icons.broken_image_outlined),
      findsOneWidget,
    );
    final urlText = tester.widget<Text>(
      find.byKey(ValueKey('hiker-record-url-${record.storageKey}')),
    );
    expect(urlText.maxLines, 1);
    expect(
      find.ancestor(
        of: find.byKey(ValueKey('hiker-record-url-${record.storageKey}')),
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(ValueKey('hiker-record-copy-url-${record.storageKey}')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(copiedUrl, dynamicUrl);
    expect(find.text('已复制完整链接'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await SmartDialog.dismiss();
    await tester.pump(const Duration(seconds: 3));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
}

class _RootDetailRuntime extends HikerRuntimeService {
  _RootDetailRuntime(super.store);

  int homeExecutions = 0;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.detail) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '详情内容',
              'desc': '正文',
              'col_type': 'long_text',
            },
          ),
        ],
      );
    }
    homeExecutions++;
    return const HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': '进入详情',
            'url': 'https://example.com/detail',
            'col_type': 'movie_3',
          },
        ),
      ],
    );
  }
}

class _DelayedRootDetailRuntime extends HikerRuntimeService {
  _DelayedRootDetailRuntime(super.store);

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) {
    if (context.type == HikerExecutionType.detail) {
      return Completer<HikerExecutionResult>().future;
    }
    return Future.value(
      const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '进入沉浸详情',
              'url': 'https://example.com/detail#immersiveTheme#',
              'col_type': 'movie_3',
            },
          ),
        ],
      ),
    );
  }
}

class _SearchPreRuleRuntime extends HikerRuntimeService {
  _SearchPreRuleRuntime(super.store);

  final List<HikerExecutionType> types = <HikerExecutionType>[];
  final List<HikerExecutionContext> contexts = <HikerExecutionContext>[];

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    types.add(context.type);
    contexts.add(context);
    if (context.type == HikerExecutionType.preHome) {
      return const HikerExecutionResult();
    }
    return const HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': '预处理后搜索结果',
            'url': 'https://a.test/detail/1',
            'col_type': 'movie_3',
          },
        ),
      ],
    );
  }
}
