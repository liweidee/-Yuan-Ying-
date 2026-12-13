import 'dart:convert';
import 'dart:io';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qjs_ultra/qjs_ultra.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

var _httpClientInitialized = false;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('qjs_ultra 与 flutter_js 正确执行常用 ES6 语义', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(
      libraryPath,
      isNotNull,
      reason: '未找到 qjs_ultra 的 quickjs_bridge.dll',
    );
    final qjs = QuickjsEngine.createWith(
      const JsEngineConfig(
        stackSize: 1024 * 1024,
        memoryLimit: 192 * 1024 * 1024,
        timeoutMs: 30 * 1000,
      ),
      libPath: libraryPath,
    );
    final flutterJs = getJavascriptRuntime();
    try {
      final qjsResult = qjs.evaluate(_es6SemanticProbe);
      expect(
        qjsResult.toString(),
        contains('"all":true'),
        reason: qjsResult.toString(),
      );

      final flutterResult = flutterJs.evaluate(_es6SemanticProbe);
      expect(
        flutterResult.isError,
        isFalse,
        reason: flutterResult.stringResult,
      );
      expect(
        flutterResult.stringResult,
        contains('"all":true'),
        reason: flutterResult.stringResult,
      );
    } finally {
      qjs.dispose();
      flutterJs.dispose();
    }
  });

  testWidgets('Hiker 运行时兼容降级不误改字符串、模板和正则', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(
      libraryPath,
      isNotNull,
      reason: '未找到 qjs_ultra 的 quickjs_bridge.dll',
    );
    final temp = await Directory.systemTemp.createTemp('yuanying_hiker_es6_');
    Hive.init(temp.path);
    await StorageManager.init();
    _ensureHttpClient();
    final store = await HikerRuleStore.open(root: temp);
    try {
      const rule = HikerRule(
        raw: {
          'title': 'ES6兼容降级自检',
          'url': 'hiker://empty',
          'find_rule': r'''
js:
let conflict = 'lexical';
var conflict = 'var';
function duplicate(parameter) {
  let parameter = 'body';
  return parameter;
}
const duplicateArrow = (parameter) => {
  let parameter = 'arrow';
  return parameter;
};
const literal = 'let conflict = conflict; [a,b] =>';
const template = `let conflict = conflict; [a,b] =>`;
const pattern = /let conflict=conflict|([a,b]\s*=>)/g;
const expected = 'let conflict = conflict; [a,b] =>';
const ok = conflict === 'var' &&
  duplicate('argument') === 'body' &&
  duplicateArrow('argument') === 'arrow' &&
  literal === expected &&
  template === expected &&
  pattern.test('let conflict=conflict');
setResult([{
  title: ok ? 'ok' : 'bad',
  desc: JSON.stringify({literal: literal, template: template}),
  col_type: 'text_1'
}]);
''',
        },
      );
      final result =
          await HikerRuntimeService(
            store,
            libraryPathOverride: libraryPath,
          ).execute(
            const HikerExecutionContext(
              rule: rule,
              type: HikerExecutionType.home,
              url: 'hiker://empty',
            ),
          );

      expect(result.error, isNull, reason: result.error);
      expect(result.items.single.title, 'ok');
      expect(
        jsonDecode(result.items.single.desc) as Map,
        containsPair('literal', 'let conflict = conflict; [a,b] =>'),
      );
      expect(
        jsonDecode(result.items.single.desc) as Map,
        containsPair('template', 'let conflict = conflict; [a,b] =>'),
      );
    } finally {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  });

  testWidgets('Hiker Rhino E4X XML 语法可执行', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull);
    final temp = await Directory.systemTemp.createTemp('yuanying_hiker_e4x_');
    Hive.init(temp.path);
    await StorageManager.init();
    _ensureHttpClient();
    final store = await HikerRuleStore.open(root: temp);
    try {
      final e4xSource = await rootBundle.loadString(
        'assets/hiker/e4x_shim.js',
      );
      final webSource = await rootBundle.loadString(
        'assets/hiker/web_compat.js',
      );
      final flutterRuntime = getJavascriptRuntime();
      try {
        final compatibility = flutterRuntime.evaluate(
          '$e4xSource\n$webSource\n'
          "var xml = new XML('<root><video id=\"7\"><name>引擎自检</name></video></root>');"
          "var name = xml.video.name.toString();"
          "var text = new TextDecoder('utf-8').decode("
          "new TextEncoder().encode('中文'));"
          "JSON.stringify({name:name,text:text,url:new URL("
          "'https://example.com/a?q=1').searchParams.get('q')});",
        );
        expect(
          compatibility.isError,
          isFalse,
          reason: compatibility.stringResult,
        );
        expect(compatibility.stringResult, contains('"name":"引擎自检"'));
        expect(compatibility.stringResult, contains('"text":"中文"'));
        expect(compatibility.stringResult, contains('"url":"1"'));
      } finally {
        flutterRuntime.dispose();
      }
      const rule = HikerRule(
        raw: {
          'title': 'E4X兼容自检',
          'url': 'hiker://empty',
          'find_rule': r'''
js:
var xml = new XML('<root><list><video id="1"><name>甲</name></video><video id="2"><name>乙</name></video></list></root>');
var d = [];
for each (let item in xml.list.video) {
  d.push({
    title: item.name.toString(),
    desc: item.@id,
    col_type: 'text_1'
  });
}
setResult(d);
''',
        },
      );
      final result =
          await HikerRuntimeService(
            store,
            libraryPathOverride: libraryPath,
          ).execute(
            const HikerExecutionContext(
              rule: rule,
              type: HikerExecutionType.home,
              url: 'hiker://empty',
            ),
          );

      expect(result.error, isNull, reason: result.error);
      expect(result.items.map((item) => item.title), ['甲', '乙']);
      expect(result.items.map((item) => item.desc), ['1', '2']);
    } finally {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  });
}

void _ensureHttpClient() {
  if (_httpClientInitialized) return;
  HttpClientFactory.init();
  _httpClientInitialized = true;
}

const _es6SemanticProbe = r'''
(() => {
  const result = {};
  {
    let blockValue = 1;
    const blockFixed = 2;
    result.blockScope = blockValue + blockFixed === 3;
  }
  const arrow = (first = 3, ...rest) =>
    first + rest.reduce((sum, value) => sum + value, 0);
  result.arrowDefaultsRest = arrow(4, 5, 6) === 15;
  const [head, ...tail] = [1, 2, 3];
  const {value: nested, missing = {fallback: 9}} =
    {value: 4, missing: undefined};
  result.arrayDestructure = head === 1 && tail.join(',') === '2,3';
  result.objectDestructure = nested === 4 && missing.fallback === 9;
  const merged = {...{first: 1}, second: 2};
  const spread = [0, ...tail];
  result.spread = merged.first + merged.second === 3 &&
    spread.join(',') === '0,2,3';
  let total = 0;
  for (const item of [1, 2, 3]) total += item;
  result.forOf = total === 6;
  class Base {
    constructor(value) { this.value = value; }
    read() { return this.value; }
  }
  class Derived extends Base {
    read() { return super.read() + 1; }
  }
  result.classSyntax = new Derived(4).read() === 5;
  function* numbers() { yield 1; yield 2; }
  result.generator = [...numbers()].join(',') === '1,2';
  const maybe = null;
  result.optionalAndNullish = (maybe?.item?.value ?? 'fallback') === 'fallback';
  result.templateLiteral = `sum=${total}` === 'sum=6';
  const pending = (async () => await Promise.resolve(7))();
  result.asyncAwait = pending && typeof pending.then === 'function';
  result.promise = typeof Promise.resolve(1).then === 'function';
  return JSON.stringify({
    all: Object.keys(result).every(key => result[key] === true),
    result: result
  });
})()
''';

String? _qjsLibraryPath() {
  final explicit = Platform.environment['HIKER_QJS_LIB'];
  if (explicit != null && File(explicit).existsSync()) return explicit;
  final appData = Platform.environment['APPDATA'];
  if (appData == null) return null;
  final root = Directory('$appData\\com.example\\yuanying\\plugins\\qjs-win');
  if (!root.existsSync()) return null;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is File &&
        entity.path.toLowerCase().endsWith('quickjs_bridge.dll')) {
      return entity.path;
    }
  }
  return null;
}
