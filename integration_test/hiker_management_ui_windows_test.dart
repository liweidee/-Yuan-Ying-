import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_code_editor_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_dev_assistant_sheet.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late _TestEnv env;

  setUpAll(() async {
    env = await _TestEnv.create();
  });

  setUp(() async {
    await env.reset();
  });

  tearDownAll(() => env.dispose());

  testWidgets('Windows 小程序顶部更多、分组、排序、批量和链接导入', (tester) async {
    final server = await _startTestServer();
    addTearDown(() async {
      await server.close(force: true);
    });

    await env.store.writeRules([
      _rule('规则甲', group: '分组A'),
      _rule('规则乙', group: '分组A'),
      _rule('规则丙'),
    ]);
    await _pumpHikerPage(tester);

    await tester.longPress(
      find.widgetWithText(FilterChip, '分组A'),
    );
    await tester.pumpAndSettle();
    expect(find.text('分组管理'), findsOneWidget);
    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();

    await _openMoreAction(tester, '分组管理');
    expect(find.text('分组管理'), findsWidgets);
    expect(find.text('新建'), findsNothing);

    var tile = find.byKey(const ValueKey('hiker-group-分组A'));
    await tester.tap(
      find.descendant(of: tile, matching: find.byType(PopupMenuButton<String>)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '内容组',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(env.store.groups, contains('内容组'));

    tile = find.byKey(const ValueKey('hiker-group-内容组'));
    await tester.tap(
      find.descendant(of: tile, matching: find.byType(PopupMenuButton<String>)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除分组').last);
    await tester.pumpAndSettle();
    expect(env.store.groups, isNot(contains('内容组')));
    expect(env.store.rule('规则甲')?.group, isEmpty);
    expect(env.store.rule('规则乙')?.group, isEmpty);
    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();

    await _openMoreAction(tester, '从链接导入');
    final importField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(
      importField,
      'http://${server.address.host}:${server.port}/rules.json',
    );
    await tester.tap(find.text('导入'));
    await _waitUntil(
      tester,
      () => env.store.rule('链接导入规则') != null,
    );
    expect(env.store.rule('链接导入规则'), isNotNull);

    await _openMoreAction(tester, '刷新规则库');
    await _openMoreAction(tester, '开发者手册');
    expect(find.text('MANUAL_ROUTE_MARKER'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();

    await _openMoreAction(tester, '调整当前列表顺序');
    final handles = find.byIcon(Icons.drag_handle);
    expect(handles, findsAtLeastNWidgets(3));
    final before = List<String>.of(env.store.ruleOrder);
    await tester.drag(handles.first, const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(env.store.ruleOrder, isNot(equals(before)));
    await tester.tap(find.text('完成').first);
    await tester.pumpAndSettle();

    await _openMoreAction(tester, '批量管理当前列表');
    await tester.tap(find.text('规则乙'));
    await tester.pump();
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(env.store.ruleOrder.first, '规则乙');

    await _openMoreAction(tester, '批量管理当前列表');
    await tester.tap(find.text('规则乙'));
    await tester.pump();
    await tester.tap(find.text('置底'));
    await tester.pumpAndSettle();
    expect(
      env.store.ruleOrder.indexOf('规则乙'),
      greaterThan(env.store.ruleOrder.indexOf('规则甲')),
    );

    await _openMoreAction(tester, '批量管理当前列表');
    await tester.tap(find.text('规则乙'));
    await tester.pump();
    await tester.tap(find.text('移动分组'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '批量组',
    );
    await tester.tap(find.text('移动'));
    await tester.pumpAndSettle();
    expect(env.store.rule('规则乙')?.group, '批量组');
    final batchTargetChip = find.widgetWithText(FilterChip, '批量组');
    expect(batchTargetChip, findsOneWidget);
    expect(tester.widget<FilterChip>(batchTargetChip).selected, isTrue);
    await tester.tap(find.widgetWithText(FilterChip, '全部'));
    await tester.pumpAndSettle();

    final cacheFile = File(
      '${env.store.paths.dataFor('规则乙').path}${Platform.pathSeparator}cache.txt',
    );
    await cacheFile.parent.create(recursive: true);
    await cacheFile.writeAsString('cache', flush: true);
    await _openMoreAction(tester, '批量管理当前列表');
    await tester.tap(find.text('规则乙'));
    await tester.pump();
    await tester.tap(find.text('清理缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理').last);
    await tester.pumpAndSettle();
    expect(cacheFile.existsSync(), isFalse);

    await _openMoreAction(tester, '批量管理当前列表');
    await tester.tap(find.text('规则甲'));
    await tester.pump();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(env.store.rule('规则甲'), isNull);
    expect(env.store.groups, isNot(contains('分组A')));
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('Windows 小程序长按菜单及全部常用子功能', (tester) async {
    await env.store.writeRules([
      _rule('规则甲', group: '分组A'),
      _rule('规则乙', group: '分组A'),
      _rule('规则丙'),
    ]);
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '规则乙', '收藏');
    expect(env.store.isFavorite('规则乙'), isTrue);
    await _pumpHikerPage(tester);
    await _openRuleAction(tester, '规则乙', '取消收藏');
    expect(env.store.isFavorite('规则乙'), isFalse);
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '规则乙', '移到分组顶部');
    expect(env.store.ruleOrder.first, '规则乙');
    await _pumpHikerPage(tester);
    await _openRuleAction(tester, '规则乙', '移到分组底部');
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '规则乙', '重命名');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '乙已改',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(env.store.rule('乙已改'), isNotNull);
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '乙已改', '移动到分组');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '长按组',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(env.store.rule('乙已改')?.group, '长按组');
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '乙已改', '分享此小程序：复制口令');
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    expect(clipboard?.text, contains('乙已改'));
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '乙已改', '规则信息');
    expect(find.text('依赖文件'), findsOneWidget);
    expect(find.text('规则包目录'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '乙已改', '上传云口令');
    expect(find.text('云剪贴板2'), findsOneWidget);
    expect(find.text('云剪贴板6'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '乙已改', '编辑规则');
    expect(find.text('EDIT_ROUTE_MARKER'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    await _pumpHikerPage(tester);

    final cacheFile = File(
      '${env.store.paths.dataFor('乙已改').path}${Platform.pathSeparator}long-cache.txt',
    );
    await cacheFile.parent.create(recursive: true);
    await cacheFile.writeAsString('cache', flush: true);
    await _openRuleAction(tester, '乙已改', '清理运行数据缓存');
    expect(cacheFile.existsSync(), isFalse);
    await _pumpHikerPage(tester);

    await tester.longPress(find.text('乙已改').first);
    await tester.pumpAndSettle();
    expect(find.text('导出小程序包'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    await _pumpHikerPage(tester);

    await _openRuleAction(tester, '规则丙', '删除规则及依赖文件');
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(env.store.rule('规则丙'), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('Windows 编辑器、开发助手和更多菜单完整交互', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final server = await _startTestServer();
    addTearDown(() async {
      await server.close(force: true);
    });
    await env.store.writeRules([_rule('分组占位规则', group: '已有组')]);
    Map<String, dynamic>? contentArguments;

    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerRuleEditPage(
          qjsPluginStateProvider: () => QjsPluginState.ready,
        ),
        builder: FlutterSmartDialog.init(),
        getPages: [
          GetPage(
            name: AppPages.hikerContent,
            page: () {
              contentArguments = Get.arguments as Map<String, dynamic>?;
              return const Scaffold(body: Text('CONTENT_ROUTE_MARKER'));
            },
          ),
          GetPage(
            name: AppPages.hikerDeveloperManual,
            page: () => const Scaffold(body: Text('MANUAL_ROUTE_MARKER')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '功能审计');

    await tester.tap(find.byTooltip('选择已有分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已有组'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('选择图标颜色'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('#E53935'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('插入页面标记').first);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any(
            (field) =>
                field.controller?.text.startsWith('hiker://empty##') == true,
          ),
      isTrue,
    );

    await tester.tap(find.text('+ 1'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('跳转'));
    await tester.pumpAndSettle();
    expect(find.text('其它规则'), findsOneWidget);
    await tester.tap(find.text('解析规则').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('子页面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('二级'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.textContaining('detail ·'), findsNothing);
    await tester.tap(find.text('自定义页面'));
    await tester.pumpAndSettle();
    final pageFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(pageFields.at(0), '正文');
    await tester.enterText(pageFields.at(1), 'content');
    await tester.enterText(pageFields.at(4), 'js:setResult([]);');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('正文'), findsOneWidget);
    await tester.tap(find.byTooltip('删除子页面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    await _openEditorMoreAction(tester, '批量替换文本');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '功能',
    );
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '自动',
    );
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();

    await _openEditorMoreAction(tester, '测试首页');
    expect(find.text('CONTENT_ROUTE_MARKER'), findsOneWidget);
    expect(contentArguments?['openSearch'], isFalse);
    Get.back();
    await tester.pumpAndSettle();

    await _openEditorMoreAction(tester, '测试搜索');
    expect(find.text('CONTENT_ROUTE_MARKER'), findsOneWidget);
    expect(contentArguments?['openSearch'], isTrue);
    Get.back();
    await tester.pumpAndSettle();

    await _openEditorMoreAction(tester, '开发者手册');
    expect(find.text('MANUAL_ROUTE_MARKER'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();

    await tester.tap(find.text('模板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('代码块示例'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('追加开发者签名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '审计作者',
    );
    await tester.tap(find.text('保存并追加'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('全屏编辑代码').first);
    await tester.pumpAndSettle();
    expect(find.byType(HikerCodeEditorDialog), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    final codeField = find.descendant(
      of: find.byType(HikerCodeEditorDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(codeField, 'js:setResult([]);');
    await tester.tap(find.byTooltip('应用代码'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('助手'));
    await tester.pumpAndSettle();
    final assistant = find.byType(HikerDevAssistantSheet);
    final assistantAppBar = tester.widget<AppBar>(
      find.descendant(of: assistant, matching: find.byType(AppBar)),
    );
    expect(assistantAppBar.titleTextStyle?.color, const Color(0xFFF2F2F2));
    expect(assistantAppBar.surfaceTintColor, Colors.transparent);
    final assistantFields = find.descendant(
      of: assistant,
      matching: find.byType(TextField),
    );
    await tester.enterText(
      assistantFields.at(1),
      'http://${server.address.host}:${server.port}/source',
    );
    await tester.tap(
      find.descendant(of: assistant, matching: find.text('获取源码')),
    );
    await _waitUntil(
      tester,
      () => tester
          .widget<TextField>(
            find.byKey(const ValueKey('hiker-dev-source')),
          )
          .controller!
          .text
          .contains('第一集'),
    );

    await tester.enterText(assistantFields.at(2), 'body&&ul&&li');
    await tester.tap(
      find.descendant(of: assistant, matching: find.text('执行规则')).first,
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('hiker-dev-source')),
          )
          .controller!
          .text,
      contains('第二集'),
    );

    await tester.enterText(assistantFields.at(4), 'play');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byTooltip('上一个'));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('0/0'), findsOneWidget);

    await tester.enterText(assistantFields.at(3), 'li&&a&&href');
    await tester.tap(
      find.descendant(of: assistant, matching: find.text('执行规则')).last,
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('hiker-dev-source')),
          )
          .controller!
          .text,
      contains('/play/1'),
    );

    await tester.tap(find.byTooltip('复制网址'));
    final copiedSource = await Clipboard.getData(Clipboard.kTextPlain);
    expect(copiedSource?.text, contains('/source'));

    await tester.tap(find.byTooltip('使用说明'));
    await tester.pumpAndSettle();
    expect(find.text('开发助手使用说明'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();
    expect(env.store.rule('示例代码小程序'), isNotNull);
    expect(env.store.rule('示例代码小程序')?.author, contains('审计作者'));
  }, timeout: const Timeout(Duration(minutes: 8)));
}

HikerRule _rule(String title, {String group = ''}) {
  return HikerRule(
    raw: {
      'title': title,
      'group': group,
      'author': '管理测试',
      'version': 1,
      'url': 'hiker://empty',
      'find_rule': 'js:setResult([])',
    },
  );
}

Future<void> _pumpHikerPage(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (Get.isRegistered<HikerController>()) {
    Get.delete<HikerController>(force: true);
  }
  await tester.pumpWidget(
    GetMaterialApp(
      home: HikerPage(
        key: UniqueKey(),
        qjsPluginStateProvider: () => QjsPluginState.ready,
      ),
      builder: FlutterSmartDialog.init(),
      getPages: [
        GetPage(
          name: AppPages.hikerDeveloperManual,
          page: () => const Scaffold(body: Text('MANUAL_ROUTE_MARKER')),
        ),
        GetPage(
          name: AppPages.hikerRuleEdit,
          page: () => const Scaffold(body: Text('EDIT_ROUTE_MARKER')),
        ),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openMoreAction(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('更多'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(action));
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

Future<void> _openEditorMoreAction(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('更多'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(action));
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

Future<void> _openRuleAction(
  WidgetTester tester,
  String title,
  String action,
) async {
  final tile = find.byKey(ValueKey('hiker-rule-$title'));
  await tester.longPress(tile);
  await tester.pumpAndSettle();
  expect(find.text('编辑规则'), findsOneWidget, reason: '长按 $title 未打开规则菜单');
  final actionFinder = find.text(action);
  if (actionFinder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      actionFinder,
      120,
      scrollable: find.byType(Scrollable).last,
    );
  } else {
    await tester.ensureVisible(actionFinder);
  }
  await tester.tap(actionFinder);
  await tester.pumpAndSettle();
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  int attempts = 120,
}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: '等待 Windows 交互结果超时');
}

Future<HttpServer> _startTestServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    request.response.headers.contentType = ContentType.json;
    if (request.uri.path == '/rules.json') {
      request.response.write(
        jsonEncode([
          {
            'title': '链接导入规则',
            'url': 'hiker://empty',
            'find_rule': 'js:setResult([])',
          },
        ]),
      );
    } else if (request.uri.path == '/source') {
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<html><body><ul class="list">'
        '<li><a href="/play/1">第一集</a></li>'
        '<li><a href="/play/2">第二集</a></li>'
        '</ul></body></html>',
      );
    } else {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  });
  return server;
}

class _TestEnv {
  _TestEnv(this.temp, this.store);

  final Directory temp;
  final HikerRuleStore store;

  static Future<_TestEnv> create() async {
    final temp = await Directory.systemTemp.createTemp(
      'yuanying_hiker_management_',
    );
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
    return _TestEnv(temp, store);
  }

  Future<void> reset() async {
    await Future.wait([
      store.rulesBox.clear(),
      store.groupsBox.clear(),
      store.historyBox.clear(),
      store.favoritesBox.clear(),
      store.ticketsBox.clear(),
      store.subscriptionsBox.clear(),
      store.settingsBox.clear(),
    ]);
    for (final directory in [
      store.paths.rules,
      store.paths.libs,
      store.paths.data,
      store.paths.data2,
      store.paths.cache,
      store.paths.imports,
      store.paths.exports,
      store.paths.temp,
    ]) {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    }
    await store.paths.ensureReady();
  }

  Future<void> dispose() async {
    await SmartDialog.dismiss();
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  }
}
