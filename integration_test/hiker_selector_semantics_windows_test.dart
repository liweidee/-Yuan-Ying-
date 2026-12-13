import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/t4/services/qjs_hiker_runtime_js.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Hiker CommonParser 与 HtmlParser 选择器语义分离正确', (tester) async {
    final qjsLibrary = Platform.environment['HIKER_QJS_LIB'];
    expect(qjsLibrary, isNotNull);
    expect(File(qjsLibrary!).existsSync(), isTrue, reason: qjsLibrary);
    final temp = await Directory.systemTemp.createTemp('hiker_selector_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: temp);
    addTearDown(() async {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    const rule = HikerRule(
      raw: {
        'title': '选择器语义自检',
        'url': 'hiker://empty',
        'find_rule':
            'js:\n$_selectorProbe\n'
            r'''
setResult([{
  title: failed.length ? failed.join(',') : 'ok',
  desc: JSON.stringify({checks: checks, failed: failed}),
  col_type: 'text_1'
}]);
''',
      },
    );
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: qjsLibrary,
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
      ),
    );

    debugPrint('[HikerSelector] qjs finished');
    expect(result.error, isNull, reason: result.error);
    debugPrint('[HikerSelector] ${result.items.single.desc}');
    expect(result.items.single.title, 'ok');
    final qjsChecks =
        (jsonDecode(result.items.single.desc) as Map)['checks'] as Map;
    expect(qjsChecks, isNotEmpty);
    expect(qjsChecks.values.every((value) => value == true), isTrue);

    if (Platform.environment['HIKER_SELECTOR_QJS_ONLY'] == '1') return;
    debugPrint('[HikerSelector] flutter_js starting');
    final flutterJs = getJavascriptRuntime();
    addTearDown(flutterJs.dispose);
    final cheerioFile = File(
      _projectPath('assets/js/lib/cheerio.min.js'),
    );
    expect(cheerioFile.existsSync(), isTrue, reason: cheerioFile.path);
    final loaded = flutterJs.evaluate(
      '${await cheerioFile.readAsString()}\n$qjsHikerHtmlParserJs',
      sourceUrl: 'hiker-selector-loader.js',
    );
    debugPrint('[HikerSelector] flutter_js parser loaded');
    expect(loaded.isError, isFalse, reason: loaded.stringResult);
    final flutterResult = flutterJs.evaluate(
      '$_selectorProbe\n'
      'JSON.stringify({checks: checks, failed: failed});',
      sourceUrl: 'hiker-selector-probe.js',
    );
    debugPrint('[HikerSelector] flutter_js probe finished');
    expect(flutterResult.isError, isFalse, reason: flutterResult.stringResult);
    debugPrint('[HikerSelector] flutter_js ${flutterResult.stringResult}');
    final flutterPayload = jsonDecode(flutterResult.stringResult) as Map;
    final flutterChecks = flutterPayload['checks'] as Map;
    expect(flutterChecks, isNotEmpty);
    expect(flutterChecks.values.every((value) => value == true), isTrue);
    expect(flutterChecks, equals(qjsChecks));

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.html;
      if (request.uri.path == '/search') {
        request.response.write('''
<html><body><div id="search">
<article class="item"><a href="/detail/1">搜索一</a>
<p class="desc">搜索描述</p><p class="content">搜索正文</p>
<img src="/search.jpg"></article>
</div></body></html>
''');
      } else {
        request.response.write('''
<html><body><div id="list">
<article class="item"><a href="/detail/1" title="条目一">
<img src="/one.jpg"></a><h3 class="title">Name 一</h3>
<p class="desc">描述一</p></article>
<article class="item"><a href="/detail/2" title="条目二">
<img src="two.jpg"></a><h3 class="title">Name 二</h3>
<p class="desc">描述二</p></article>
</div></body></html>
''');
      }
      await request.response.close();
    });
    final baseUrl = 'http://${server.address.host}:${server.port}';
    final selectorHomeRule = HikerRule(
      raw: {
        'title': '通用选择器规则字段自检',
        'url': baseUrl,
        'col_type': 'text_1',
        'find_rule':
            'body&&#list&&article.item;'
            "'前缀：'+.title&&Text!Name;"
            'img&&src;.desc&&Text;a&&href;text_1',
        'searchFind':
            'body&&#search&&article.item;'
            'a&&Text;a&&href;.desc&&Text;.content&&Text;img&&src',
      },
    );
    final selectorHome = await runtime.execute(
      HikerExecutionContext(
        rule: selectorHomeRule,
        type: HikerExecutionType.home,
        url: '$baseUrl/list',
      ),
    );
    expect(selectorHome.error, isNull, reason: selectorHome.error);
    expect(selectorHome.items.map((item) => item.title), [
      '前缀： 一',
      '前缀： 二',
    ]);
    expect(selectorHome.items.first.pic, '$baseUrl/one.jpg');
    expect(selectorHome.items.first.desc, '描述一');
    expect(selectorHome.items.first.url, '$baseUrl/detail/1');
    expect(selectorHome.items[1].pic, '$baseUrl/two.jpg');

    final selectorSearch = await runtime.execute(
      HikerExecutionContext(
        rule: selectorHomeRule,
        type: HikerExecutionType.search,
        url: '$baseUrl/search?wd=test',
        keyword: 'test',
      ),
    );
    expect(selectorSearch.error, isNull, reason: selectorSearch.error);
    expect(selectorSearch.items.single.title, '搜索一');
    expect(selectorSearch.items.single.desc, '搜索描述');
    expect(selectorSearch.items.single.content, '搜索正文');
    expect(selectorSearch.items.single.pic, '$baseUrl/search.jpg');
  });
}

const String _selectorProbe = r'''
var html=`<div id="list" data-code="a?b"><ul class="items">
<li class="item" data-code="a?b"><a href="/a" title="A$http://title.example/x"><img data-src="/a.jpg"></a><span>One</span><em>E1</em></li>
<li class="item ad"><a href="//cdn.example/b" title="B"><img src="//cdn.example/b.jpg"></a><span>Two</span><em>E2</em></li>
<li class="item"><a href="?c" title="C"><img data-original="/c.jpg"></a><span>Three</span><em>E3</em></li>
<li class="item"><a href="magnet:?x" title="D"><img data-src="/d.jpg"></a><span>Four</span><em>E4</em></li>
</ul><script>ignored-one</script><script>ignored-one</script></div>`;
var checks={};
checks.commonOr=pdfh(html,'#missing||#list&&.item,1&&a&&title')==='B';
checks.fallbackSelector=pdfh(html,'#list&&img||.lazyload&&data-src||data-original')==='/a.jpg';
checks.range=pdfa(html,'#list&&.item,1:3').length===2;
checks.rangeOpenEnd=pdfa(html,'#list&&.item,2:').length===2;
checks.rangeNegativeEnd=pdfa(html,'#list&&.item,1:-1').length===2;
checks.invalidSingleIndex=pdfa(html,'#list&&.item,1').length===0;
checks.orUnion=pdfa(html,'#list&&.item||.ad').length===5;
checks.relativeNoBase=pdfh(html,'#list&&.item&&a&&href')==='/a';
checks.joinBase=pd(html,'#list&&.item,1&&a&&href','https://site.example/dir/page')==='https://cdn.example/b';
checks.protocolRelative=pd(html,'#list&&.item,1&&a&&href','https://site.example/dir/page')==='https://cdn.example/b';
checks.queryRelative=pd(html,'#list&&.item,2&&a&&href','https://site.example/dir/page')==='https://site.example/dir/page?c';
checks.attrNo=pd(html,'#list&&.item&&a&&AttrNohref','https://site.example/dir/page')==='https://site.example/a';
checks.attrYes=pd(html,'#list&&.item&&a&&AttrYeshref','https://site.example/dir/page')==='https://site.example/a';
checks.attrPlain=pdfh(html,'#list&&.item&&a&&Attrtitle')==='http://title.example/x';
checks.urlTextExtraction=pdfh(html,'#list&&.item&&a&&title')==='http://title.example/x';
checks.jsRule=pd(html,'#list&&.item&&a&&href.js:"https://x/"+input','')==='https://x//a';
checks.jsCompletion=pd(html,'#list&&.item&&a&&href.js:var x=input; x+"!"','')==='/a!';
checks.jsReturn=pd(html,'#list&&.item&&a&&href.js:return "https://return/"+input','')==='https://return//a';
checks.jsThrowFallback=pd(html,'#list&&.item&&a&&href.js:throw new Error("boom")','')==='/a';
checks.negativeIndex=pdfh(html,'#list&&.item,-1&&span&&Text')==='Four';
checks.conflictSelector=pdfh(html,'#list&&li[data-code="a？？b"]&&span&&Text')==='One';
var excludeResult=pdfa(html,'body--script&&#list&&.item');
checks.exclude=excludeResult.length===4;
checks.textNoFieldRemoval=pdfh(html,'#list&&.item&&span&&Text!One')==='One';
checks.legacy=typeof _pdfh==='function'&&_pdfh(html,'#list&&.item&&span&&Text')==='One';
checks.legacyList=_pdfa(html,'#list&&.item').length===4;
checks.legacyLast=_pdfh(html,'#list&&.item:eq(-1)&&span&&Text')==='Four';
checks.legacyExclude=_pdfh(html,'#list&&a--span&&title')==='A$http://title.example/x';
checks.legacyJoin=_pd(html,'#list&&.item&&a&&href','https://legacy.example/dir/page')==='https://legacy.example/a';
checks.legacyPdfl=_pdfl(html,'#list&&.item','span&&Text','a&&href','https://legacy.example/dir/page').join('|')==='One$https://legacy.example/a|Two$https://cdn.example/b|Three$https://legacy.example/dir/page?c|Four$magnet:?x';
checks.parseDomAlias=parseDom(html,'#list&&.item&&a&&title')==='http://title.example/x';
checks.parseDomForHtmlAlias=parseDomForHtml(html,'#list&&.item&&span&&Text')==='One';
checks.parseDomForArrayAlias=parseDomForArray(html,'#list&&.item').length===4;
var fieldTextValue=__hikerCommonTextForItem('<h3 class="title">Name One</h3>', "'P:'+.title&&Text!Name");
checks.fieldTextPlus=fieldTextValue==='P: One';
checks.nonStringHtml=pdfh(123,'Text')==='';
checks.nonStringRule=pdfh(html,123)==='';
checks.nonStringArray=pdfa(null,'#list&&.item')==='';
checks.nonStringLegacy=_pdfh(false,'Text')==='';
var failed=Object.keys(checks).filter(function(key){return !checks[key];});
''';

String _projectPath(String relative) {
  var directory = Directory.current;
  while (true) {
    if (File('${directory.path}\\pubspec.yaml').existsSync()) {
      return '${directory.path}\\${relative.replaceAll('/', '\\')}';
    }
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  return '${Directory.current.path}\\${relative.replaceAll('/', '\\')}';
}
