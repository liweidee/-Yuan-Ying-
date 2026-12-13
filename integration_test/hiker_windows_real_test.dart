import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_directory_share_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/webview/views/webview_page.dart';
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
      expect(find.text(entries.first.displayTitle), findsWidgets);
      expect(find.text(entries[1].displayTitle), findsWidgets);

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
      expect(
        find.text(store.allRules.first.displayTitle),
        findsOneWidget,
        reason: '导入完成后，规则库首项应渲染到小程序列表',
      );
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
        } else if (request.uri.path == '/cache.js') {
          request.response.headers.contentType = ContentType(
            'application',
            'javascript',
            charset: 'utf-8',
          );
          request.response.write(
            "module.exports = {value: '缓存模块成功'};",
          );
        } else if (request.uri.path == '/image.png') {
          request.response.headers.contentType = ContentType('image', 'png');
          request.response.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
        } else if (request.uri.path == '/stream.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write('#EXTM3U\n#EXT-X-ENDLIST\n');
        } else {
          request.response.write(
            '<html><head><title>网页规则标题</title></head>'
            '<body><h1>Example Domain</h1></body></html>',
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

      final webCodeRule = HikerRule(
        raw: {
          'title': '源影WebView取码自检',
          'url': localUrl,
          'find_rule':
              "js:var html=fetchCodeByWebView(MY_URL);"
              "setResult([{title:pd(html,'h1&&Text'),url:'hiker://empty'}])",
        },
      );
      final webCodeResult = await runtime.execute(
        HikerExecutionContext(
          rule: webCodeRule,
          type: HikerExecutionType.home,
          url: localUrl,
        ),
      );
      expect(webCodeResult.error, isNull, reason: webCodeResult.error);
      expect(webCodeResult.items.single.title, 'Example Domain');

      final webRuleResult = await runtime.execute(
        HikerExecutionContext(
          rule: HikerRule(
            raw: {
              'title': '源影WebView执行规则自检',
              'url': localUrl,
              'find_rule':
                  "js:var title=executeWebRule(MY_URL,'return document.title');"
                  "setResult([{title:title,url:'hiker://empty'}])",
            },
          ),
          type: HikerExecutionType.home,
          url: localUrl,
        ),
      );
      expect(webRuleResult.error, isNull, reason: webRuleResult.error);
      expect(webRuleResult.items.single.title, '网页规则标题');

      final imageRule = HikerRule(
        raw: {
          'title': '源影图片保存自检',
          'url': 'http://127.0.0.1:${localServer.port}/image.png',
          'find_rule':
              "js:var file=saveImage(MY_URL);"
              "setResult([{title:file,url:'hiker://empty'}])",
        },
      );
      final imageResult = await runtime.execute(
        HikerExecutionContext(
          rule: imageRule,
          type: HikerExecutionType.home,
          url: imageRule.url,
        ),
      );
      expect(imageResult.error, isNull, reason: imageResult.error);
      final savedImage = File(imageResult.items.single.title);
      expect(savedImage.existsSync(), isTrue);
      expect(savedImage.lengthSync(), greaterThan(0));

      const qrRule = HikerRule(
        raw: {
          'title': '源影二维码文件自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var file=createQRCodeToFile('https://example.com/miniapp');"
              "setResult([{title:file,url:'hiker://empty'}])",
        },
      );
      final qrResult = await runtime.execute(
        const HikerExecutionContext(
          rule: qrRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(qrResult.error, isNull, reason: qrResult.error);
      final qrValue = qrResult.items.single.title;
      expect(qrValue, startsWith('file://'));
      final qrFile = File.fromUri(Uri.parse(qrValue));
      expect(qrFile.existsSync(), isTrue);
      expect(qrFile.lengthSync(), greaterThan(8));
      expect(
        qrFile.readAsBytesSync().take(8),
        orderedEquals(const [137, 80, 78, 71, 13, 10, 26, 10]),
      );

      const privateRule = HikerRule(
        raw: {
          'title': '源影私有脚本与JSON自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var code='return \\'私密脚本成功\\'';"
              "var encrypted=getPrivateJS(code);"
              "var value=evalPrivateJS(encrypted,function(source){"
              "return (0,eval)(source);});"
              "var json=toCorrectJSONString(' { \"b\":2, \"a\":1 } ');"
              "setResult([{title:value,url:'hiker://empty'},"
              "{title:json,url:'hiker://empty'}])",
        },
      );
      final privateResult = await runtime.execute(
        const HikerExecutionContext(
          rule: privateRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(privateResult.error, isNull, reason: privateResult.error);
      expect(
        privateResult.items.map((item) => item.title),
        ['私密脚本成功', '{"b":2,"a":1}'],
      );

      final proxyRule = HikerRule(
        raw: {
          'title': '源影代理自检',
          'url': 'http://127.0.0.1:${localServer.port}/stream.m3u8',
          'find_rule':
              "js:var proxy=startProxyServer('');"
              "var text=fetch(proxy+'?url='+encodeURIComponent(MY_URL));"
              "setResult([{title:text.indexOf('#EXTM3U')===0?'代理成功':'代理失败',"
              "url:'hiker://empty'}])",
        },
      );
      final proxyResult = await runtime.execute(
        HikerExecutionContext(
          rule: proxyRule,
          type: HikerExecutionType.home,
          url: proxyRule.url,
        ),
      );
      expect(proxyResult.error, isNull, reason: proxyResult.error);
      expect(proxyResult.items.single.title, '代理成功');

      const jsProxyRule = HikerRule(
        raw: {
          'title': '源影JS代理自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var proxy=startProxyServer("
              "\"return {statusCode:201,headers:"
              "{'Content-Type':'text/plain','X-Hiker-Test':MY_PARAMS.test},"
              "body:'自定义代理:'+input};\");"
              "var text=fetch(proxy+'?test=ok');"
              "startProxyServer('');"
              "setResult([{title:text,url:'hiker://empty'}])",
        },
      );
      final jsProxyResult = await runtime.execute(
        const HikerExecutionContext(
          rule: jsProxyRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(jsProxyResult.error, isNull, reason: jsProxyResult.error);
      expect(jsProxyResult.items.single.title, startsWith('自定义代理:'));

      final cacheRule = HikerRule(
        raw: {
          'title': '源影缓存与HLS自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var jsUrl='http://127.0.0.1:${localServer.port}/cache.js';"
              "var source=fetchCache(jsUrl,24,{});"
              "var cached=requireCache(jsUrl,24,{});"
              "var hls=cacheM3u8("
              "'http://127.0.0.1:${localServer.port}/stream.m3u8',{},"
              "'selftest.m3u8');"
              "var localText=readFile(hls.split('##')[0]);"
              "var fixed=fixM3u8("
              "'http://127.0.0.1:${localServer.port}/sub/play.m3u8',"
              "'#EXTM3U\\nseg.ts\\n#EXT-X-KEY:METHOD=AES-128,"
              "URI=\"key.bin\"');"
              "deleteCache(jsUrl);"
              "setResult(["
              "{title:source.indexOf('module.exports')>=0?'源码成功':'源码失败',"
              "url:'hiker://empty'},"
              "{title:cached.value,url:'hiker://empty'},"
              "{title:localText.indexOf('#EXTM3U')===0?'HLS缓存成功':'HLS缓存失败',"
              "url:'hiker://empty'},"
              "{title:fixed,url:'hiker://empty'}"
              "])",
        },
      );
      final cacheResult = await runtime.execute(
        HikerExecutionContext(
          rule: cacheRule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );
      expect(cacheResult.error, isNull, reason: cacheResult.error);
      expect(cacheResult.items[0].title, '源码成功');
      expect(cacheResult.items[1].title, '缓存模块成功');
      expect(cacheResult.items[2].title, 'HLS缓存成功');
      expect(
        cacheResult.items[3].title,
        contains(
          'http://127.0.0.1:${localServer.port}/sub/seg.ts',
        ),
      );
      expect(
        cacheResult.items[3].title,
        contains(
          'URI="http://127.0.0.1:${localServer.port}/sub/key.bin"',
        ),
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
              "js:setResult([{title:'A',url:'a',extra:{id:'a'}},"
              "{title:'C',url:'c',extra:{id:'c'}}]);"
              "addItemAfter('a',{title:'B',url:'b',extra:{id:'b'}});"
              "addItemBefore('a',{title:'0',url:'0',extra:{id:'0'}});"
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

      final batchRule = HikerRule(
        raw: {
          'title': '源影批量与同步执行自检',
          'url': localUrl,
          'find_rule':
              "js:var results=JSON.parse(batchFetch(["
              "{url:MY_URL},{url:MY_URL}],2));"
              "var sync=syncExecute({func:function(v){return v;},param:'同步值'});"
              "var batch=[];batchExecute(["
              "{func:function(v){return v;},param:'批量A',id:1},"
              "{func:function(v){return v;},param:'批量B',id:2}"
              "],{func:function(param,id,err,result){batch.push(result);}});"
              "setResult(["
              "{title:String(results.length),url:'hiker://empty'},"
              "{title:sync,url:'hiker://empty'},"
              "{title:batch.join(','),url:'hiker://empty'}"
              "])",
        },
      );
      final batchResult = await runtime.execute(
        HikerExecutionContext(
          rule: batchRule,
          type: HikerExecutionType.home,
          url: localUrl,
        ),
      );
      expect(batchResult.error, isNull, reason: batchResult.error);
      expect(
        batchResult.items.map((item) => item.title),
        ['2', '同步值', '批量A,批量B'],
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
    'Windows Hiker 标题富文本和分类&协议对齐海阔',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '标题协议自检',
          'url': 'hiker://empty',
          'class_name': '分类一&分类二&分类三',
          'class_url': 'one&two&three',
          'find_rule':
              "js:setResult(["
              "{title:'““””<b><font color=\"#00FF00\">正式标题</font></b>',"
              "url:'hiker://empty',col_type:'text_1'},"
              "{title:'普通标题',url:'hiker://empty',col_type:'text_1'}"
              "])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('正式标题', findRichText: true).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      expect(find.text('分类一'), findsOneWidget);
      expect(find.text('分类二'), findsOneWidget);
      expect(find.text('分类三'), findsOneWidget);
      expect(
        find.text('分类一&分类二&分类三', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('““', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('<font', findRichText: true),
        findsNothing,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker x5_webview_single 可内嵌加载网页',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><body><h1>嵌入式页面已加载</h1></body></html>',
        );
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/embed';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': '内嵌网页自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{title:'内嵌网页',url:'$url',"
              "col_type:'x5_webview_single'}])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey('hiker-webview-loaded'))
            .evaluate()
            .isNotEmpty,
        timeout: const Duration(seconds: 40),
      );

      expect(find.byType(InAppWebView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('hiker-webview-error')),
        findsNothing,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker x5_webview_single 可加载 data 网页',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final html = Uri.encodeComponent(
        '<html><body style="background:#6C5CE7;color:white">'
        '<h1>data 内嵌页已加载</h1></body></html>',
      );
      final dataUrl = 'data:text/html;charset=utf-8,$html';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': 'data内嵌页自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{url:${jsonEncode(dataUrl)},desc:'192&&list',"
              "col_type:'x5_webview_single'}])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey('hiker-webview-loaded'))
            .evaluate()
            .isNotEmpty,
        timeout: const Duration(seconds: 40),
      );

      expect(find.byType(InAppWebView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('hiker-webview-error')),
        findsNothing,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker lazy 播放可由隐藏 WebView 嗅探直链',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final mediaUrl =
          'http://127.0.0.1:${server.port}/media/index.m3u8?token=hiker';
      server.listen((request) async {
        if (request.uri.path == '/page') {
          request.response.headers.contentType = ContentType.html;
          request.response.write('''
<!doctype html>
<html><body>
<script>
setTimeout(function() {
  var video = document.createElement('video');
  video.src = '/media/index.m3u8?token=hiker';
  document.body.appendChild(video);
}, 250);
</script>
</body></html>
''');
        } else if (request.uri.path == '/media/index.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-TARGETDURATION:2\n'
            '#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final pageUrl = 'http://127.0.0.1:${server.port}/page';
      final sniffed = await HikerWebViewRunner.sniffMedia(
        pageUrl,
        timeout: const Duration(seconds: 20),
      );

      expect(sniffed, isNotNull);
      expect(sniffed!.url, mediaUrl);
      expect(
        sniffed.headers.entries
            .firstWhere(
              (entry) => entry.key.toLowerCase() == 'referer',
              orElse: () => const MapEntry('', ''),
            )
            .value,
        pageUrl,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker WebView 的 fba.playVideos 可进入播放器',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final html = Uri.encodeComponent(
        '<html><body><script>'
        'setTimeout(function(){fba.playVideos(JSON.stringify([{'
        'title:"网页线路",url:"https://cdn.example.com/index.m3u8",use:true,'
        'headers:{"Referer":"https://source.example/"}'
        '}]));},300);'
        '</script></body></html>',
      );
      final dataUrl = 'data:text/html;charset=utf-8,$html';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final routeProbe = _RouteProbe();
      final rule = HikerRule(
        raw: {
          'title': 'WebView播放桥自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{url:${jsonEncode(dataUrl)},desc:'360&&list',"
              "col_type:'x5_webview_single'}])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
          navigatorObservers: [routeProbe],
          getPages: [
            GetPage(
              name: AppPages.detail,
              page: () => const Scaffold(body: Text('HIKER_WEBVIEW_PLAYER')),
            ),
          ],
        ),
      );
      await _pumpUntil(
        tester,
        () => routeProbe.lastRoute == AppPages.detail,
        timeout: const Duration(seconds: 40),
      );

      expect(routeProbe.lastRoute, AppPages.detail);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker Java 兼容层支持摘要 AES 和字节网络请求',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.write('java-bytes-ok');
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/java';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': 'Java兼容层自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:function hex(b){var s='';for(var i=0;i<b.length;i++){"
              "var v=b[i]&255;s+=(v<16?'0':'')+v.toString(16);}return s;}"
              "var md=java.security.MessageDigest.getInstance('MD5');"
              "var md5=hex(md.digest(new java.lang.String('abc').getBytes('UTF-8')));"
              "var key=new javax.crypto.spec.SecretKeySpec("
              "new java.lang.String('ed5fdsgucxumegqa').getBytes('UTF-8'),'AES');"
              "var cipher=javax.crypto.Cipher.getInstance('AES/ECB/PKCS5Padding');"
              "cipher.init(javax.crypto.Cipher.ENCRYPT_MODE,key);"
              "var encrypted=cipher.doFinal("
              "new java.lang.String('源影Java兼容').getBytes('UTF-8'));"
              "cipher=javax.crypto.Cipher.getInstance('AES/ECB/PKCS5Padding');"
              "cipher.init(javax.crypto.Cipher.DECRYPT_MODE,key);"
              "var plain=''+new java.lang.String(cipher.doFinal(encrypted),'UTF-8');"
              "var conn=new java.net.URL('$url').openConnection();"
              "conn.setRequestMethod('GET');"
              "var bos=new java.io.ByteArrayOutputStream();"
              "var stream=conn.getInputStream();"
              "var buf=new java.nio.ByteBuffer.allocate(32).array();"
              "var count=0;while((count=stream.read(buf))>0){bos.write(buf,0,count);}"
              "var network=''+new java.lang.String(bos.toByteArray(),'UTF-8');"
              "setResult([{title:md5,url:'hiker://empty'},"
              "{title:plain,url:'hiker://empty'},"
              "{title:network,url:'hiker://empty'}])",
        },
      );
      final result = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: rule.url,
        ),
      );

      expect(result.error, isNull, reason: result.error);
      expect(
        result.items.map((item) => item.title),
        ['900150983cd24fb0d6963f7d28e17f72', '源影Java兼容', 'java-bytes-ok'],
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 二级页使用条目 extra.url',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const pageUrl = 'https://hongguoduanju.com/detail?series_id=1001';
      final controller = HikerContentController(
        const HikerRule(
          raw: {
            'title': '二级页extra自检',
            'url': 'hiker://empty',
            'find_rule':
                "js:setResult([{title:'打开剧集',url:'hiker://page/ep',"
                "extra:{url:'$pageUrl'},col_type:'text_1'}])",
            'pages': [
              {
                'name': '剧集',
                'path': 'ep',
                'col_type': 'text_1',
                'rule':
                    "js:setResult([{title:MY_URL,url:'hiker://empty',"
                    "col_type:'text_1'}])",
              },
            ],
          },
        ),
        store,
        runtime: runtime,
      );
      await controller.refreshPage();
      await controller.openItem(controller.items.single);

      expect(controller.error.value, isEmpty);
      expect(controller.items.single.title, pageUrl);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker Java 文件选择兼容层可映射安卓存储并列出文件',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final directory = Directory(
        path.join(store.paths.root.path, 'fs-test'),
      );
      await directory.create(recursive: true);
      await File(
        path.join(directory.path, 'a.json'),
      ).writeAsString('{"ok":true}', flush: true);
      const rule = HikerRule(
        raw: {
          'title': 'Java文件兼容自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var P=java.nio.file.Paths;"
              "var F=java.nio.file.Files;"
              "var root=P.get('/storage/emulated/0/fs-test');"
              "var list=root.toFile().listFiles();"
              "var names=[];"
              "if(list){for(var i=0;i<list.length;i++){names.push(list[i].getName());}}"
              "setResult([{title:(F.exists(root)?'true':'false')+':'+names.join(','),"
              "url:'hiker://empty'}]);",
        },
      );
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final result = await runtime.execute(
        const HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );

      expect(result.error, isNull, reason: result.error);
      expect(result.items.single.title, 'true:a.json');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows 资讯类小程序首页搜索二级正文完整运行',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.headers.contentType = ContentType(
          'text',
          'html',
          charset: 'utf-8',
        );
        if (request.uri.path == '/search') {
          request.response.write(
            '<html><body><article>'
            '<h2>资讯搜索结果</h2>'
            '<p>搜索结果摘要</p>'
            '<a href="$base/article/2">查看</a>'
            '</article></body></html>',
          );
        } else if (request.uri.path.startsWith('/article/')) {
          final index = request.uri.pathSegments.last;
          request.response.write(
            '<html><body><div class="article-content">'
            '<p>资讯正文$index</p>'
            '</div></body></html>',
          );
        } else {
          request.response.write(
            '<html><body>'
            '<article><h2>资讯条目一</h2><p>摘要一</p>'
            '<a href="$base/article/1">阅读</a></article>'
            '<article><h2>资讯条目二</h2><p>摘要二</p>'
            '<a href="$base/article/2">阅读</a></article>'
            '</body></html>',
          );
        }
        await request.response.close();
      });
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': '本地资讯完整链路',
          'type': 'news',
          'url': '$base/news',
          'col_type': 'movie_1',
          'find_rule':
              "js:var html=getResCode();"
              "var list=pdfa(html,'body&&article');var d=[];"
              "for(var i=0;i<list.length;i++){"
              "d.push({title:pdfh(list[i],'h2&&Text'),"
              "desc:pdfh(list[i],'p&&Text'),"
              "url:pd(list[i],'a&&href'),col_type:'movie_1'});}"
              "setResult(d);",
          'search_url': '$base/search?q=**',
          'searchFind':
              "js:var html=getResCode();"
              "var list=pdfa(html,'body&&article');var d=[];"
              "for(var i=0;i<list.length;i++){"
              "d.push({title:pdfh(list[i],'h2&&Text'),"
              "desc:pdfh(list[i],'p&&Text'),"
              "url:pd(list[i],'a&&href'),col_type:'movie_1'});}"
              "setResult(d);",
          'detail_col_type': 'rich_text',
          'detail_find_rule':
              "js:var html=getResCode();"
              "setResult([{title:pdfh(html,'.article-content&&Html'),"
              "col_type:'rich_text'}]);",
        },
      );
      final controller = HikerContentController(
        rule,
        store,
        runtime: runtime,
      );

      await controller.refreshPage();
      expect(controller.error.value, isEmpty, reason: controller.error.value);
      expect(requests, greaterThan(0));
      expect(
        controller.items.map((item) => item.title),
        ['资讯条目一', '资讯条目二'],
      );

      await controller.search('源影');
      expect(controller.error.value, isEmpty, reason: controller.error.value);
      expect(controller.items.single.title, '资讯搜索结果');

      await controller.openItem(controller.items.single);
      expect(controller.error.value, isEmpty, reason: controller.error.value);
      expect(controller.items.single.title, contains('资讯正文2'));
      expect(controller.items.single.colType, 'rich_text');
      await controller.closePage();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 网络层可识别 GBK 与错误编码声明',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType(
          'text',
          'plain',
          charset: 'gbk',
        );
        if (request.uri.path == '/gbk') {
          request.response.add(gbk.encode('GBK编码正常'));
        } else {
          request.response.add(utf8.encode('UTF8但误报GBK'));
        }
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': '编码自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult(["
              "{title:fetch('$base/gbk'),url:'hiker://empty'},"
              "{title:fetch('$base/utf8-misdeclared'),url:'hiker://empty'}"
              "])",
        },
      );

      final result = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );

      expect(result.error, isNull, reason: result.error);
      expect(
        result.items.map((item) => item.title),
        ['GBK编码正常', 'UTF8但误报GBK'],
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker require 可加载远程依赖',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType(
          'application',
          'javascript',
          charset: 'utf-8',
        );
        request.response.write(
          "module.exports = {value: '远程依赖成功'};",
        );
        await request.response.close();
      });
      final dependencyUrl = 'http://127.0.0.1:${server.port}/dep.js';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': '远程依赖自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var dep=require('$dependencyUrl');"
              "setResult([{title:dep.value,url:'hiker://empty'}])",
        },
      );

      final result = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );

      expect(result.error, isNull, reason: result.error);
      expect(result.items.single.title, '远程依赖成功');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows WebView 类型小程序可复用通用 WebviewPage',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><head><title>普通网页</title></head>'
          '<body><h1>通用 WebView 页面</h1></body></html>',
        );
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/page';
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': 'WebView 路由自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{title:'打开普通网页',url:'$url',"
              "col_type:'text_1'}])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          getPages: [
            GetPage(
              name: AppPages.webview,
              page: () => const WebviewPage(),
            ),
          ],
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('打开普通网页').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );
      await tester.tap(find.text('打开普通网页'));
      await _pumpUntil(
        tester,
        () => find.byType(WebviewPage).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      expect(find.byType(WebviewPage), findsOneWidget);
      expect(find.byType(InAppWebView), findsWidgets);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows 云小程序主界面截图诊断',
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
      final output = Directory(
        path.join(Directory.current.path, 'build', 'hiker-screenshots'),
      );
      await output.create(recursive: true);

      for (final title in const ['4K河豚', 'JSON编辑器重构版', '红果短剧']) {
        final rule = store.rule(title);
        expect(rule, isNotNull, reason: '缺少云端小程序：$title');
        final probeController = HikerContentController(
          rule!,
          store,
          runtime: runtime,
        );
        await probeController.refreshPage();
        if (probeController.error.value.isNotEmpty) {
          debugPrint(
            '[Hiker][screenshot-error:$title] ${probeController.error.value}',
          );
        }
        if (probeController.warnings.isNotEmpty) {
          debugPrint(
            '[Hiker][screenshot-warnings:$title] '
            '${probeController.warnings.join(' | ')}',
          );
        }
        final itemSummary = probeController.items
            .map(
              (item) => '${item.colType}:${item.title.replaceAll('\n', ' ')}',
            )
            .join(' | ');
        debugPrint('[Hiker][screenshot:$title] $itemSummary');
        await probeController.closePage();
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          GetMaterialApp(
            home: RepaintBoundary(
              key: boundaryKey,
              child: HikerContentPage(
                key: ValueKey(title),
                rule: rule,
                runtime: runtime,
              ),
            ),
            builder: _smartDialogBuilder,
          ),
        );
        await _pumpUntil(
          tester,
          () => find.byType(HikerListRenderer).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
        );
        await tester.pump(const Duration(seconds: 2));
        final screenshot = File(
          path.join(output.path, '${_safeScreenshotName(title)}.png'),
        );
        await _captureRepaintBoundary(boundaryKey, screenshot);
        expect(screenshot.existsSync(), isTrue);
        expect(screenshot.lengthSync(), greaterThan(1000));
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'Windows 云小程序详情页截图诊断',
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
      final output = Directory(
        path.join(Directory.current.path, 'build', 'hiker-screenshots'),
      );
      await output.create(recursive: true);
      for (final config in const [
        (
          rule: '4K河豚',
          item: '荒野丛林',
          expected: '播放线路',
          file: 'detail-4K河豚.png',
        ),
        (
          rule: '红果短剧',
          item: '初见玫瑰',
          expected: '全部选集',
          file: 'detail-红果短剧.png',
        ),
      ]) {
        final rule = store.rule(config.rule);
        expect(rule, isNotNull, reason: '缺少云端小程序：${config.rule}');
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          GetMaterialApp(
            home: RepaintBoundary(
              key: boundaryKey,
              child: HikerContentPage(rule: rule!, runtime: runtime),
            ),
            builder: _smartDialogBuilder,
          ),
        );
        await _pumpUntil(
          tester,
          () => find.text(config.item).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 40),
        );
        final item = find.text(config.item).first;
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await _pumpUntil(
          tester,
          () => find
              .textContaining(config.expected, findRichText: true)
              .evaluate()
              .isNotEmpty,
          timeout: const Duration(seconds: 40),
        );
        if (config.rule == '4K河豚') {
          expect(find.text('展开全部'), findsOneWidget);
        }
        await tester.pump(const Duration(seconds: 2));
        final screenshot = File(path.join(output.path, config.file));
        await _captureRepaintBoundary(boundaryKey, screenshot);
        expect(screenshot.existsSync(), isTrue);
        expect(screenshot.lengthSync(), greaterThan(1000));
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'Windows Hiker createQRCode 可显示二维码弹窗',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '二维码弹窗自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:createQRCode('https://example.com/scan');"
              "setResult([{title:'二维码页面',url:'hiker://empty'}])",
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('二维码').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );
      expect(find.text('二维码'), findsOneWidget);
      expect(find.text('https://example.com/scan'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('二维码'), findsNothing);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker addListener 的 onRefresh/onClose 可执行',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '监听事件自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:addListener('onRefresh',"
              "'putVar(\"listener.refresh\",\"yes\")');"
              "addListener('onClose',function(input){"
              "putVar('listener.close',String(input || ''));"
              "});"
              "setResult([{title:'监听页面',url:'hiker://empty'}])",
        },
      );
      final controller = HikerContentController(
        rule,
        store,
        runtime: runtime,
      );

      final probe = await runtime.execute(
        const HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
          callbackKey: 'listener-probe',
        ),
      );
      expect(probe.error, isNull, reason: probe.error);
      expect(probe.items.single.title, '监听页面');
      await controller.refreshPage();
      expect(controller.error.value, isEmpty, reason: controller.error.value);
      expect(controller.items.single.title, '监听页面');
      await controller.refreshPage();
      await controller.closePage();

      expect(
        await _readVar(runtime, rule, 'listener.refresh'),
        'yes',
      );
      expect(
        await _readVar(runtime, rule, 'listener.close'),
        'hiker://empty',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 页面栈监听会话相互隔离',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '页面会话隔离自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:addListener('onRefresh',"
              "'putVar(\"session.root\",\"yes\")');"
              "setResult([{title:'打开子页',url:'hiker://page/sub'}])",
          'pages': [
            {
              'name': '子页',
              'path': 'sub',
              'col_type': 'text_1',
              'rule':
                  "js:addListener('onRefresh',"
                  "'putVar(\"session.child\",\"yes\")');"
                  "setResult([{title:'子页内容',url:'hiker://empty'}])",
            },
          ],
        },
      );
      final controller = HikerContentController(
        rule,
        store,
        runtime: runtime,
      );

      await controller.refreshPage();
      await controller.openUrl('hiker://page/sub');
      await controller.refreshPage();
      expect(await _readVar(runtime, rule, 'session.root'), '');
      expect(await _readVar(runtime, rule, 'session.child'), 'yes');

      await _writeVar(runtime, rule, 'session.child', 'stale');
      await controller.goBack();
      await controller.refreshPage();
      expect(await _readVar(runtime, rule, 'session.root'), 'yes');
      expect(await _readVar(runtime, rule, 'session.child'), 'stale');
      await controller.closePage();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker registerTask 可周期执行并在关闭时清理',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '周期任务自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:registerTask('ticker',500,"
              "'putVar(\\\"task.count\\\","
              "String(Number(getVar(\\\"task.count\\\",\\\"0\\\"))+1))');"
              "setResult([{title:'任务页面',url:'hiker://empty'}])",
        },
      );
      final controller = HikerContentController(
        rule,
        store,
        runtime: runtime,
      );

      await controller.refreshPage();
      expect(controller.error.value, isEmpty, reason: controller.error.value);
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      final runningCount = int.parse(
        await _readVar(runtime, rule, 'task.count'),
      );
      expect(runningCount, greaterThan(0));

      await controller.closePage();
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      expect(
        await _readVar(runtime, rule, 'task.count'),
        runningCount.toString(),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker shareDirectory 可生成合集压缩包',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final source = Directory(
        '${store.paths.cache.path}${Platform.pathSeparator}share-source',
      );
      if (source.existsSync()) await source.delete(recursive: true);
      await source.create(recursive: true);
      File(
        '${source.path}${Platform.pathSeparator}a.txt',
      ).writeAsStringSync('A');
      File(
        '${source.path}${Platform.pathSeparator}b.txt',
      ).writeAsStringSync('B');
      HikerDirectoryShareService.suppressSystemShareForTests = true;
      addTearDown(
        () => HikerDirectoryShareService.suppressSystemShareForTests = false,
      );
      final sourceUri = Uri.file(source.path).toString();
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final rule = HikerRule(
        raw: {
          'title': '目录分享自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:var file=shareDirectory('$sourceUri','shared.hk合集.zip');"
              "setResult([{title:file,url:'hiker://empty'}])",
        },
      );
      final result = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.home,
          url: 'hiker://empty',
        ),
      );

      expect(result.error, isNull, reason: result.error);
      final archiveFile = File.fromUri(Uri.parse(result.items.single.title));
      expect(archiveFile.existsSync(), isTrue);
      final archive = ZipDecoder().decodeBytes(archiveFile.readAsBytesSync());
      final files = {
        for (final file in archive.files) file.name: file.content,
      };
      expect(files.keys, containsAll(['a.txt', 'b.txt']));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows Hiker 条目 longClick 自定义动作可执行',
    (tester) async {
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      const rule = HikerRule(
        raw: {
          'title': '长按动作自检',
          'url': 'hiker://empty',
          'find_rule':
              "js:setResult([{title:'长按入口',url:'hiker://empty',"
              "col_type:'text_1',extra:{longClick:[{title:'执行长按动作',"
              "js:\"return 'hiker://page/act'\"}]}}])",
          'pages':
              '[{"name":"动作","path":"act","col_type":"text_1",'
              '"rule":"js:setResult([{title:\'长按动作成功\','
              'url:\'hiker://empty\',col_type:\'text_1\'}])"}]',
        },
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: HikerContentPage(rule: rule, runtime: runtime),
          builder: _smartDialogBuilder,
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('长按入口').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      await tester.longPress(find.text('长按入口'));
      await _pumpUntil(
        tester,
        () => find.text('执行长按动作').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 10),
      );
      final longAction = find.text('执行长按动作');
      await tester.ensureVisible(longAction);
      await tester.pumpAndSettle();
      await tester.tap(longAction);
      await _pumpUntil(
        tester,
        () => find.text('长按动作成功').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
      );

      expect(find.text('长按动作成功'), findsOneWidget);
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
        final pageCandidates = controller.items
            .where(
              (item) =>
                  item.url.startsWith('hiker://page/') &&
                  item.extra.raw['url']?.toString().trim().isNotEmpty == true &&
                  !item.colType.startsWith('pic_') &&
                  !item.colType.startsWith('card_pic_') &&
                  !item.title.contains('文件') &&
                  !item.title.contains('选择'),
            )
            .toList(growable: false);
        final candidates = pageCandidates.isNotEmpty
            ? pageCandidates
            : controller.items
                  .where(
                    (item) =>
                        item.url.startsWith('hiker://page/') &&
                        !item.colType.startsWith('pic_') &&
                        !item.colType.startsWith('card_pic_') &&
                        !item.title.contains('文件') &&
                        !item.title.contains('选择'),
                  )
                  .toList(growable: false);
        if (candidates.isEmpty) continue;
        final candidate = candidates.last;
        tested++;
        await controller.openItem(candidate);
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

  testWidgets(
    'Windows 云端小程序详情选集可进入播放器',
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
      final routeProbe = _RouteProbe();
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('HIKER_FLOW_HOME')),
          navigatorObservers: [routeProbe],
          getPages: [
            GetPage(
              name: AppPages.detail,
              page: () => const Scaffold(body: Text('HIKER_PLAYER_ROUTE')),
            ),
            GetPage(
              name: AppPages.webview,
              page: () => const Scaffold(body: Text('HIKER_WEBVIEW_ROUTE')),
            ),
          ],
        ),
      );

      for (final title in const ['4K河豚', '片帝4K', '热播4K']) {
        final rule = store.rule(title);
        expect(rule, isNotNull, reason: '缺少云端小程序：$title');
        final controller = HikerContentController(
          rule!,
          store,
          runtime: runtime,
        );
        await controller.refreshPage();
        final cards = controller.items
            .where(
              (item) =>
                  item.colType.startsWith('movie_') &&
                  item.url.isNotEmpty &&
                  item.url != 'hiker://empty',
            )
            .take(10)
            .toList(growable: false);
        expect(cards, isNotEmpty, reason: '$title 首页没有影片卡片');
        var playbackCandidates = const <HikerItem>[];
        for (final card in cards) {
          await controller.openItem(card);
          expect(
            controller.error.value,
            isEmpty,
            reason: '$title 详情页错误：${controller.error.value}',
          );
          playbackCandidates = controller.items
              .where(
                (item) =>
                    item.url.contains('@lazyRule=') &&
                    (item.colType == 'text_5' ||
                        item.colType == 'text_4' ||
                        item.colType == 'video' ||
                        (item.colType == 'text_2' &&
                            !item.title.contains('收藏')) ||
                        (item.colType == 'flex_button' &&
                            item.title.contains('播放'))),
              )
              .toList(growable: false);
          if (playbackCandidates.isNotEmpty) break;
          await controller.goBack();
        }
        if (title == '4K河豚') {
          final secondLine = controller.items
              .where(
                (item) =>
                    item.colType == 'scroll_button' &&
                    item.title.contains('河豚4K 2'),
              )
              .toList(growable: false);
          if (secondLine.isNotEmpty) {
            await controller.openItem(secondLine.first);
            expect(controller.error.value, isEmpty);
            expect(
              controller.items.where(
                (item) =>
                    item.colType == 'scroll_button' &&
                    item.title.contains('河豚4K 2') &&
                    item.extra.backgroundColor == '#6C5CE7',
              ),
              isNotEmpty,
            );
          }
        }
        expect(
          playbackCandidates,
          isNotEmpty,
          reason: '$title 详情页没有可播放选集',
        );
        final openPlayback = controller.openItem(playbackCandidates.first);
        await _pumpUntil(
          tester,
          () =>
              routeProbe.lastRoute == AppPages.detail ||
              routeProbe.lastRoute == AppPages.webview,
          timeout: const Duration(seconds: 40),
        );
        expect(
          routeProbe.lastRoute,
          anyOf(AppPages.detail, AppPages.webview),
        );
        Get.back();
        await tester.pumpAndSettle();
        await openPlayback;
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'Windows 红果短剧选集可降级网页播放',
    (tester) async {
      final tokenText = _tokens.trim();
      expect(tokenText, isNotEmpty, reason: '缺少 HIKER_CLOUD_TOKENS');
      final libraryPath = _qjsLibraryPath();
      expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
      await HikerImportService(
        store,
        cloudPasteService: HikerCloudPasteService(),
      ).importText(tokenText);
      final rule = store.rule('红果短剧');
      expect(rule, isNotNull);
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: libraryPath,
      );
      final routeProbe = _RouteProbe();
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('HIKER_RED_DIAG')),
          builder: _smartDialogBuilder,
          navigatorObservers: [routeProbe],
          getPages: [
            GetPage(
              name: AppPages.webview,
              page: () => const Scaffold(body: Text('HIKER_RED_WEBVIEW')),
            ),
          ],
        ),
      );
      final controller = HikerContentController(rule!, store, runtime: runtime);
      await controller.refreshPage();
      final cards = controller.items
          .where((item) => item.colType.startsWith('movie_'))
          .toList(growable: false);
      expect(cards, isNotEmpty);
      await controller.openItem(cards.first);
      final candidates = controller.items
          .where((item) => item.colType == 'text_5')
          .toList(growable: false);
      expect(candidates, isNotEmpty, reason: controller.error.value);
      final playback = candidates.first;
      final openPlayback = controller.openItem(playback);
      await _pumpUntil(
        tester,
        () => routeProbe.lastRoute == AppPages.webview,
        timeout: const Duration(seconds: 40),
      );
      expect(routeProbe.lastRoute, AppPages.webview);
      final logFile = File(
        path.join(
          store.paths.rulePackageFor(rule.title).path,
          'play_last.txt',
        ),
      );
      final log = logFile.existsSync() ? logFile.readAsStringSync() : '';
      expect(log, contains('MODE=full'), reason: log);
      Get.back();
      await tester.pumpAndSettle();
      await openPlayback;
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

class _RouteProbe extends NavigatorObserver {
  String? lastRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    lastRoute = route.settings.name;
    super.didPush(route, previousRoute);
  }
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

Future<void> _captureRepaintBoundary(
  GlobalKey boundaryKey,
  File output,
) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) {
    throw StateError('找不到截图 RepaintBoundary');
  }
  final image = await boundary.toImage(pixelRatio: 1);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (data == null) throw StateError('主界面截图编码失败');
  await output.writeAsBytes(data.buffer.asUint8List(), flush: true);
}

String _safeScreenshotName(String value) {
  return value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

Future<String> _readVar(
  HikerRuntimeService runtime,
  HikerRule rule,
  String key,
) async {
  final result = await runtime.execute(
    HikerExecutionContext(
      rule: rule,
      type: HikerExecutionType.eval,
      url: 'hiker://empty',
      input: '',
      scriptOverride: "setStrResult(getVar(${jsonEncode(key)}, ''));",
    ),
  );
  if (result.error != null) throw StateError(result.error!);
  return result.rawResult?.toString() ?? '';
}

Future<void> _writeVar(
  HikerRuntimeService runtime,
  HikerRule rule,
  String key,
  String value,
) async {
  final result = await runtime.execute(
    HikerExecutionContext(
      rule: rule,
      type: HikerExecutionType.eval,
      url: 'hiker://empty',
      input: '',
      scriptOverride: "putVar(${jsonEncode(key)}, ${jsonEncode(value)});",
    ),
  );
  if (result.error != null) throw StateError(result.error!);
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
