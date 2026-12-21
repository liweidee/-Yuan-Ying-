import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_dynamic_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_script_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_variables.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('聚阅子模块可直接使用 SrcJu.js 暴露的 getJuconfig', () async {
    final temp = await Directory.systemTemp.createTemp('hiker_preload_');
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    await StorageManager.init();
    HttpClientFactory.init();
    final previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousHttpOverrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final rule = HikerRule(
      raw: {
        'title': '聚阅',
        'url': 'hiker://empty',
        'preRule': '/*<\$>\n@include start\nimportGM\n@include end\n<\$>*/',
        'pages': [
          {
            'name': '全局变量',
            'path': 'importGM',
            'rule':
                'js:\$.importRequire('
                '"http://127.0.0.1:${server.port}/plugins/globalmap.js");',
          },
          {
            'name': '接口代码',
            'path': 'forward',
            'rule':
                'js:require(config.聚阅.replace(/[^/]*\$/,"")+'
                '"SrcJuMethod2.js");',
          },
          {
            'name': '云口令导入',
            'path': 'import',
            'rule':
                'js:function cloudimport(){'
                'if(!input.includes("XdfGQdw+1AZe6ajgwIxRJVgwishMfsgsQ1n0jNVgqndZKGLy9eJwlbW7FN/8uJ9a")){'
                'return "toast:云口令内容丢失";'
                '}'
                'return "hiker://page/importConfirm?rule=聚阅&from=input";'
                '}\$.exports=cloudimport();',
          },
        ],
      },
    );
    const protocolRule = HikerRule(
      raw: <String, dynamic>{
        'title': '子页协议回归',
        'url': 'hiker://empty',
        // 非 import 包装形式的 preRule 声明；页面主脚本依赖其中的 codePath。
        'preRule': 'js:var codePath="模块";',
        'pages': <Map<String, String>>[
          <String, String>{
            'name': '详情',
            'path': 'detail',
            'rule':
                'js:setStrResult(JSON.stringify({'
                'codePath:codePath,url:MY_URL,id:MY_PARAMS.id,rule:MY_PARAMS.rule'
                '}));',
          },
        ],
      },
    );
    await store.writeRules([rule, protocolRule]);

    server.listen((request) async {
      final path = request.uri.path;
      request.response.headers.contentType = ContentType(
        'application',
        'javascript',
        charset: 'utf-8',
      );
      if (path.endsWith('/SrcJu.js')) {
        request.response.add(
          utf8.encode(
            'require(config.聚阅.replace(/[^/]*\$/,"") + '
            '"SrcJuPublic.js");'
            'function yiji(){return getJuconfig();}',
          ),
        );
      } else if (path.endsWith('/SrcJuPublic.js')) {
        request.response.add(
          utf8.encode(
            // 883 的 require 在全局作用域执行源码。公共模块必须先自行补齐
            // 依赖，不能依赖宿主按 SrcJu 名称预加载。
            "if(typeof getJuconfig!=='function'){"
            'require(config.聚阅.replace(/[^/]*\$/,"")+'
            '"SrcJuMethod.js");}'
            "if(!getMyVar('SrcJu_config')){"
            'downloadPlugins();'
            "putMyVar('SrcJu_config','1');"
            '}'
            'var codePath=config.聚阅.replace(/[^/]*\$/,"");'
            'let Juconfig = getJuconfig();'
            'function selectSource(){return Juconfig;}'
            'function iconPath(){return codePath+"img/x.svg";}'
            'function readChineseEval(){'
            'eval("let 数据 = 42");return 数据;}'
            'function readYiData(){'
            'var fn=function(){return [{title:"主页数据"}];};'
            'eval("let 数据 = "+fn.toString());'
            'return 数据.call({})||[];}',
          ),
        );
      } else if (path.endsWith('/SrcJuMethod.js')) {
        request.response.add(
          utf8.encode(
            'function getJuconfig(){return "聚阅配置";}'
            'function downloadPlugins(){}',
          ),
        );
      } else if (path.endsWith('/SrcJuMethod2.js')) {
        request.response.add(
          utf8.encode(
            'let Bitmap = android.graphics.Bitmap;'
            'function findBtnF(){return "发现入口";}'
            'let exports = {findBtnF: findBtnF};'
            '\$.exports = exports;',
          ),
        );
      } else if (path.endsWith('/plugins/globalmap.js')) {
        request.response.add(
          utf8.encode(
            'var GlobalMap = _globalMap;'
            '\$.exports={GM:{clearAll:function(){return "cleared";}}};',
          ),
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final moduleUrl = 'http://127.0.0.1:${server.port}/SrcJu.js';
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
      uiActionHandler: (method, args) async {
        if (method == 'hikerPopUiSelect') {
          return jsonEncode({'index': 0});
        }
        return jsonEncode({'cancelled': true});
      },
    );
    final initialized = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride: 'initConfig(${jsonEncode({'聚阅': moduleUrl})});',
      ),
    );
    expect(initialized.error, isNull);
    final codePathProbe = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride: 'setStrResult(String(codePath));',
      ),
    );
    expect(codePathProbe.error, isNull);
    expect(
      codePathProbe.rawResult,
      'http://127.0.0.1:${server.port}/',
    );
    final first = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'require(config.聚阅);'
            'setResult([{title:yiji(),url:"hiker://empty"}]);',
      ),
    );
    expect(first.error, isNull);
    expect(first.items.single.title, '聚阅配置');

    // 第二次执行模拟点击条目：JS 引擎是新的，但 SrcJuPublic 上次写入的
    // SrcJu_config 仍在共享变量中。必须仍能拿到 getJuconfig/selectSource。
    final second = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'require(config.聚阅.replace(/[^/]*\$/,"")+'
            '"SrcJuPublic.js");'
            'setResult([{title:selectSource()+"|"+iconPath(),'
            'url:"hiker://empty"}]);',
      ),
    );
    expect(second.error, isNull);
    expect(
      second.items.single.title,
      '聚阅配置|http://127.0.0.1:${server.port}/img/x.svg',
    );

    final moduleGlobals = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'require(config.聚阅.replace(/[^/]*\$/,"")+'
            '"SrcJuPublic.js");'
            'var list=readYiData();'
            'setStrResult(String(GM.clearAll())+"|"+readChineseEval()+"|"'
            '+list.length+"|"+list[0].title);',
      ),
    );
    expect(moduleGlobals.error, isNull);
    expect(moduleGlobals.rawResult, 'cleared|42|1|主页数据');

    // Hikerurl 页面包裹层内再 require 子模块时，子模块通过 $.exports
    // 导出的对象要成为外层页面的返回值；真实“发现”按钮依赖此语义。
    final nested = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'var page = \$.require("hiker://page/forward?rule=聚阅");'
            'setResult([{title:page.findBtnF(),url:"hiker://empty"}]);',
      ),
    );
    expect(nested.error, isNull);
    expect(nested.items.single.title, '发现入口');

    final popSourceUrl = 'http://127.0.0.1:${server.port}/plugins/hikerPop.js';
    final pop = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'var hp = \$.require(${jsonEncode(popSourceUrl)});'
            'hp.setUseStartActivity(false).setNextThrottle(200);'
            'var box = new hp.ResExtraInputBox({title:"选择"});'
            'box.setDefaultValue("聚阅配置");'
            'setStrResult(JSON.stringify({'
            'section:typeof hp.FlexMenuBottom.FlexSection,'
            'title:box.title,value:box.getDefaultValue(),'
            'biometric:hp.canBiometric()}));',
      ),
    );
    expect(pop.error, isNull);
    expect(jsonDecode(pop.rawResult as String), {
      'section': 'function',
      'title': '选择',
      'value': '聚阅配置',
      'biometric': 1,
    });

    final deferredPopup = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'var hp = \$.require(${jsonEncode(popSourceUrl)});'
            'var pop = hp.selectBottomResIcon({'
            'iconList:[{title:"测试源"}],'
            'click:function(item,index,manage){'
            'pop.dismiss();setStrResult("picked:"+item.title+":"+index);'
            '}});',
      ),
    );
    expect(deferredPopup.error, isNull);
    expect(deferredPopup.rawResult, 'picked:测试源:0');

    final settingMenu = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'var hp = \$.require(${jsonEncode(popSourceUrl)});'
            'var Item = hp.selectBottomSettingMenu.SettingItem;'
            'var menu = hp.selectBottomSettingMenu({options:[Item("分组","A")],'
            'click:function(title,item,change){'
            'item.setDesc("B");change();'
            'setStrResult(title+"|"+item.getDesc());'
            '}});',
      ),
    );
    expect(settingMenu.error, isNull);
    expect(settingMenu.rawResult, '分组|B');

    final compressed = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride: r'''
var text = '聚阅接口-压缩往返';
var output = new java.io.ByteArrayOutputStream();
var gzip = new java.util.zip.GZIPOutputStream(output);
gzip.write(new java.lang.String(text).getBytes('UTF-8'));
gzip.close();
var encoded = java.util.Base64.getEncoder().encodeToString(output.toByteArray());
var input = new java.io.ByteArrayInputStream(
  java.util.Base64.getDecoder().decode(encoded));
var inflated = new java.util.zip.GZIPInputStream(input);
var buffer = java.lang.reflect.Array.newInstance(java.lang.Byte.TYPE, 1024);
var plain = new java.io.ByteArrayOutputStream();
var count;
while ((count = inflated.read(buffer)) != -1) {
  plain.write(buffer, 0, count);
}
inflated.close();
setStrResult(String(new java.lang.String(plain.toByteArray(), 'UTF-8')));
''',
      ),
    );
    expect(compressed.error, isNull);
    expect(compressed.rawResult, '聚阅接口-压缩往返');

    final activity = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'setStrResult(String('
            'getCurrentActivity().getResources().getConfiguration().uiMode'
            '===android.content.res.Configuration.UI_MODE_NIGHT_NO));',
      ),
    );
    expect(activity.error, isNull);
    expect(activity.rawResult, 'true');

    final javaValues = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride:
            'var map = new java.util.HashMap();'
            'map.put("number", new java.lang.Double("1.5"));'
            'map.put("flag", new java.lang.Boolean("true"));'
            'setStrResult(String(map.containsKey("number"))+'
            '"|"+String(map.get("flag") != null)+'
            '"|"+String(map.size()));',
      ),
    );
    expect(javaValues.error, isNull);
    expect(javaValues.rawResult, 'true|true|2');

    const token =
        r'云口令：聚阅接口￥XdfGQdw+1AZe6ajgwIxRJVgwishMfsgsQ1n0jNVgqndZKGLy9eJwlbW7FN/8uJ9a￥2k动漫(云6)'
        '@import=js:\$.require("hiker://page/import?rule=聚阅");';
    final imported = await HikerImportScriptService(
      store,
      runtimeFactory: () => runtime,
    ).execute(token);
    expect(imported.error, isNull);
    expect(imported.handoff?.ruleTitle, '聚阅');
    expect(
      imported.handoff?.url,
      'hiker://page/importConfirm?rule=聚阅&from=input',
    );

    // @rule 卡片与 @lazyRule 都必须保留原小程序的 preRule。否则 goPreRule
    // 不再导入 globalmap，详情回调会在 getJuconfig/GM 处失败，而且错误会
    // 留下首页 items、只把标题改成卡片名（截图中的错位页面）。
    final detailController = HikerContentController(
      rule,
      store,
      runtime: runtime,
    );
    await detailController.openItem(
      const HikerItem(
        raw: {
          'title': '详情卡片',
          'col_type': 'movie_3',
          'url':
              'hiker://empty#immersiveTheme#@rule=js:(() => {'
              'var cleared=GM.clearAll();'
              'setResult([{title:"详情已加载",url:"hiker://empty"}]);'
              '})()',
        },
      ),
    );
    expect(detailController.error.value, isEmpty);
    expect(detailController.items.single.title, '详情已加载');
    expect(detailController.title.value, '详情卡片');

    // 默认主题的收藏卡片直接进入 flutter_js 执行。HTML 标签里的 `<`
    // 不能携带反斜杠，否则 iOS JavaScriptCore 会把文案错误渲染成“珍藏”。
    final defaultTheme = HikerHomeTheme.builtInDefault();
    final collectionModule = defaultTheme.modules.firstWhere(
      (module) => module.name == '收藏卡片',
    );
    final collectionFields = await HikerHomeDynamicService(runtime)
        .evaluateBatch(defaultTheme, [
          HikerHomeDynamicTask(
            module: collectionModule,
            order: 0,
            resolveFields: true,
            deferUrl: true,
          ),
        ]);
    expect(collectionFields.error, isNull);
    final collectionTitle =
        collectionFields.entries.single.fields['title'] ?? '';
    expect(collectionTitle, startsWith('““””我的收藏\n\n<small>'));
    expect(collectionTitle, endsWith('条珍藏</small>'));
    expect(collectionTitle, isNot(contains(r'\')));
    expect(collectionTitle, isNot(contains('\u0000')));

    // 子页也必须像 883 临时规则一样继承父 preRule。此前独立 preRule 已跑
    // 完，但主页面是另一个 JS 引擎实例，codePath 因此在真实云口令页报错。
    final protocolController = HikerContentController(
      protocolRule,
      store,
      runtime: runtime,
    );
    await protocolController.openUrl(
      'hiker://page/detail?rule=子页协议回归&id=abc%2F123#immersiveTheme#',
    );
    expect(protocolController.error.value, isEmpty);
    expect(protocolController.pageRule?.path, 'detail');
    final protocolPayload =
        jsonDecode(protocolController.items.single.title)
            as Map<String, dynamic>;
    expect(protocolPayload, <String, dynamic>{
      'codePath': '模块',
      'url': 'hiker://page/detail?rule=子页协议回归&id=abc%2F123',
      'id': 'abc/123',
      'rule': '子页协议回归',
    });

    HikerRuntimeVariables.clearAll();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });
}
