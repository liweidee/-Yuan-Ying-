import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late HikerRuleStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_flutter_js_dom_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    await StorageManager.init();
    HttpClientFactory.init();
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
  });

  tearDown(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('flutter_js 注入 cheerio 后 pdfa/pdfh/pd 与 QJS 语义一致', () async {
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    const rule = HikerRule(
      raw: {
        'title': 'DOM兼容测试',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        url: 'https://example.com/list/',
        scriptOverride: r'''
let html = '<div class="box"><article><h2><a href="/a">标题一</a></h2></article><article><h2><a href="/b">标题二</a></h2></article></div>';
let list = pdfa(html, '.box&&article');
setStrResult(JSON.stringify({
  count: list.length,
  title: pdfh(list[0], 'h2&&a&&Text'),
  href: pd(list[0], 'a&&href', 'https://example.com/list/')
}));
''',
      ),
    );

    expect(result.error, isNull);
    expect(jsonDecode(result.rawResult as String), {
      'count': 2,
      'title': '标题一',
      'href': 'https://example.com/a',
    });
  });

  test('getCryptoJS 不污染 CommonJS 模块导出', () async {
    const rule = HikerRule(
      raw: {
        'title': '加密模块导出测试',
        'url': 'hiker://empty',
        'pages': [
          {
            'name': 'AES',
            'path': 'aes',
            'rule':
                'js:eval(getCryptoJS()); '
                r'$.exports={config:{ready:true},algorithm:"AES"};',
          },
          {
            'name': '调用方',
            'path': 'consumer',
            'rule':
                r'js:let m=$.require("hiker://page/aes"); '
                'setStrResult(JSON.stringify(m.config));',
          },
        ],
      },
    );
    await store.writeRules([rule]);
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    final saved = store.rule('加密模块导出测试')!;
    final result = await runtime.execute(
      HikerExecutionContext(
        rule: saved,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
        page: saved.pageList.firstWhere((page) => page.path == 'consumer'),
      ),
    );

    expect(result.error, isNull);
    expect(result.rawResult, '{"ready":true}');
  });

  test('普通详情按海阔 parseHome 语义暴露 MY_TYPE=home', () {
    expect(
      const HikerExecutionContext(
        rule: HikerRule(
          raw: {'title': '详情类型', 'url': 'https://example.com/detail'},
        ),
        type: HikerExecutionType.detail,
        url: 'https://example.com/detail',
      ).typeName,
      'home',
    );
  });

  test('preHome 缺失 getItem 返回兼容 undefined 哨兵并完成默认值初始化', () async {
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    const rule = HikerRule(
      raw: {'title': '初始化兼容测试', 'url': 'hiker://empty'},
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.preHome,
        url: 'hiker://empty',
        scriptOverride:
            "if(getItem('模式') === 'undefined'){setItem('模式','查词');}"
            "setStrResult(getItem('模式'));",
      ),
    );

    expect(result.error, isNull);
    expect(result.rawResult, '查词');
  });

  test('batchExecute 成功回调以空字符串传入 error', () async {
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    const rule = HikerRule(
      raw: {'title': '批任务回调兼容测试', 'url': 'hiker://empty'},
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        scriptOverride:
            "let out='';"
            "be([{id:'a',param:{},func:function(){return 'ok';}}],"
            "{func:function(obj,id,error,result){"
            "out=typeof error+':'+error.toString()+':'+result;}});"
            "setStrResult(out);",
      ),
    );

    expect(result.error, isNull);
    expect(result.rawResult, 'string::ok');
  });

  test('CommonParser pdfh Text 按 Jsoup 规则折叠空白并去除首尾空白', () async {
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    const rule = HikerRule(
      raw: {'title': '空白规范化测试', 'url': 'hiker://empty'},
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        url: 'https://example.com/detail.html',
        scriptOverride: r'''
let html = '<p>标签：\t\t<span>myMusic</span>\n</p><p>  a\t b\r\nc  </p><p> \t\n </p>';
let list = pdfa(html, 'body&&p');
setStrResult(JSON.stringify({
  count: list.length,
  tag: pdfh(list[0], 'p&&Text'),
  body: pdfh(list[1], 'p&&Text'),
  blank: pdfh(list[2], 'p&&Text')
}));
''',
      ),
    );

    expect(result.error, isNull);
    expect(jsonDecode(result.rawResult as String), {
      'count': 3,
      'tag': '标签： myMusic',
      'body': 'a b c',
      'blank': '',
    });
  });

  test('输入框 onChange 返回 null 或字符串时不会清空或跳转当前页面', () async {
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    const rule = HikerRule(
      raw: {
        'title': '搜索框事件测试',
        'url': 'https://example.com/search',
        'find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(rule, store, runtime: runtime);
    const pageItems = [
      HikerItem(
        raw: {
          'title': '当前页面原有内容',
          'url': 'hiker://empty',
          'col_type': 'text_1',
        },
      ),
    ];
    HikerItem input(String onChange) => HikerItem(
      raw: {
        'title': '搜索',
        'url': 'toast://搜索',
        'col_type': 'input',
        'extra': {'onChange': onChange},
      },
    );

    controller.items.assignAll(pageItems);
    await controller.executeInputChange(input("putVar('kw', input)"), '');
    expect(controller.items.map((item) => item.title), ['当前页面原有内容']);
    expect(controller.lastActionTarget.value, isEmpty);

    await controller.executeInputChange(
      input("return 'toast://不应触发跳转';"),
      '关键词',
    );
    expect(controller.items.map((item) => item.title), ['当前页面原有内容']);
    expect(controller.lastActionTarget.value, isEmpty);
  });
}
