import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

import 'hiker_real_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows 搜索模块可读取预取响应、记录对象日志并按页翻页',
    (tester) async {
      final qjsLibrary = HikerRealTestEnvironment.resolve('HIKER_QJS_LIB');
      expect(qjsLibrary, isNotEmpty);
      expect(File(qjsLibrary).existsSync(), isTrue, reason: qjsLibrary);

      final temp = await Directory.systemTemp.createTemp('hiker_search_');
      Hive.init(temp.path);
      await StorageManager.init();
      HttpClientFactory.init();
      final store = await HikerRuleStore.open(root: temp);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        await Hive.close();
        if (temp.existsSync()) await temp.delete(recursive: true);
      });

      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        request.response.headers.contentType = ContentType.text;
        request.response.write(
          request.uri.path.endsWith('/1') ? '第一页' : '第二页',
        );
        await request.response.close();
      });

      final baseUrl = 'http://${server.address.host}:${server.port}';
      const title = '搜索预取自检';
      final helperRule =
          'js:var source=String(getResCode());'
          'log({page:MY_PAGE,keyword:MY_KEYWORD,hasSource:source.length>0});'
          'setSearchResult({data:[{'
          'title:MY_KEYWORD+"-"+MY_PAGE+"-"+source,'
          'url:"$baseUrl/detail/"+MY_PAGE,col_type:"text_1"}]});';
      final rule = HikerRule(
        raw: {
          'title': title,
          'url': 'hiker://empty',
          'search_url': '$baseUrl/search/fypage?q=**',
          'pages': jsonEncode([
            {'path': 'helper', 'rule': helperRule},
          ]),
          'searchFind':
              'js:var helper=JSON.parse(request('
              '"hiker://page/helper?rule=${Uri.encodeQueryComponent(title)}"'
              ')).rule;(0,eval)(helper.replace(/^js:/,""));',
        },
      );
      await store.writeRules([rule]);

      final logLines = <String>[];
      final previousDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logLines.add(message);
      };
      addTearDown(() => debugPrint = previousDebugPrint);

      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: qjsLibrary,
      );
      final encoded = Uri.encodeQueryComponent('关键字');
      final url = rule.searchUrl
          .replaceAll('**', encoded)
          .replaceAll('%%', encoded);
      final first = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.search,
          url: url,
          keyword: '关键字',
          pageNumber: 1,
        ),
      );
      final second = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.search,
          url: url,
          keyword: '关键字',
          pageNumber: 2,
        ),
      );

      expect(first.error, isNull, reason: first.error);
      expect(first.items.single.title, '关键字-1-第一页');
      expect(second.error, isNull, reason: second.error);
      expect(second.items.single.title, '关键字-2-第二页');
      expect(paths, ['/search/1', '/search/2']);
      expect(
        logLines,
        containsAll(<String>[
          '[Hiker][script] {"page":1,"keyword":"关键字","hasSource":true}',
          '[Hiker][script] {"page":2,"keyword":"关键字","hasSource":true}',
        ]),
      );
    },
  );
}
