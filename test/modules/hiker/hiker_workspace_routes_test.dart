import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_import_request.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_created_rule_prompt_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_detector.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_miniapp_settings_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_search_results_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_search_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_import_source_sheet.dart';

void main() {
  late Directory temp;
  late HikerRuleStore rules;
  late HikerWorkspaceStore workspace;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_workspace_routes_');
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
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets('顶部左侧图标单击返回我的主题，长按打开小程序设置', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '返回测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
        getPages: [
          GetPage(
            name: AppPages.hikerMiniSettings,
            page: () => const HikerMiniProgramSettingsPage(),
          ),
        ],
      ),
    );
    await _pumpUntil(tester, find.text('返回测试'));
    final workspaceController = Get.find<HikerWorkspaceController>();
    workspaceController.selectTab(
      workspaceController.tabIdForRule('返回测试'),
    );
    await tester.pump();
    await _pumpUntil(tester, find.text('进入详情'));

    await tester.tap(find.byKey(const ValueKey('hiker-workspace-home-logo')));
    await tester.pump();
    expect(
      workspaceController.activeTabId.value,
      HikerWorkspaceController.homeTabId,
    );

    workspaceController.selectTab(
      workspaceController.tabIdForRule('返回测试'),
    );
    await tester.pump();
    await tester.longPress(
      find.byKey(const ValueKey('hiker-workspace-home-logo')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HikerMiniProgramSettingsPage), findsOneWidget);
    expect(find.text('小程序设置'), findsOneWidget);
    expect(find.text('从链接导入合集'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -520));
    await tester.pump();
    expect(find.text('开发者手册'), findsOneWidget);
  });

  testWidgets('专用云口令解析期间来源面板保持显示，不露出普通工作台', (tester) async {
    final resolver = Completer<bool>();
    HikerImportSource? selected = HikerImportSource.link;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  selected = await showHikerImportSourceSheet(
                    context: context,
                    onClipboardSelected: (_) => resolver.future,
                  );
                },
                child: const Text('打开来源'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开来源'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hiker-import-source-clipboard')),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsOneWidget,
    );
    expect(find.text('正在解析并直达专用页面…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    resolver.complete(true);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsNothing,
    );
    expect(selected, isNull);
  });

  testWidgets('顶部搜索、历史与收藏入口直接打开对应页面', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
      ),
    );
    await _pumpUntil(tester, find.byTooltip('搜索小程序'));

    await tester.tap(find.byTooltip('搜索小程序'));
    await tester.pumpAndSettle();
    expect(find.byType(HikerHomeSearchSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(HikerHomeSearchSheet))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('历史记录'));
    await tester.pumpAndSettle();
    expect(find.text('内容历史'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('内容收藏'), findsOneWidget);
  });

  testWidgets('顶部链接导入先关闭来源底栏，再显示中央输入框', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
      ),
    );
    await _pumpUntil(tester, find.byTooltip('导入小程序'));
    await tester.tap(find.byTooltip('导入小程序'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('hiker-import-source-link')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsNothing,
    );
    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.text('从链接导入'), findsOneWidget);
  });

  testWidgets('顶部导入先选择来源，来源底栏关闭后再显示批量选择弹窗', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '已有规则',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    final text = jsonEncode(const [
      {
        'title': '剪贴板新规则一',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
      {
        'title': '剪贴板新规则二',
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
    Get.put<HikerController>(
      _RecordingImportController(rules),
      permanent: true,
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    await tester.tap(find.byTooltip('导入小程序'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsOneWidget,
    );
    expect(find.byType(HikerPage), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('hiker-import-source-clipboard')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-source-sheet')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('hiker-import-selection-sheet')),
      findsOneWidget,
    );
    expect(find.text('检测到 2 个小程序'), findsOneWidget);
    expect(find.text('剪贴板新规则一'), findsOneWidget);
    final primary = find.byKey(
      const ValueKey('hiker-import-selection-primary'),
    );
    await tester.ensureVisible(primary);
    await tester.pump();
    await tester.tap(find.text('导入所选（2）'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-import-selection-sheet')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('hiker-created-rule-bar')),
      findsNothing,
    );
    expect(
      Get.find<HikerCreatedRulePromptStore>().hasPending,
      isFalse,
    );
  });

  testWidgets('顶部单条剪贴板导入先关闭来源底栏，确认后直接进入编辑页', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '已有规则',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    final text = jsonEncode(const {
      'title': '单条剪贴板规则',
      'url': 'hiker://empty',
      'find_rule': 'js:setResult([])',
    });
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
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
        getPages: [
          GetPage(
            name: AppPages.hikerRuleEdit,
            page: () => const HikerRuleEditPage(),
          ),
        ],
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    await tester.tap(find.byTooltip('导入小程序'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hiker-import-source-clipboard')),
    );
    await tester.pumpAndSettle();

    expect(find.text('温馨提示'), findsOneWidget);
    expect(find.textContaining('单条剪贴板规则'), findsOneWidget);
    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.byType(HikerPage), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('温馨提示'), findsNothing);
    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.byType(HikerPage), findsNothing);

    await tester.tap(find.byTooltip('导入小程序'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hiker-import-source-clipboard')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即导入'));
    await tester.pumpAndSettle();

    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.byType(HikerPage), findsNothing);
    expect(find.byType(HikerRuleEditPage), findsOneWidget);
    expect(find.text('单条剪贴板规则'), findsWidgets);
  });

  testWidgets('管理弹窗设置按钮先关闭面板再进入小程序设置页', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '设置入口测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule]));
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
        getPages: [
          GetPage(
            name: AppPages.hikerMiniSettings,
            page: () => const HikerMiniProgramSettingsPage(),
          ),
        ],
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    await tester.tap(find.byTooltip('小程序管理'));
    await tester.pumpAndSettle();
    expect(find.byType(HikerDraggableSheet), findsOneWidget);
    expect(find.byTooltip('小程序设置'), findsOneWidget);

    await tester.tap(find.byTooltip('小程序设置'));
    await tester.pumpAndSettle();

    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.byType(HikerPage), findsNothing);
    expect(find.byType(HikerMiniProgramSettingsPage), findsOneWidget);
    expect(find.text('小程序设置'), findsOneWidget);
  });

  testWidgets('顶部深层小程序 Tab 自动滚入可视区', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(
      () => rules.writeRules([
        for (var index = 1; index <= 16; index++)
          HikerRule(
            raw: {
              'title': '深层小程序${index.toString().padLeft(2, '0')}',
              'url': 'https://example.com/$index',
              'find_rule': 'js:setResult([])',
            },
          ),
      ]),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    final workspaceController = Get.find<HikerWorkspaceController>();
    workspaceController.selectTab(
      workspaceController.tabIdForRule('深层小程序16'),
    );
    await tester.pumpAndSettle();

    final indicator = find.byKey(
      const ValueKey('hiker-workspace-tab-indicator-深层小程序16'),
    );
    expect(indicator, findsOneWidget);
    final rect = tester.getRect(indicator);
    expect(rect.left, greaterThanOrEqualTo(44));
    expect(rect.right, lessThanOrEqualTo(430 - 48));
  });

  testWidgets('顶部新增直接进入编辑页，保存后在工作台显示结果条', (tester) async {
    const rule = HikerRule(
      raw: {
        'title': '已有规则',
        'group': '甲组',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    const created = HikerRule(
      raw: {
        'title': '新增返回规则',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [rule, created]));
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
        getPages: [
          GetPage(
            name: AppPages.hikerRuleEdit,
            page: () => const _FakeRuleEditorPage(),
          ),
        ],
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    await tester.tap(find.byTooltip('新增小程序'));
    await tester.pumpAndSettle();
    expect(find.byType(_FakeRuleEditorPage), findsOneWidget);
    await tester.tap(find.text('模拟保存并返回'));
    await tester.pumpAndSettle();

    expect(find.byType(_FakeRuleEditorPage), findsNothing);
    expect(find.byType(HikerDraggableSheet), findsNothing);
    expect(find.byType(HikerPage), findsNothing);
    expect(find.text('已新增“新增返回规则”'), findsOneWidget);
    expect(rules.rule('新增返回规则'), isNotNull);
  });

  testWidgets('编辑非当前小程序后留在原 Tab，并显示底部打开条', (tester) async {
    const current = HikerRule(
      raw: {
        'title': '当前规则',
        'url': 'https://example.com/current',
        'find_rule': 'js:setResult([])',
      },
    );
    const other = HikerRule(
      raw: {
        'title': '编辑目标规则',
        'url': 'https://example.com/other',
        'find_rule': 'js:setResult([])',
      },
    );
    await tester.runAsync(() => rules.writeRules(const [current, other]));
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerWorkspacePage(
          runtimeFactory: () => _DetailRuntime(rules),
        ),
        getPages: [
          GetPage(
            name: AppPages.hikerRuleEdit,
            page: () => const _FakeExistingRuleEditorPage(),
          ),
        ],
      ),
    );
    await _pumpUntil(tester, find.byTooltip('小程序管理'));
    final workspaceController = Get.find<HikerWorkspaceController>();
    workspaceController.selectTab(
      workspaceController.tabIdForRule(current.title),
    );
    await tester.pump();
    await _pumpUntil(tester, find.text('进入详情'));

    await tester.longPress(find.text(other.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑小程序'));
    await tester.pumpAndSettle();
    expect(find.byType(_FakeExistingRuleEditorPage), findsOneWidget);
    await tester.tap(find.text('模拟保存已有规则'));
    await tester.pumpAndSettle();

    // 883 MainActivity 只刷新规则并在“保存规则 ≠ 当前页”时显示打开条，
    // 不会自动切到刚编辑的小程序。
    expect(workspaceController.activeRuleTitle, current.title);
    expect(find.byType(_FakeExistingRuleEditorPage), findsNothing);
    expect(find.text('已更新“编辑目标规则”'), findsOneWidget);
  });

  testWidgets('搜索地址替换保留原始关键词，避免规则二次编码后搜索为空', (tester) async {
    final runtime = _UrlCaptureSearchRuntime(rules);
    const rule = HikerRule(
      raw: {
        'title': '编码来源',
        'url': 'https://a.test',
        'search_url': 'https://a.test/search/fypage?q=**&from=app',
        'searchFind': 'js:setResult([])',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '我的 电影',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          runtimeFactory: () => runtime,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      runtime.contexts.single.url,
      'https://a.test/search/fypage?q=我的 电影&from=app',
    );
    expect(runtime.contexts.single.keyword, '我的 电影');
  });

  testWidgets('搜索入口卡自动执行内嵌规则并展示真正结果', (tester) async {
    final runtime = _ContinuationSearchRuntime(rules);
    const rule = HikerRule(
      raw: {
        'title': '二段搜索来源',
        'url': 'https://a.test',
        'search_url': 'hiker://empty##**',
        'searchFind': 'js:setResult([])',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HikerSearchResultsPage(
          keyword: '我的',
          mode: HikerHomeSearchMode.single,
          rules: const [rule],
          ruleStore: rules,
          activityStore: activity,
          runtimeFactory: () => runtime,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      runtime.contexts.map((context) => context.type).toList(),
      [HikerExecutionType.search, HikerExecutionType.detail],
    );
    expect(find.text('真正搜索结果'), findsOneWidget);
    expect(find.textContaining('搜索 =>'), findsNothing);
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var index = 0; index < 60; index++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
}

class _DetailRuntime extends HikerRuntimeService {
  _DetailRuntime(super.store);

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.detail) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {'title': '详情内容', 'desc': '正文', 'col_type': 'long_text'},
          ),
        ],
      );
    }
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

class _UrlCaptureSearchRuntime extends HikerRuntimeService {
  _UrlCaptureSearchRuntime(super.store);

  final List<HikerExecutionContext> contexts = <HikerExecutionContext>[];

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    contexts.add(context);
    return const HikerExecutionResult(items: []);
  }
}

class _ContinuationSearchRuntime extends HikerRuntimeService {
  _ContinuationSearchRuntime(super.store);

  final List<HikerExecutionContext> contexts = <HikerExecutionContext>[];

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    contexts.add(context);
    if (context.type == HikerExecutionType.search) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '搜索 => 我的',
              'desc': '高级搜索',
              'url':
                  'hiker://empty#page=fypage#@rule=js:((k)=>{search(k)})("我的")',
              'col_type': 'text_1',
            },
          ),
        ],
      );
    }
    if (context.type == HikerExecutionType.detail) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '真正搜索结果',
              'url': 'https://a.test/detail/1',
              'col_type': 'movie_3',
            },
          ),
        ],
      );
    }
    return const HikerExecutionResult();
  }
}

class _FakeRuleEditorPage extends StatelessWidget {
  const _FakeRuleEditorPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('新增编辑测试页')),
      body: Center(
        child: FilledButton(
          onPressed: () {
            const rule = HikerRule(
              raw: {
                'title': '新增返回规则',
                'url': 'hiker://empty',
                'find_rule': 'js:setResult([])',
              },
            );
            (Get.isRegistered<HikerCreatedRulePromptStore>()
                    ? Get.find<HikerCreatedRulePromptStore>()
                    : Get.put(
                        HikerCreatedRulePromptStore(),
                        permanent: true,
                      ))
                .reportSaved(
                  rule,
                  created: true,
                );
            if (context.mounted) Navigator.of(context).pop(rule);
          },
          child: const Text('模拟保存并返回'),
        ),
      ),
    );
  }
}

class _FakeExistingRuleEditorPage extends StatelessWidget {
  const _FakeExistingRuleEditorPage();

  @override
  Widget build(BuildContext context) {
    final arguments = Get.arguments;
    final rule = arguments is Map ? arguments['rule'] as HikerRule? : null;
    return Scaffold(
      appBar: AppBar(title: const Text('编辑已有小程序测试页')),
      body: Center(
        child: FilledButton(
          onPressed: () {
            if (rule == null) return;
            (Get.isRegistered<HikerCreatedRulePromptStore>()
                    ? Get.find<HikerCreatedRulePromptStore>()
                    : Get.put(
                        HikerCreatedRulePromptStore(),
                        permanent: true,
                      ))
                .reportSaved(rule, created: false);
            if (context.mounted) Navigator.of(context).pop(rule);
          },
          child: const Text('模拟保存已有规则'),
        ),
      ),
    );
  }
}

class _RecordingImportController extends HikerController {
  _RecordingImportController(super.store);

  @override
  Future<HikerImportResult> importRules(
    Iterable<HikerRule> rules, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final selected = rules.toList(growable: false);
    return HikerImportResult(
      kind: HikerImportKind.ruleCollection,
      rules: selected,
      imported: selected.length,
    );
  }
}
