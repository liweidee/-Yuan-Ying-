import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_theme_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_edit_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_manager_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_preview.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_theme_editor_');
    Hive.init(temp.path);
  });

  tearDown(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets('旧版转义收藏标题经首页快速求值后不残留反斜杠', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/escape_rules')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    final theme =
        HikerHomeTheme.empty(
          id: 'escaped_collection',
          name: '转义收藏测试',
        ).copyWith(
          modules: const [
            HikerHomeModule(
              name: '收藏卡片',
              title: r"@js:'我的收藏\n\n\<small>'+collection.length+'条珍藏\</small>'",
              url: 'hiker://collection',
              type: 'card_pic_2',
            ),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: ruleStore,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    final title = tester.widget<HikerStyledText>(
      find.byWidgetPredicate(
        (widget) => widget is HikerStyledText && widget.value.contains('条珍藏'),
      ),
    );
    expect(title.value, contains('\n\n<small>'));
    expect(title.value, contains('条珍藏</small>'));
    expect(title.value, isNot(contains(r'\')));
  });

  testWidgets('移动端编辑主题可添加书签、分组、组内元素并修改常量', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    HikerHomeTheme? saved;
    final source = HikerHomeTheme.empty(id: 'edit', name: '编辑测试');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  saved = await Navigator.of(context).push<HikerHomeTheme>(
                    MaterialPageRoute(
                      builder: (_) => HikerHomeThemeEditPage(theme: source),
                    ),
                  );
                },
                child: const Text('打开编辑'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();
    expect(find.text('页面内容'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('重命名主题'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-theme-editor-name-input')),
      '重命名测试',
    );
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.text('重命名测试'), findsOneWidget);

    await _pickAddElement(tester, '书签');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-name')),
      '自定义书签',
    );
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-title')),
      '我的收藏',
    );
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-url')),
      'hiker://collection',
    );
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.text('自定义书签'), findsOneWidget);

    await _pickAddElement(tester, '书签组');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-group-name')),
      '首页组',
    );
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.text('首页组'), findsOneWidget);

    await tester.tap(find.byTooltip('在组内添加元素').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-name')),
      '组内书签',
    );
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-title')),
      '组内标题',
    );
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-module-url')),
      'hiker://history',
    );
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.text('组内书签'), findsOneWidget);

    await tester.tap(find.text('全局设置'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-home-setting-maxHomeCount')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('hiker-home-setting-maxHomeCount')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-setting-maxHomeCount')),
      '18',
    );
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    final value = saved!;
    expect(value.name, '重命名测试');
    expect(value.modules, hasLength(2));
    expect(value.modules.first.url, 'hiker://collection');
    expect(value.modules.last.pattern, 3);
    expect(value.modules.last.children.single.name, '组内书签');
    expect(value.settings['maxHomeCount'], 18);
    expect(value.settings['topPic'], 'hiker://images/logo');
  });

  testWidgets('编辑设置后切回页面内容，实时预览使用尚未保存的常量', (tester) async {
    final source = HikerHomeTheme.empty(id: 'preview_settings', name: '预览设置');
    await tester.pumpWidget(
      MaterialApp(home: HikerHomeThemeEditPage(theme: source)),
    );
    await tester.tap(find.text('全局设置'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-setting-topPic')),
      'https://example.com/unsaved-logo.png',
    );
    await tester.tap(find.text('页面内容'));
    await tester.pumpAndSettle();
    final preview = tester.widget<HikerHomeThemePreview>(
      find.byKey(const ValueKey('hiker-theme-editor-live-preview')),
    );
    expect(
      preview.theme.settings['topPic'],
      'https://example.com/unsaved-logo.png',
    );
  });

  testWidgets('桌面端主题导入确认弹窗限制最大宽度', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = (await tester.runAsync(HikerWorkspaceStore.open))!;
    final token = HikerHomeThemeCodec.encodeTheme(
      HikerHomeTheme.builtInDefault().copyWith(
        id: 'desktop_import',
        name: '宽屏导入主题',
        builtIn: false,
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': token};
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: HikerHomeThemeManagerPage(
          store: store,
          activeThemeId: HikerHomeTheme.defaultThemeId,
        ),
      ),
    );
    await tester.tap(find.byTooltip('从剪贴板导入'));
    await tester.pumpAndSettle();
    expect(find.text('导入首页主题'), findsOneWidget);
    final dialogSurface = find.descendant(
      of: find.byType(Dialog),
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.type == MaterialType.card,
      ),
    );
    final dialogWidth = tester.getSize(dialogSurface.first).width;
    expect(dialogWidth, lessThanOrEqualTo(460));
    expect(dialogWidth, greaterThanOrEqualTo(280));
  });

  testWidgets('主题管理可导出 883 口令并从剪贴板导入保存应用', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = (await tester.runAsync(HikerWorkspaceStore.open))!;
    final source = HikerHomeTheme(
      id: 'theme_source',
      name: '分享主题',
      orderIndex: 1,
      builtIn: false,
      settings: <String, dynamic>{
        ...HikerHomeTheme.defaultSettings(),
        'topPic': 'https://example.com/top.jpg',
      },
      updatedAt: DateTime(2026, 12, 16),
      modules: const [
        HikerHomeModule(
          name: '收藏',
          title: '收藏',
          url: 'hiker://collection',
          type: 'icon_5',
        ),
        HikerHomeModule(name: '关闭项', status: false),
      ],
    );
    await tester.runAsync(() => store.upsertTheme(source));
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String?;
              return null;
            }
            if (call.method == 'Clipboard.getData') {
              return clipboard == null
                  ? null
                  : <String, dynamic>{'text': clipboard};
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    HikerHomeThemeManagerResult? result;
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result =
                      await Navigator.of(
                        context,
                      ).push<HikerHomeThemeManagerResult>(
                        MaterialPageRoute(
                          builder: (_) => HikerHomeThemeManagerPage(
                            store: store,
                            activeThemeId: HikerHomeTheme.defaultThemeId,
                          ),
                        ),
                      );
                },
                child: const Text('打开主题管理'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开主题管理'));
    await tester.pumpAndSettle();
    expect(find.text('分享主题'), findsOneWidget);

    await tester.tap(find.byTooltip('主题操作').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享 / 导出'));
    await tester.pumpAndSettle();
    expect(find.text('完整主题'), findsOneWidget);
    expect(find.text('仅启用项'), findsOneWidget);
    expect(
      tester.getSize(
        find.byKey(const ValueKey('hiker-theme-share-close')),
      ),
      const Size.square(44),
    );
    final shareTitle = tester.widget<Text>(find.text('分享 / 导出'));
    expect(shareTitle.style?.fontSize, 20);
    expect(shareTitle.style?.fontWeight, FontWeight.w600);
    await tester.tap(
      find.byKey(const ValueKey('hiker-theme-share-theme-full-copy')),
    );
    await tester.pumpAndSettle();
    expect(clipboard, contains(HikerHomeThemeCodec.themeMarker));
    expect(find.text('主题口令已复制'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    SmartDialog.dismiss(status: SmartStatus.toast);
    await tester.pump(const Duration(seconds: 3));
    final exported = HikerHomeThemeCodec.decode(clipboard!).single;
    expect(exported.modules, hasLength(2));
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    final imported = source.copyWith(name: '剪贴板导入主题');
    clipboard = imported.toHikerShareText();
    expect(find.byTooltip('从剪贴板导入'), findsOneWidget);
    expect(find.byTooltip('从文件导入'), findsOneWidget);
    await tester.tap(find.byTooltip('从剪贴板导入'));
    await tester.pumpAndSettle();
    expect(find.text('保存并应用'), findsOneWidget);
    final cancelButton = find.byKey(
      const ValueKey('hiker-theme-import-cancel'),
    );
    final previewButton = find.byKey(
      const ValueKey('hiker-theme-import-preview'),
    );
    final saveButton = find.byKey(
      const ValueKey('hiker-theme-import-save'),
    );
    final applyButton = find.byKey(
      const ValueKey('hiker-theme-import-apply'),
    );
    final cancelRect = tester.getRect(cancelButton);
    final previewRect = tester.getRect(previewButton);
    final saveRect = tester.getRect(saveButton);
    final applyRect = tester.getRect(applyButton);
    expect((cancelRect.center.dy - previewRect.center.dy).abs(), lessThan(0.5));
    expect((saveRect.center.dy - applyRect.center.dy).abs(), lessThan(0.5));
    expect(saveRect.top, greaterThan(cancelRect.bottom));
    await tester.tap(
      find.byKey(const ValueKey('hiker-theme-import-apply')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hiker-theme-name-input')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('hiker-theme-name-input')),
      '剪贴板导入主题',
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('打开主题管理'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主题管理提示使用 SmartDialog Toast 而不是 SnackBar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = (await tester.runAsync(HikerWorkspaceStore.open))!;
    await tester.runAsync(
      () => store.upsertTheme(
        HikerHomeTheme.empty(id: 'toast_theme', name: '提示主题'),
      ),
    );
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String?;
              return null;
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: HikerHomeThemeManagerPage(
          store: store,
          activeThemeId: HikerHomeTheme.defaultThemeId,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('主题操作').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享 / 导出'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hiker-theme-share-theme-full-copy')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(clipboard, isNotNull);
    expect(find.text('主题口令已复制'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    SmartDialog.dismiss(status: SmartStatus.toast);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('首页等待全部动态模块完成后一次性显示', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/batch_rules')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    final first = Completer<void>();
    final second = Completer<void>();
    final theme =
        HikerHomeTheme.empty(
          id: 'batch',
          name: '批量加载主题',
        ).copyWith(
          modules: const [
            HikerHomeModule(name: '静态模块', title: '静态模块', type: 'text_1'),
            HikerHomeModule(name: '动态一', pattern: 2, code: 'return []'),
            HikerHomeModule(name: '动态二', pattern: 2, code: 'return []'),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: ruleStore,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
            moduleEvaluator: (_, module) async {
              if (module.name == '动态一') await first.future;
              if (module.name == '动态二') await second.future;
              return [
                HikerItem(
                  raw: {
                    'title': module.name,
                    'col_type': 'text_1',
                  },
                ),
              ];
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('hiker-home-module-batch-loading')),
      findsOneWidget,
    );
    expect(find.text('静态模块'), findsNothing);

    first.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('动态一'), findsNothing);
    expect(find.text('静态模块'), findsNothing);
    expect(
      find.byKey(const ValueKey('hiker-home-module-batch-loading')),
      findsOneWidget,
    );

    second.complete();
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey('hiker-home-module-batch-loading')),
      findsNothing,
    );
    expect(find.text('静态模块'), findsOneWidget);
    expect(find.text('动态一'), findsOneWidget);
    expect(find.text('动态二'), findsOneWidget);
  });

  testWidgets('首页动态模块的网络失败静默跳过而非显示错误卡片', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/error_rules')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    final theme =
        HikerHomeTheme.empty(
          id: 'network_error',
          name: '网络失败主题',
        ).copyWith(
          modules: const [
            HikerHomeModule(name: '静态卡片', title: '静态卡片', type: 'text_1'),
            HikerHomeModule(name: '网络错误', pattern: 2, code: 'network()'),
            HikerHomeModule(name: '语法错误', pattern: 2, code: 'broken()'),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: ruleStore,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
            moduleEvaluator: (_, module) {
              if (module.name == '网络错误') {
                throw StateError(
                  'Bad state: DioException [connection error]: '
                  'Connection closed before full header was received',
                );
              }
              throw StateError('ReferenceError: broken is not defined');
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('静态卡片'), findsOneWidget);
    expect(find.text('出错[网络错误]'), findsNothing);
    expect(find.text('出错[语法错误]'), findsOneWidget);
  });

  testWidgets('首页静态按钮的带网络副作用点击链接不阻塞首帧解析', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/defer_rules')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    final runtime = _CountingRuntime(ruleStore);
    final theme =
        HikerHomeTheme.empty(
          id: 'defer_url',
          name: '延迟链接主题',
        ).copyWith(
          modules: const [
            HikerHomeModule(
              name: '切换搜索引擎',
              title: '搜索引擎',
              type: 'icon_small_4',
              url:
                  "@js:let script=fetch('http://example.test/action.js');"
                  "eval(script)",
            ),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: ruleStore,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
            runtime: runtime,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('搜索引擎'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-home-module-batch-loading')),
      findsNothing,
    );
    expect(runtime.executions, 0);
  });

  testWidgets('动态 pattern=2 模块由共享执行器异步渲染', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/rules_data')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    final theme =
        HikerHomeTheme.empty(
          id: 'dynamic',
          name: '动态主题',
        ).copyWith(
          modules: const [
            HikerHomeModule(name: '动态', pattern: 2, code: 'return []'),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 400,
            child: HikerHomeRenderer(
              theme: theme,
              ruleStore: ruleStore,
              activityStore: activity,
              onOpenItem: (_) async {},
              onOpenUrl: (_) async {},
              moduleEvaluator: (_, module) async => [
                const HikerItem(
                  raw: {
                    'title': '异步模块结果',
                    'url': 'hiker://home',
                    'col_type': 'text_1',
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('异步模块结果'), findsOneWidget);
  });

  testWidgets('快捷语法 Switch/Tab 沿用 883 的启停与分组折叠语义', (tester) async {
    final ruleStore = (await tester.runAsync(
      () => HikerRuleStore.open(root: Directory('${temp.path}/rules_data')),
    ))!;
    final activity = (await tester.runAsync(
      HikerContentActivityStore.open,
    ))!;
    HikerHomeTheme? changed;
    final theme =
        HikerHomeTheme.empty(
          id: 'grammar',
          name: '快捷语法',
        ).copyWith(
          modules: const [
            HikerHomeModule(name: '书签一', title: '书签一', type: 'text_1'),
            HikerHomeModule(
              name: '切换开关',
              title: '切换开关',
              pattern: 1,
              url: '<Switch>@[0,0]',
              type: 'text_3',
            ),
            HikerHomeModule(
              name: '常用组',
              pattern: 3,
              mark: 'A',
              children: [
                HikerHomeModule(name: '组内', title: '组内', type: 'text_1'),
              ],
            ),
            HikerHomeModule(
              name: '折叠开关',
              title: '<Tab>@["展开","折叠"]',
              pattern: 1,
              url: "<Tab>@['常用组','A']",
              type: 'text_3',
            ),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: ruleStore,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
            onThemeChanged: (value) async => changed = value,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('展开'), findsOneWidget);
    await tester.tap(find.text('切换开关'));
    await tester.pump();
    expect(changed!.modules.first.status, isFalse);

    changed = null;
    await tester.tap(find.text('展开'));
    await tester.pump();
    final group = changed!.modules.where((item) => item.name == '常用组').single;
    expect(group.foldStatus, isFalse);
  });

  testWidgets('主题管理与编辑页跟随亮暗主题并保留底部安全距离', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(HikerWorkspaceStore.open))!;
    final custom =
        HikerHomeTheme.empty(
          id: 'theme_style',
          name: '蓝莓轻简主题',
          orderIndex: 1,
        ).copyWith(
          modules: const [
            HikerHomeModule(
              name: '首页海报',
              type: 'pic_1_card',
              status: true,
            ),
            HikerHomeModule(
              name: '搜索框',
              type: 'icon_1_search',
              url: 'hiker://search',
            ),
          ],
        );
    await tester.runAsync(() => store.upsertTheme(custom));

    final light = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    );
    final dark = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      ),
    );
    const safeMedia = MediaQueryData(
      size: Size(390, 844),
      padding: EdgeInsets.only(bottom: 34),
      viewPadding: EdgeInsets.only(bottom: 34),
    );

    Widget buildManager(ThemeData theme) => MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: safeMedia,
        child: HikerHomeThemeManagerPage(
          store: store,
          activeThemeId: HikerHomeTheme.defaultThemeId,
        ),
      ),
    );

    await tester.pumpWidget(buildManager(light));
    await tester.pumpAndSettle();
    expect(find.text('正在使用'), findsOneWidget);
    expect(find.text('蓝莓轻简主题'), findsOneWidget);
    expect(tester.takeException(), isNull);

    BoxDecoration currentDecoration(ThemeData theme) {
      final box = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('hiker-theme-current-card-surface')),
      );
      return box.decoration as BoxDecoration;
    }

    final managerFinder = find.byKey(
      const PageStorageKey('hiker-home-theme-manager'),
    );
    final managerList = tester.widget<ListView>(managerFinder);
    expect(tester.getSize(managerFinder).width, 390);
    expect(
      (managerList.padding! as EdgeInsets).bottom,
      HikerPageInsets.resolve(mainBarInset: 0, systemBottom: 34),
    );
    expect(
      currentDecoration(light).color,
      light.colorScheme.surfaceContainerLow,
    );
    expect(currentDecoration(light).borderRadius, Style.mdRadius);
    final lightLibrary = tester.widget<Material>(
      find.byKey(const ValueKey('hiker-theme-library-surface-theme_style')),
    );
    expect(
      lightLibrary.color,
      light.colorScheme.surfaceContainerLow,
    );
    expect(
      (lightLibrary.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );

    await tester.pumpWidget(buildManager(dark));
    await tester.pumpAndSettle();
    expect(currentDecoration(dark).color, dark.colorScheme.surfaceContainerLow);
    expect(currentDecoration(dark).borderRadius, Style.mdRadius);
    expect(
      currentDecoration(dark).color,
      isNot(light.colorScheme.surfaceContainerLow),
    );
    expect(
      tester
          .widget<Material>(
            find.byKey(
              const ValueKey('hiker-theme-library-surface-theme_style'),
            ),
          )
          .color,
      dark.colorScheme.surfaceContainerLow,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: dark,
        home: MediaQuery(
          data: safeMedia,
          child: HikerHomeThemeEditPage(theme: store.activeTheme),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('页面内容'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-theme-editor-live-preview')),
      findsOneWidget,
    );
    final editPreviewCard = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('hiker-theme-editor-preview-card')),
    );
    expect(
      (editPreviewCard.decoration as BoxDecoration).borderRadius,
      Style.mdRadius,
    );
    expect(tester.takeException(), isNull);

    final moduleFinder = find.byKey(
      const PageStorageKey('hiker-home-theme-modules'),
    );
    final moduleList = tester.widget<ReorderableListView>(moduleFinder);
    expect(tester.getSize(moduleFinder).width, 390);
    expect(
      moduleList.padding!.bottom,
      HikerPageInsets.resolve(
        mainBarInset: 0,
        systemBottom: 34,
        fixedBarHeight: 68,
      ),
    );
    final bottomBar = find.byKey(
      const ValueKey('hiker-theme-editor-bottom-bar'),
    );
    final safeArea = tester.widget<SafeArea>(
      find.descendant(of: bottomBar, matching: find.byType(SafeArea)),
    );
    expect(safeArea.top, isFalse);
    expect(safeArea.bottom, isTrue);
    final addButton = tester.getRect(
      find.byKey(const ValueKey('hiker-theme-add-element')),
    );
    expect(addButton.bottom, lessThanOrEqualTo(844 - 34));

    await tester.tap(find.text('全局设置'));
    await tester.pumpAndSettle();
    final settingsFinder = find.byKey(
      const PageStorageKey('hiker-home-theme-settings'),
    );
    final settingsList = tester.widget<ListView>(settingsFinder);
    expect(tester.getSize(settingsFinder).width, 390);
    expect(
      (settingsList.padding! as EdgeInsets).bottom,
      HikerPageInsets.resolve(mainBarInset: 0, systemBottom: 34),
    );
    expect(bottomBar, findsNothing);
  });

  testWidgets('书签组使用标签图标并在全宽单行中横向展示全部子元素', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme =
        HikerHomeTheme.empty(
          id: 'group_layout',
          name: '标签组布局',
        ).copyWith(
          modules: [
            HikerHomeModule(
              name: '全部分组',
              pattern: 3,
              children: [
                for (var index = 1; index <= 8; index++)
                  HikerHomeModule(name: '子项$index', type: 'text_1'),
              ],
            ),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(home: HikerHomeThemeEditPage(theme: theme)),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sell_outlined), findsWidgets);
    expect(find.byIcon(Icons.folder_outlined), findsNothing);
    expect(find.text('+5'), findsNothing);
    final scroller = find.byKey(
      const ValueKey('hiker-theme-group-scroll-0'),
    );
    final list = tester.widget<ListView>(scroller);
    final delegate = list.childrenDelegate as SliverChildBuilderDelegate;
    // ListView.separated 会同时创建 8 个子元素和 7 个分隔项。
    expect(delegate.estimatedChildCount, 15);
    final listRect = tester.getRect(scroller);
    final addChip = find.byTooltip('在组内添加元素');
    final addRect = tester.getRect(addChip);
    expect((addRect.left - listRect.left).abs(), lessThan(0.5));
    expect(addRect.bottom, lessThan(listRect.top));

    await tester.drag(scroller, const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('子项8'), findsOneWidget);
    expect(find.text('管理'), findsOneWidget);
  });
}

class _CountingRuntime extends HikerRuntimeService {
  _CountingRuntime(super.store);

  int executions = 0;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    executions++;
    return const HikerExecutionResult();
  }
}

Future<void> _pickAddElement(WidgetTester tester, String label) async {
  await tester.tap(
    find.byKey(const ValueKey('hiker-theme-add-element')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}
