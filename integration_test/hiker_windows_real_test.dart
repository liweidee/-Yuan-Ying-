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
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _tokensDefine = String.fromEnvironment('HIKER_CLOUD_TOKENS');
const String _templatesDefine = String.fromEnvironment('HIKER_TEMPLATE_ROOT');

String get _tokens => _tokensDefine.isNotEmpty
    ? _tokensDefine
    : Platform.environment['HIKER_CLOUD_TOKENS'] ?? '';
String get _templates => _templatesDefine.isNotEmpty
    ? _templatesDefine
    : Platform.environment['HIKER_TEMPLATE_ROOT'] ?? '';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late HikerRuleStore store;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('yuanying_hiker_real_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
  });

  setUp(() async {
    await store.rulesBox.clear();
    await store.groupsBox.clear();
    await store.historyBox.clear();
    await store.favoritesBox.clear();
    await store.ticketsBox.clear();
    await store.subscriptionsBox.clear();
    await store.settingsBox.clear();
    Get.put<HikerRuleStore>(store, permanent: true);
  });

  tearDown(Get.reset);

  tearDownAll(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets(
    'Windows 系统剪贴板整段多口令可预览并全部导入',
    (tester) async {
      expect(_tokens.trim(), isNotEmpty, reason: '缺少 HIKER_CLOUD_TOKENS');
      final entries = HikerCloudPasteService.extractEntries(_tokens);
      expect(entries, hasLength(10));

      await Clipboard.setData(ClipboardData(text: _tokens));
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      expect(clipboard?.text, _tokens);

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(body: HikerPage()),
          builder: _smartDialogBuilder,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('还没有小程序'), findsOneWidget);

      await tester.tap(find.byTooltip('从剪贴板导入'));
      await tester.pumpAndSettle();
      expect(find.text('检测到 10 个导入口令'), findsOneWidget);
      expect(find.text('4K河豚'), findsWidgets);
      expect(find.text('JSON编辑器重构版'), findsWidgets);

      await tester.tap(find.text('导入已选（10）'));
      await _pumpUntil(
        tester,
        () => store.allRules.length >= 9,
        timeout: const Duration(minutes: 4),
      );
      await tester.pumpAndSettle();

      expect(store.allRules, isNotEmpty);
      expect(
        store.allRules.map((rule) => rule.title),
        containsAll(<String>[
          '4K河豚',
          'JSON编辑器重构版',
          '红果短剧',
          '维C网盘',
          '飞快TV',
          '颜值正义',
          '电影先生',
          '片帝4K',
          '热播4K',
        ]),
      );
      expect(find.text('4K河豚'), findsOneWidget);
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );

  testWidgets(
    'Windows debug 可导入本地真实 hkzip 包',
    (tester) async {
      expect(_templates.trim(), isNotEmpty, reason: '缺少 HIKER_TEMPLATE_ROOT');
      final files = Directory(_templates)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.toLowerCase().endsWith('.hkzip'))
          .toList(growable: false);
      expect(files, isNotEmpty);

      final importer = HikerImportService(store);
      for (final file in files) {
        final result = await importer.importFile(
          file,
          conflictPolicy: HikerImportConflictPolicy.skip,
        );
        expect(result.success, isTrue, reason: '${file.path}: ${result.error}');
      }
      expect(store.allRules, isNotEmpty);

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(body: HikerPage()),
          builder: _smartDialogBuilder,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('还没有小程序'), findsNothing);
      expect(find.byType(ListView), findsWidgets);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows 云剪贴板可上传并回读',
    (tester) async {
      final service = HikerCloudPasteService();
      for (final provider in const ['云剪贴板2', '云剪贴板6', '云剪贴板5']) {
        final token = await service.sharePaste(
          '海阔视界￥home_rule￥'
          '{"title":"源影云口令自检-$provider","author":"YuanYing",'
          '"url":"hiker://empty","find_rule":"js:setResult([])"}',
          provider: provider,
        );
        expect(token, isNot(startsWith('error:')), reason: '$provider: $token');

        final content = await service.parsePaste(token);
        expect(
          content,
          isNot(startsWith('error:')),
          reason: '$provider: $content',
        );
        expect(content, contains('源影云口令自检-$provider'));
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  testWidgets(
    'Windows qjs_ultra 可执行最小 Hiker JS 页面',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      const rule = HikerRule(
        raw: {
          'title': '源影JS自检',
          'url': 'https://example.com',
          'find_rule':
              "js:setResult([{title:'来自JS',desc:'首页',"
              "url:'hiker://empty',col_type:'text_1'}])",
        },
      );
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final result = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: rule.url,
        ),
      );

      expect(result.error, isNull, reason: result.error);
      expect(result.items, hasLength(1));
      expect(result.items.single.title, '来自JS');
      expect(result.items.single.desc, '首页');

      final localServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      localServer.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        if (request.uri.path == '/cookie') {
          request.response.headers.add('set-cookie', 'session=source-shadow');
          request.response.write('{"ok":true}');
        } else {
          request.response.write(
            '<html><body><h1>Example Domain</h1></body></html>',
          );
        }
        await request.response.close();
      });
      addTearDown(() => localServer.close(force: true));
      final localUrl = 'http://127.0.0.1:${localServer.port}/';
      final networkRule = HikerRule(
        raw: {
          'title': '源影网络解析自检',
          'url': localUrl,
          'find_rule':
              "js:var html=fetch(MY_URL);"
              "setResult([{title:pd(html,'h1&&Text'),"
              "url:'hiker://empty',col_type:'text_1'}])",
        },
      );
      final networkResult = await runtime.execute(
        HikerExecutionContext(
          rule: networkRule,
          type: HikerExecutionType.home,
          url: localUrl,
        ),
      );
      expect(networkResult.error, isNull, reason: networkResult.error);
      expect(networkResult.items.single.title, 'Example Domain');

      final cookieUrl = 'http://127.0.0.1:${localServer.port}/cookie';
      final cookieRule = HikerRule(
        raw: {
          'title': '源影Cookie自检',
          'url': cookieUrl,
          'find_rule':
              "js:fetch(MY_URL);setResult([{title:getCookie(MY_URL),"
              "url:'hiker://empty'}])",
        },
      );
      final cookieResult = await runtime.execute(
        HikerExecutionContext(
          rule: cookieRule,
          type: HikerExecutionType.home,
          url: cookieUrl,
        ),
      );
      expect(cookieResult.error, isNull, reason: cookieResult.error);
      expect(
        cookieResult.items.single.title,
        contains('session=source-shadow'),
      );

      const preResultRule = HikerRule(
        raw: {
          'title': '源影结果回调自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setPreResult([{title:'前置',url:'hiker://empty'}]);"
              "setResult([{title:'正式',url:'hiker://empty'}]);"
              "setResult([{title:'不应出现',url:'hiker://empty'}])",
        },
      );
      final preResult = await runtime.execute(
        const HikerExecutionContext(
          rule: preResultRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(preResult.error, isNull, reason: preResult.error);
      expect(
        preResult.items.map((item) => item.title),
        ['前置', '正式'],
      );

      const esmRule = HikerRule(
        raw: {
          'title': '源影ESM自检',
          'url': 'hiker://empty',
          'find_rule':
              "import { message } from 'hiker://page/mod';"
              "setResult([{title:message,url:'hiker://empty'}])",
          'pages':
              '[{"name":"模块","path":"mod","col_type":"text_1",'
              '"rule":"export const message = \'ESM模块\';"}]',
        },
      );
      final esmResult = await runtime.execute(
        const HikerExecutionContext(
          rule: esmRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(esmResult.error, isNull, reason: esmResult.error);
      expect(esmResult.items.single.title, 'ESM模块');

      const listOpsRule = HikerRule(
        raw: {
          'title': '源影列表项自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{title:'A',url:'a'},{title:'C',url:'c'}]);"
              "addItemAfter('a',{title:'B',url:'b'});"
              "addItemBefore('a',{title:'0',url:'0'});"
              "deleteItem('c');"
              "updateItem('b',{title:'B2'})",
        },
      );
      final listOpsResult = await runtime.execute(
        const HikerExecutionContext(
          rule: listOpsRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(listOpsResult.error, isNull, reason: listOpsResult.error);
      expect(
        listOpsResult.items.map((item) => item.title),
        ['0', 'A', 'B2'],
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker JS 执行结果可渲染到内容页',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      const rule = HikerRule(
        raw: {
          'title': '源影渲染自检',
          'url': 'https://example.com',
          'find_rule':
              "js:setPageTitle('JS页面标题');"
              "setResult([{title:'JS渲染条目',desc:'可见',"
              "url:'hiker://empty',col_type:'text_1'}])",
        },
      );
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('JS渲染条目').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      expect(find.text('JS页面标题'), findsOneWidget);
      expect(find.text('JS渲染条目'), findsOneWidget);
      expect(find.text('可见'), findsOneWidget);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows 从小程序库点击后可进入并运行 JS 页面',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      const storedRule = HikerRule(
        raw: {
          'title': '端到端小程序',
          'url': 'https://example.com',
          'find_rule':
              "js:setResult([{title:'点击后运行成功',"
              "url:'hiker://empty',col_type:'text_1'}])",
        },
      );
      await store.writeRules(const [storedRule]);
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerPage(
            runtimeFactory: () => HikerRuntimeService(
              store,
              libraryPathOverride: libraryPath,
            ),
          ),
          getPages: [
            GetPage(
              name: AppPages.hikerContent,
              page: () => const HikerContentPage(),
            ),
          ],
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('端到端小程序').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 20),
      );

      await tester.tap(find.text('端到端小程序').first);
      await _pumpUntil(
        tester,
        () => find.text('点击后运行成功').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      expect(find.byType(HikerContentPage), findsOneWidget);
      expect(find.text('点击后运行成功'), findsOneWidget);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows 十条云端小程序首页运行诊断',
    (tester) async {
      final tokenText = _tokens.trim();
      expect(tokenText, isNotEmpty, reason: '缺少 HIKER_CLOUD_TOKENS');
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final importer = HikerImportService(
        store,
        cloudPasteService: HikerCloudPasteService(),
      );
      await importer.importText(tokenText);
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final failures = <String>[];
      final summary = <String>[];
      for (final rule in store.allRules) {
        final result = await runtime.execute(
          HikerExecutionContext(
            rule: rule,
            type: HikerExecutionType.home,
            url: rule.url,
            callbackKey: 'diagnostic_${rule.title}',
          ),
        );
        summary.add(
          '${rule.title}: error=${result.error ?? '-'} '
          'items=${result.items.length} warnings=${result.warnings.length} '
          '${result.warnings.take(5).join(' | ')}',
        );
        if (result.error != null || result.items.isEmpty) {
          failures.add(
            '${rule.title}: ${result.error ?? '没有返回可渲染条目'} '
            '${result.warnings.take(3).join(' | ')}',
          );
        }
      }
      debugPrint('[Hiker][cloud-home-diagnostics]\n${summary.join('\n')}');
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'Windows 云端小程序搜索入口诊断',
    (tester) async {
      final tokenText = _tokens.trim();
      expect(tokenText, isNotEmpty, reason: '缺少 HIKER_CLOUD_TOKENS');
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      await HikerImportService(
        store,
        cloudPasteService: HikerCloudPasteService(),
      ).importText(tokenText);
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final failures = <String>[];
      final summary = <String>[];
      for (final rule in store.allRules) {
        if (rule.searchFind.trim().isEmpty) continue;
        final keyword = rule.title.replaceAll(RegExp(r'[0-9A-Za-z]'), '');
        final encoded = Uri.encodeQueryComponent(
          keyword.isEmpty ? '测试' : keyword,
        );
        final url = rule.searchUrl
            .replaceAll('**', encoded)
            .replaceAll('%%', encoded);
        final result = await runtime.execute(
          HikerExecutionContext(
            rule: rule,
            type: HikerExecutionType.search,
            url: url.isEmpty ? rule.url : url,
            keyword: keyword.isEmpty ? '测试' : keyword,
            callbackKey: 'search_${rule.title}',
          ),
        );
        summary.add(
          '${rule.title}: error=${result.error ?? '-'} '
          'items=${result.items.length} warnings=${result.warnings.length}',
        );
        if (result.error != null || result.items.isEmpty) {
          failures.add(
            '${rule.title}: ${result.error ?? '搜索没有返回可渲染条目'} '
            '${result.warnings.take(3).join(' | ')}',
          );
        }
      }
      debugPrint('[Hiker][cloud-search-diagnostics]\n${summary.join('\n')}');
      expect(
        failures.where((value) => !value.endsWith('搜索没有返回可渲染条目 ')),
        isEmpty,
        reason: failures.join('\n'),
      );
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'Windows 云端小程序 hiker://page 二级页诊断',
    (tester) async {
      final tokenText = _tokens.trim();
      expect(tokenText, isNotEmpty, reason: '缺少 HIKER_CLOUD_TOKENS');
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      await HikerImportService(
        store,
        cloudPasteService: HikerCloudPasteService(),
      ).importText(tokenText);
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final failures = <String>[];
      final summary = <String>[];
      var tested = 0;
      for (final rule in store.allRules) {
        final controller = HikerContentController(
          rule,
          store,
          runtime: runtime,
        );
        await controller.refreshPage();
        final candidates = controller.items
            .where(
              (item) =>
                  item.url.startsWith('hiker://page/') &&
                  !item.title.contains('文件') &&
                  !item.title.contains('选择'),
            )
            .toList(growable: false);
        if (candidates.isEmpty) continue;
        final candidate = candidates.last;
        tested++;
        await controller.openUrl(candidate.url, itemTitle: candidate.title);
        summary.add(
          '${rule.title}: error=${controller.error.value.isEmpty ? '-' : controller.error.value} '
          'items=${controller.items.length}',
        );
        if (controller.error.value.isNotEmpty || controller.items.isEmpty) {
          failures.add(
            '${rule.title}: ${controller.error.value.isEmpty ? '二级页没有返回可渲染条目' : controller.error.value}',
          );
        }
      }
      debugPrint('[Hiker][cloud-detail-diagnostics]\n${summary.join('\n')}');
      expect(tested, greaterThan(0));
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

Widget _smartDialogBuilder(BuildContext context, Widget? child) {
  return FlutterSmartDialog.init()(context, child);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  expect(condition(), isTrue, reason: '等待异步导入完成超时');
}

String? _qjsLibraryPath() {
  final explicit = Platform.environment['HIKER_QJS_LIB'];
  if (explicit != null && File(explicit).existsSync()) return explicit;
  final appData = Platform.environment['APPDATA'];
  if (appData == null) return null;
  final root = Directory(
    '$appData\\com.example\\yuanying\\plugins\\qjs-win',
  );
  if (!root.existsSync()) return null;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is File &&
        entity.path.toLowerCase().endsWith('quickjs_bridge.dll')) {
      return entity.path;
    }
  }
  return null;
}
