import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late HikerRuleStore store;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('yuanying_hiker_contract_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    store = await HikerRuleStore.open(root: temp);
  });

  tearDownAll(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets('Windows qjs_ultra 对齐官方全局变量、别名与常用 API', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker契约自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var ua = JSON.parse(getUaObject());
eval(getCryptoJS());
var encrypted = aesEncode('key', 'hello');
var ok = [
  MY_UA && typeof MY_UA === 'object',
  MY_NAME === '海阔视界',
  MY_DIR === 'book/1',
  MY_INDEX === 3,
  FROM_HISTORY === true,
  MY_TICKET !== MY_RULE.title,
  typeof \$\$\$ === 'function',
  \$\$\$.toString() === '\$\$\$',
  \$\$\$('https://example.com').lazyRule(function(value) {
    return value;
  }, 'ok').indexOf('@lazyRule=.js:') >= 0,
  getColTypes().length === 55,
  getJsPlugin().length > 1000,
  getJsLazyPlugin().length > 1000,
  ua.mobileUa === MOBILE_UA,
  ua.pcUa === PC_UA,
  isLogin() === true,
  decodeStr('%E4%B8%AD%E6%96%87') === '中文',
  base64Encode('中文') === '5Lit5paH',
  base64Decode('5Lit5paH') === '中文',
  md5('abc') === '900150983cd24fb0d6963f7d28e17f72',
  aesDecode('key', encrypted) === 'hello',
  (function() {
    var cipher = CryptoJS.DES.encrypt(
      'des-ok', '12345678', {mode: CryptoJS.mode.ECB}
    ).toString();
    return CryptoJS.DES.decrypt(
      cipher, '12345678', {mode: CryptoJS.mode.ECB}
    ).toString(CryptoJS.enc.Utf8) === 'des-ok';
  })(),
  (function() {
    var key = '123456789012345678901234';
    var cipher = CryptoJS.TripleDES.encrypt(
      '3des-ok', key, {mode: CryptoJS.mode.ECB}
    ).toString();
    return CryptoJS.TripleDES.decrypt(
      cipher, key, {mode: CryptoJS.mode.ECB}
    ).toString(CryptoJS.enc.Utf8) === '3des-ok';
  })(),
  CryptoJS.SHA256('abc').toString(CryptoJS.enc.Hex) ===
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  xpath('<div id="x">hello</div>', '//*[@id="x"]', 'string') === 'hello'
];
setResult([{
  title: ok.every(Boolean) ? 'ok' : ok.join(','),
  desc: getColTypes().join(','),
  col_type: 'text_1'
}]);
''',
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
        params: {'dir': 'book/1', 'index': 3},
        fromHistory: true,
      ),
    );

    expect(result.error, isNull, reason: result.error);
    expect(result.items.single.title, 'ok');
    expect(result.items.single.desc.split(','), hasLength(55));
  });

  testWidgets('Windows 区分顶层 require、requirejs 并提前注入 Java shim', (
    tester,
  ) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker Require作用域自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'scope',
            'rule':
                "js: let __topScopeValue = 'top-ok'; "
                'const getBaseParse = () => __topScopeValue;',
          },
          {
            'path': 'common',
            'rule': "js: module.exports = {value: 'common-ok'};",
          },
          {
            'path': 'duplicate-local',
            'rule':
                "js: function duplicateLocal(z){ let z = 'local-ok'; "
                'return z; }',
          },
          {
            'path': 'duplicate-common',
            'rule':
                "js: module.exports = {value: (function(z){ "
                "let z = 'common-dup-ok'; return z; })('x')};",
          },
        ],
        'find_rule': '''
js:
require('hiker://page/scope');
require('hiker://page/duplicate-local');
var common = requirejs('common');
var duplicateCommon = requirejs('duplicate-common');
var javaText = new java.lang.String('java-ok').toString();
setResult([{
  title: getBaseParse() + '|' + duplicateLocal('x') + '|' +
    common.value + '|' + duplicateCommon.value + '|' + javaText,
  col_type: 'text_1'
}]);
''',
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
    expect(
      result.items.single.title,
      'top-ok|local-ok|common-ok|common-dup-ok|java-ok',
    );
  });

  testWidgets('Windows eval 页面规则时兼容 Hiker 的 js: 前缀', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker Eval前缀自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'prefixed',
            'rule':
                "js: let prefixedValue = 'eval-ok'; "
                "setResult([{title: prefixedValue, col_type: 'text_1'}]);",
          },
        ],
        'find_rule':
            "js: eval(JSON.parse(fetch('hiker://page/prefixed')).rule);",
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
    expect(result.items.single.title, 'eval-ok');
  });

  testWidgets('Windows eval 页面规则可读取外层规则变量', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker Eval作用域自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'home',
            'rule': '''
js:
let url = 网站;
setResult([{title: url, col_type: 'text_1'}]);
''',
          },
        ],
        'find_rule': '''
js:
var 网站 = 'outer-eval-ok';
eval(JSON.parse(fetch('hiker://page/home')).rule);
''',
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
    expect(result.items.single.title, 'outer-eval-ok');
  });

  testWidgets('Windows hiker://home 的 getResCode 返回规则 JSON', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    await store.writeRules([
      const HikerRule(
        raw: {
          'title': 'Hiker getResCode 样本甲',
          'url': 'hiker://empty',
          'find_rule': "js:setResult([{title: 'a', col_type: 'text_1'}]);",
        },
      ),
      const HikerRule(
        raw: {
          'title': 'Hiker getResCode 样本乙',
          'url': 'hiker://empty',
          'find_rule': "js:setResult([{title: 'b', col_type: 'text_1'}]);",
        },
      ),
    ]);
    const rule = HikerRule(
      raw: {
        'title': 'Hiker getResCode 自检',
        'url': 'hiker://home',
        'find_rule': '''
js:
var rules = JSON.parse(getResCode());
var found = rules.some(function(item) {
  return item.title === 'Hiker getResCode 样本乙';
});
setResult([{
  title: found ? 'home-res-code-ok' : 'home-res-code-empty',
  col_type: 'text_1'
}]);
''',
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
        url: 'hiker://home',
      ),
    );

    expect(result.error, isNull, reason: result.error);
    expect(result.items.single.title, 'home-res-code-ok');
  });

  testWidgets('Windows 首页脚本兼容 Rhino 的 let/var 重复声明', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker 词法降级自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
let d = [];
let state = 'false';
var state = 'compat-ok';
d.push({title: state, col_type: 'text_1'});
setResult(d);
''',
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
    expect(result.items.single.title, 'compat-ok');
  });

  testWidgets('Windows 仅设置 preResult 时仍返回首页内容', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker preResult 自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
setPreResult([{title: 'pre-result-ok', col_type: 'text_1'}]);
''',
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
    expect(result.items.single.title, 'pre-result-ok');
  });

  testWidgets('Windows 嵌套模块可读取 hiker://files 配置', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    final settings = File(
      '${store.paths.root.path}${Platform.pathSeparator}dm盒子'
      '${Platform.pathSeparator}settings.json',
    );
    await settings.parent.create(recursive: true);
    await settings.writeAsString('{"fontSize":25}', flush: true);
    const rule = HikerRule(
      raw: {
        'title': 'Hiker 嵌套模块文件自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'Main',
            'rule': "js: \$.require('homePage');",
          },
          {
            'path': 'homePage',
            'rule': '''
js:
var settings = JSON.parse(request('hiker://files/dm盒子/settings.json'));
setResult([{title: String(settings.fontSize), col_type: 'text_1'}]);
''',
          },
        ],
        'find_rule': "js: \$.require('Main');",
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
    expect(result.items.single.title, '25');
  });

  testWidgets('Windows 可跨规则加载 hiker://page 模块', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    await store.writeRules([
      const HikerRule(
        raw: {
          'title': 'Hiker 跨规则依赖样本',
          'url': 'hiker://empty',
          'pages': [
            {
              'path': 'shared',
              'rule': "js: \$.exports = {value: 'cross-rule-ok'};",
            },
          ],
        },
      ),
    ]);
    const rule = HikerRule(
      raw: {
        'title': 'Hiker 跨规则依赖调用方',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var shared = \$.require(
  'hiker://page/shared?rule=Hiker 跨规则依赖样本'
);
setResult([{title: shared.value, col_type: 'text_1'}]);
''',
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
    expect(result.items.single.title, 'cross-rule-ok');
  });

  testWidgets('Windows 原生组件重复挂载由 Flutter 接管', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker 原生宿主接管自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'NativeCarousel',
            'rule':
                "js: \$.exports = {"
                "value: 'native-ok',"
                "mount: function() { throw new Error('should-not-mount'); }"
                "};",
          },
        ],
        'find_rule': '''
js:
var native = \$.require('hiker://page/NativeCarousel');
var result = native.mount();
setResult([{
  title: result === null ? native.value : 'mount-called',
  col_type: 'text_1'
}]);
''',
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
    expect(result.items.single.title, 'native-ok');
  });

  testWidgets('Windows 模块兼容 Rhino 词法声明降级', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker Rhino词法兼容自检',
        'url': 'hiker://empty',
        'pages': [
          {
            'path': 'legacy',
            'rule': '''
function duplicate(z) {
  let t, z = z || 'duplicate-ok';
  return z;
}
function singleStatement(flag) {
  if (flag) let value = 'single-ok';
  return 'single-ok';
}
\$.exports = {duplicate: duplicate, singleStatement: singleStatement};
''',
          },
        ],
        'find_rule': '''
js:
var legacy = \$.require('hiker://page/legacy');
setResult([{
  title: legacy.duplicate('x') + '|' + legacy.singleStatement(false),
  col_type: 'text_1'
}]);
''',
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
    expect(result.items.single.title, 'x|single-ok');
  });

  testWidgets('Windows _globalMap 在规则执行间持久化', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: libraryPath,
    );
    const writeRule = HikerRule(
      raw: {
        'title': 'Hiker globalMap 写入',
        'url': 'hiker://empty',
        'find_rule': '''
js:
_globalMap.put('contract-global-map', 'map-ok');
setResult([{title: 'written', col_type: 'text_1'}]);
''',
      },
    );
    const readRule = HikerRule(
      raw: {
        'title': 'Hiker globalMap 读取',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var value = _globalMap.containsKey('contract-global-map')
  ? _globalMap.get('contract-global-map')
  : 'missing';
setResult([{title: value, col_type: 'text_1'}]);
''',
      },
    );
    final writeResult = await runtime.execute(
      const HikerExecutionContext(
        rule: writeRule,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
      ),
    );
    final readResult = await runtime.execute(
      const HikerExecutionContext(
        rule: readRule,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
      ),
    );

    expect(writeResult.error, isNull, reason: writeResult.error);
    expect(readResult.error, isNull, reason: readResult.error);
    expect(readResult.items.single.title, 'map-ok');
  });

  testWidgets('Windows JavaImporter 合并 Java 命名空间', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker JavaImporter 自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var javaScope = new JavaImporter(java.io, java.lang, java.util.Vector);
var value = '';
with (javaScope) {
  value = new String('java-import-ok').toString();
}
setResult([{title: value, col_type: 'text_1'}]);
''',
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
    expect(result.items.single.title, 'java-import-ok');
  });

  testWidgets('Windows Java GCM 与宿主 Activity 兼容', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker GCM 自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var keyBytes = new java.lang.String('0123456789abcdef').getBytes('UTF-8');
var nonce = [0,1,2,3,4,5,6,7,8,9,10,11];
var source = new java.lang.String('gcm-host-ok').getBytes('UTF-8');
var encryptor = javax.crypto.Cipher.getInstance('AES/GCM/NoPadding');
encryptor.init(
  javax.crypto.Cipher.ENCRYPT_MODE,
  new javax.crypto.spec.SecretKeySpec(keyBytes, 'AES'),
  new javax.crypto.spec.GCMParameterSpec(128, nonce)
);
var encrypted = encryptor.doFinal(source);
var decryptor = javax.crypto.Cipher.getInstance('AES/GCM/NoPadding');
decryptor.init(
  javax.crypto.Cipher.DECRYPT_MODE,
  new javax.crypto.spec.SecretKeySpec(keyBytes, 'AES'),
  new javax.crypto.spec.GCMParameterSpec(128, nonce)
);
var plain = String(new java.lang.String(decryptor.doFinal(encrypted), 'UTF-8'));
var activity = getCurrentActivity();
var hostOk = typeof activity.getClass === 'function' &&
  typeof activity.runOnUiThread === 'function' &&
  java.lang.System.identityHashCode(activity) > 0;
setResult([{title: hostOk ? plain : 'activity-missing', col_type: 'text_1'}]);
''',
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
    expect(result.items.single.title, 'gcm-host-ok');
  });

  testWidgets('Windows CryptoJS 加解密工具依赖 API 完整', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'CryptoJS 工具兼容自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
eval(getCryptoJS());
var key = CryptoJS.enc.Utf8.parse('1234567890abcdef');
var iv = CryptoJS.enc.Utf8.parse('abcdef1234567890');
var options = {
  mode: CryptoJS.mode.CBC,
  padding: CryptoJS.pad.Pkcs7,
  iv: iv
};
var encrypted = CryptoJS.AES.encrypt('aes-cbc-ok', key, options).toString();
var decrypted = CryptoJS.AES.decrypt(encrypted, key, options)
  .toString(CryptoJS.enc.Utf8);
var binary = CryptoJS.enc.Hex.parse('00ff1020');
var encodersOk =
  CryptoJS.enc.Base64.stringify(binary) === 'AP8QIA==' &&
  CryptoJS.enc.Hex.stringify(CryptoJS.enc.Base64.parse('AP8QIA==')) ===
    '00ff1020';
var hmacOk = CryptoJS.HmacSHA256(
  'The quick brown fox jumps over the lazy dog',
  'key'
).toString() ===
  'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8';
var pbkdf2Ok = CryptoJS.PBKDF2('password', 'salt', {
  keySize: 4,
  iterations: 1
}).toString() === '0c60c80f961f0e71f3a9b524af601206';
var hashesOk =
  CryptoJS.SHA224('abc').toString() ===
    '23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7' &&
  CryptoJS.SHA384('abc').toString() ===
    'cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed' +
    '8086072ba1e7cc2358baeca134c825a7' &&
  CryptoJS.SHA512('abc').toString() ===
    'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a' +
    '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f';
setResult([{
  title: (
    decrypted === 'aes-cbc-ok' &&
    encodersOk &&
    hmacOk &&
    pbkdf2Ok &&
    hashesOk
  ) ? 'crypto-tool-ok' : 'crypto-tool-failed',
  desc: [decrypted, encodersOk, hmacOk, pbkdf2Ok, hashesOk].join(','),
  col_type: 'text_1'
}]);
''',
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
    expect(result.items.single.title, 'crypto-tool-ok');
  });

  testWidgets('Windows java.nio.file 文件 API 可读写和追加', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    const rule = HikerRule(
      raw: {
        'title': 'Hiker Java文件API自检',
        'url': 'hiker://empty',
        'find_rule': '''
js:
var fileScope = new JavaImporter(
  java.nio.file, java.lang
);
var value = '';
with (fileScope) {
  var path = Paths.get('hiker://files/cache/java-shim-contract.txt');
  Files.write(
    path,
    new String('abc').getBytes(),
    StandardOpenOption.CREATE,
    StandardOpenOption.TRUNCATE_EXISTING
  );
  Files.write(
    path,
    new String('def').getBytes(),
    StandardOpenOption.APPEND
  );
  var bytes = Files.readAllBytes(path);
  value = String(new String(bytes));
  Files.delete(path);
}
setResult([{title: value, col_type: 'text_1'}]);
''',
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
    expect(result.items.single.title, 'abcdef');
  });

  testWidgets('Windows WebView fy_bridge_app 常用桥具备真实行为', (tester) async {
    Get.put<HikerRuleStore>(store, permanent: true);
    addTearDown(Get.reset);
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/bridge') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('''
<!doctype html><html><body>
<div id="box">bridge-ok</div>
<script>
setTimeout(function() {
  try {
    console.log('bridge-start:' + typeof fba);
    fba.putVar('a', 'b');
    eval(fba.getInternalJs());
    var ok = fba.getVar('a') === 'b' &&
      fba.fetch('/value') === 'network-ok' &&
      fba.parseDomForHtml('<div id="box">html-ok</div>',
        'div&&Text') === 'html-ok' &&
      JSON.parse(fba.getUrls()).length > 0 &&
      typeof fba.parseLazyRule === 'function' &&
      typeof fba.clearM3u8Ad === 'function';
    console.log('bridge-check:' + ok);
    if (typeof fba.playVideos === 'function') {
      fba.playVideos(JSON.stringify([{
        title: ok ? '网页桥线路' : '网页桥部分降级',
        url: ok
          ? 'https://cdn.example.com/bridge-ok.m3u8'
          : 'https://cdn.example.com/bridge-fail.m3u8',
        use: true
      }]));
    }
  } catch (e) {
    console.log('bridge-error:' + String(e));
    document.title = String(e);
  }
}, 350);
</script></body></html>
''');
      } else if (request.uri.path == '/value') {
        request.response.write('network-ok');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final routeProbe = _RouteProbe();
    Map<String, dynamic>? routeArguments;
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: libraryPath,
    );
    final rule = HikerRule(
      raw: {
        'title': 'WebView桥契约自检',
        'url': 'hiker://empty',
        'find_rule':
            "js:setResult([{url:${jsonEncode('http://127.0.0.1:${server.port}/bridge')},"
            "desc:'360&&list',col_type:'x5_webview_single'}])",
      },
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: HikerContentPage(rule: rule, runtime: runtime),
        builder: FlutterSmartDialog.init(),
        navigatorObservers: [routeProbe],
        getPages: [
          GetPage(
            name: AppPages.detail,
            page: () {
              routeArguments = Get.arguments as Map<String, dynamic>?;
              return const Scaffold(body: Text('WEB_BRIDGE_PLAYER'));
            },
          ),
        ],
      ),
    );
    final fullscreenWebView = find.byKey(
      const ValueKey('hiker-webview-fullscreen'),
    );
    for (var attempt = 0; attempt < 60; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (fullscreenWebView.evaluate().isNotEmpty) break;
    }
    expect(fullscreenWebView, findsOneWidget);
    final pageWidth = tester.getSize(find.byType(HikerContentPage)).width;
    expect(
      tester.getSize(fullscreenWebView).width,
      greaterThanOrEqualTo(pageWidth - 24),
    );
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (routeProbe.lastRoute == AppPages.detail) break;
    }
    expect(routeProbe.lastRoute, AppPages.detail);
    expect(
      routeArguments?['directUrl'],
      'https://cdn.example.com/bridge-ok.m3u8',
    );
  });

  testWidgets('Windows Hiker 音频接管详情且小说仍使用小程序组件', (tester) async {
    Get.put<HikerRuleStore>(store, permanent: true);
    addTearDown(Get.reset);
    Map<String, dynamic>? musicArguments;
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('HIKER_ROUTE_ROOT')),
        builder: FlutterSmartDialog.init(),
        getPages: [
          GetPage(
            name: AppPages.musicDetail,
            page: () {
              musicArguments = Get.arguments as Map<String, dynamic>?;
              return const Scaffold(body: Text('MUSIC_DETAIL_ROUTE'));
            },
          ),
        ],
      ),
    );
    final controller = HikerContentController(
      const HikerRule(
        raw: {
          'title': '详情接管自检',
          'type': 'read',
          'url': 'hiker://empty',
          'find_rule': 'js:setResult([])',
          'detail_find_rule': 'js:setResult([])',
        },
      ),
      store,
      runtime: _DetailRouterRuntime(store),
    );

    final audioRoute = controller.openUrl(
      'https://media.example.com/song.flac',
      itemTitle: '测试音频',
    );
    for (var attempt = 0; attempt < 80; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('MUSIC_DETAIL_ROUTE').evaluate().isNotEmpty) break;
    }
    expect(find.text('MUSIC_DETAIL_ROUTE'), findsOneWidget);
    final playlist = musicArguments?['directPlaylist'] as List<dynamic>?;
    expect(playlist, isNotEmpty);
    expect((playlist!.single as Map)['url'], endsWith('song.flac'));
    Get.back();
    await tester.pump();
    await tester.pump();
    await audioRoute;

    final novelController = HikerContentController(
      const HikerRule(
        raw: {
          'title': '小说组件自检',
          'type': 'read',
          'url': 'hiker://empty',
          'find_rule': 'js:setResult([])',
          'detail_find_rule': 'js:setResult([])',
        },
      ),
      store,
      runtime: _DetailRouterRuntime(store),
    );
    await novelController.openUrl(
      'https://book.example.com/1',
      itemTitle: '测试小说',
    );
    expect(
      novelController.items.map((item) => item.title),
      ['第一章', '第二章'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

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

class _RouteProbe extends NavigatorObserver {
  String? lastRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    lastRoute = route.settings.name;
    super.didPush(route, previousRoute);
  }
}

class _DetailRouterRuntime extends HikerRuntimeService {
  _DetailRouterRuntime(super.store);

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.detail) {
      return const HikerExecutionResult(
        rawResult: {'data': []},
        pageTitle: '测试小说',
        items: [
          HikerItem(
            raw: {
              'title': '第一章',
              'url': 'https://book.example.com/1',
              'col_type': 'text_1',
            },
          ),
          HikerItem(
            raw: {
              'title': '第二章',
              'url': 'https://book.example.com/2',
              'col_type': 'text_1',
            },
          ),
        ],
      );
    }
    return const HikerExecutionResult(rawResult: {'data': []}, items: []);
  }
}
