import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const String _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');
const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('加解密工具真实规则 AES、编码与哈希链路', (tester) async {
    final hiveRoot = _hiveRootDefine.isNotEmpty
        ? _hiveRootDefine
        : Platform.environment['HIKER_ACTUAL_HIVE_ROOT'] ?? '';
    final dataRoot = _dataRootDefine.isNotEmpty
        ? _dataRootDefine
        : Platform.environment['HIKER_ACTUAL_DATA_ROOT'] ?? '';
    final qjsLibrary = _qjsLibraryDefine.isNotEmpty
        ? _qjsLibraryDefine
        : Platform.environment['HIKER_QJS_LIB'] ?? '';
    expect(hiveRoot, isNotEmpty);
    expect(dataRoot, isNotEmpty);
    expect(File(qjsLibrary).existsSync(), isTrue, reason: qjsLibrary);

    final temp = await Directory.systemTemp.createTemp('hiker_crypto_tool_');
    final hiveCopy = Directory(path.join(temp.path, 'hive'));
    final dataCopy = Directory(path.join(temp.path, 'data'));
    await _copyHiveFiles(Directory(hiveRoot), hiveCopy);
    await _copyDirectory(Directory(dataRoot), dataCopy);
    Hive.init(hiveCopy.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: dataCopy);
    Get.put<HikerRuleStore>(store, permanent: true);
    addTearDown(() async {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final rule = store.allRules.firstWhere((item) => item.title == '加解密工具');
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: qjsLibrary,
    );
    final controller = HikerContentController(rule, store, runtime: runtime);
    await controller.refreshPage();
    final categoryMatches = controller.items
        .where((item) => item.title.contains('加密/解密'))
        .toList(growable: false);
    expect(categoryMatches, isNotEmpty);
    final category = categoryMatches.first;
    await controller.openItem(category);
    final symmetric = controller.items.firstWhere(
      (item) => item.title.contains('对称加密'),
      orElse: () => throw StateError('加解密工具缺少对称加密分类'),
    );
    await controller.openItem(symmetric);
    final aes = controller.items.firstWhere(
      (item) => item.title.contains('AES') && item.colType == 'scroll_button',
      orElse: () => throw StateError('加解密工具缺少 AES 分类'),
    );
    await controller.openItem(aes);
    final plain = controller.items.firstWhere(
      (item) => item.title.trim() == '加密' && item.colType == 'input',
      orElse: () => throw StateError('AES 页面缺少明文输入框'),
    );
    final cipher = controller.items.firstWhere(
      (item) => item.title.trim() == '解密' && item.colType == 'input',
      orElse: () => throw StateError('AES 页面缺少密文输入框'),
    );
    final key = controller.items.firstWhere(
      (item) => item.title.trim() == '随机 key',
      orElse: () => throw StateError('AES 页面缺少 key 输入框'),
    );
    final iv = controller.items.firstWhere(
      (item) => item.title.trim() == '随机 iv',
      orElse: () => throw StateError('AES 页面缺少 iv 输入框'),
    );
    await controller.executeInputChange(key, '1234567890abcdef');
    await controller.executeInputChange(iv, 'abcdef1234567890');
    await controller.executeInput(plain, 'hiker-ui');
    final encryptedValue = controller.items
        .firstWhere(
          (item) => item.title.trim() == '解密' && item.colType == 'input',
        )
        .extra
        .defaultValue;
    expect(encryptedValue, isNotEmpty);
    await controller.executeInputChange(plain, '');
    await controller.executeInput(cipher, encryptedValue);
    expect(
      controller.items
          .firstWhere(
            (item) => item.title.trim() == '加密' && item.colType == 'input',
          )
          .extra
          .defaultValue,
      'hiker-ui',
    );

    await controller.executeInputChange(plain, 'hiker-ui-visible');
    await controller.executeInput(plain, 'hiker-ui-visible');
    final visibleCipher = controller.items
        .firstWhere(
          (item) => item.title.trim() == '解密' && item.colType == 'input',
        )
        .extra
        .defaultValue;
    expect(visibleCipher, isNotEmpty);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Obx(
            () => SingleChildScrollView(
              child: HikerListRenderer(
                items: controller.items,
                revision: controller.pageRevision.value,
                forceSyncRevision: controller.inputCommitRevision.value,
                onOpen: controller.openItem,
                onInput: controller.executeInput,
                onInputChange: controller.executeInputChange,
                onLoadMore: controller.loadNextPage,
                onLongAction: controller.executeLongAction,
                onOpenUrl: controller.openUrl,
                onWebPlayback: controller.openWebPlayback,
                onWebRule: controller.openWebRule,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final plainField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.controller?.text == 'hiker-ui-visible',
    );
    expect(plainField, findsOneWidget);
    await tester.enterText(plainField, '');
    await tester.pump();

    final currentCipher = controller.items.firstWhere(
      (item) => item.title.trim() == '解密' && item.colType == 'input',
    );
    await controller.executeInput(currentCipher, visibleCipher);
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.controller?.text == 'hiker-ui-visible',
      ),
      findsOneWidget,
    );

    final result = await runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.home,
        url: rule.url,
        scriptOverride: r'''
var checks=[];
function add(name,value){checks.push(name+'='+String(value));}
function aesRoundTrip(type,key,iv,text,mode){
  var C=$.require('hiker://page/aes?rule=加解密工具');
  C.config.type.set(type);
  C.config.mode.set(mode||'CBC');
  C.config.pad.set('Pkcs7');
  C.config.key.set(key);
  C.config.iv.set(iv);
  if(type==='AES'){
    C.config.blockSize.set(
      key.length===24?'AES-192':key.length===32?'AES-256':'AES-128'
    );
  }
  C.config.keyEncodeType.set('UTF-8');
  C.config.ivEncodeType.set('UTF-8');
  C.config.encode.set('Base64');
  C.checkKey({});
  C.checkIv({});
  var encrypted=C.encryptor({decText:text});
  var decrypted=C.decryptor({encText:encrypted});
  return decrypted;
}
try{
  add('aes',aesRoundTrip('AES','1234567890abcdef','abcdef1234567890','hiker-aes'));
  add('aesModes',[
    aesRoundTrip('AES','1234567890abcdef','abcdef1234567890','aes-cbc','CBC'),
    aesRoundTrip('AES','1234567890abcdef','','aes-ecb','ECB'),
    aesRoundTrip('AES','1234567890abcdef','abcdef1234567890','aes-cfb','CFB'),
    aesRoundTrip('AES','1234567890abcdef','abcdef1234567890','aes-ctr','CTR'),
    aesRoundTrip('AES','1234567890abcdef','abcdef1234567890','aes-ofb','OFB')
  ].join('|')==='aes-cbc|aes-ecb|aes-cfb|aes-ctr|aes-ofb');
  add('aes192',aesRoundTrip('AES','1234567890abcdef12345678','abcdef1234567890','aes-192'));
  add('aes256',aesRoundTrip('AES','1234567890abcdef1234567890abcdef','abcdef1234567890','aes-256'));
  add('des',aesRoundTrip('DES','12345678','abcdefgh','hiker-des'));
  add('3des',aesRoundTrip('3DES','1234567890abcdef','abcdefgh','hiker-3des'));
}catch(e){add('aesErr',e);}
try{
  var B=$.require('hiker://page/base64?rule=加解密工具').base64;
  var Hx=$.require('hiker://page/hex?rule=加解密工具').hex;
  var U=$.require('hiker://page/unicode?rule=加解密工具').unicode;
  var URI=$.require('hiker://page/uri?rule=加解密工具').uri;
  var UIC=$.require('hiker://page/uricomponent?rule=加解密工具').uricomponent;
  var A=$.require('hiker://page/ascii?rule=加解密工具').ascii;
  var b=B.encode({decText:'源影加解密'});
  var h=Hx.encode({decText:'源影加解密'});
  var u=U.encode({decText:'源影'});
  var uriRaw='https://example.com/a b?x=1';
  var uri=URI.encode({decText:uriRaw});
  var uic=UIC.encode({decText:'a b&c'});
  var asc=A.encode({decText:'AB'});
  add('encoders',
    B.decode({encText:b})==='源影加解密' &&
    Hx.decode({encText:h})==='源影加解密' &&
    U.decode({encText:u})==='源影' &&
    URI.decode({encText:uri})===uriRaw &&
    UIC.decode({encText:uic})==='a b&c' &&
    A.decode({encText:asc})==='AB');
  var privateEncrypted=getPrivateJS('"private-ok"');
  var privateSource=evalPrivateJS(privateEncrypted,function(source){return source;});
  add('privateSource',privateSource);
  add('privateJS',privateSource==='"private-ok"');
}catch(e){add('encoderErr',e);}
try{
  var H=$.require('hiker://page/hashalgorithm?rule=加解密工具');
  H.config.type.set('SHA-256');
  H.config.text.set('abc');
  add('sha256',H.hash());
  H.config.type.set('HMAC-SHA256');
  H.config.key.set('key');
  H.config.text.set('The quick brown fox jumps over the lazy dog');
  add('hmac',H.hash());
  H.config.type.set('PBKDF2');
  H.config.text.set('password');
  H.config.salt.set('salt');
  H.config.iterations.set('1');
  H.config.keySize.set('128位');
  add('pbkdf2',H.hash());
}catch(e){add('hashErr',e);}
try{
  var publicKey='MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDSgs4zMZohJZRx6Xg6FBDV651ncapHk5u+g0/m/zxkAO6cN6EGpl2fZ8qYWYOtdfKyme39K5cp4mwgoV9KaPOVzi1k6sV3wzl63B6nDtq4sAezzLU+4hGJ07NrZDmj/bN94maaKKOZyxnWV8RZJKVMR3ScD4y9TSWK5Wu+ktgheQIDAQAB';
  var privateKey='MIICdwIBADANBgkqhkiG9w0BAQEFAASCAmEwggJdAgEAAoGBANKCzjMxmiEllHHpeDoUENXrnWdxqkeTm76DT+b/PGQA7pw3oQamXZ9nyphZg6118rKZ7f0rlynibCChX0po85XOLWTqxXfDOXrcHqcO2riwB7PMtT7iEYnTs2tkOaP9s33iZpooo5nLGdZXxFkkpUxHdJwPjL1NJYrla76S2CF5AgMBAAECgYBx5pyzTm9a5/599Bk9M4Y4eRfd1L6Ro+htGJevIQMICQkSNXdHJdUaXwpbjHOW826x/F+s0F0mKIDg1u+8TzUcKShHe/mS7YBoM96a1Qm3rfLll54L8xGTANM0GZr447fht33BucLi+lFGJyGk4E5pPTLsb+9BgcIjnn1U3E510QJBAPyub/aKIJFky6HVt1fQCE7FPtdSgVZEE8aOcinyX9DizhsotE6QnmwFR4gaTMyru5gCSeOBkdadLp8/u/zAwr8CQQDVRpVH2o0AFFjpFvVoDroHBwBNwPifI7uDeAw5KKq6mUKYuUh47Op4JO2Vpo3RF7sqyBrDn9mlOvVg70GdQgHHAkEAqEKciga24zrEovLG0THVpmaQjyAAwmo45PqMKUSd62Jsrwcu8jY5WGM3m/kvdQdSt0mm3Fm2vLwUhLUTQJ83zwJAJZprSZ70C1aLEpXUsQMfs4t9dzgV3eEr95Mb/Jv59ip9fnX0nDWRZZuFNESIbpxTiMh9R46Qjjxl9TBaDkMMEwJBAJ9M9oH1gE97iQANLAP7MgRgVO0WtwYBKlHDTQZKmAorwMNJ2zzOHRfzIYvVQA9N2enmAb37K2wPIxTDG5Ra19M=';
  var encrypted=rsaEncrypt('hiker-rsa',publicKey,{config:'RSA/ECB/PKCS1Padding',type:1,long:1,block:true});
  var plain=rsaDecrypt(encrypted,privateKey,{config:'RSA/ECB/PKCS1Padding',type:1,long:1,block:true});
  var privateEncrypted=rsaEncrypt('hiker-rsa-private',privateKey,{config:'RSA/ECB/PKCS1Padding',type:2,long:1,block:true});
  var publicPlain=rsaDecrypt(privateEncrypted,publicKey,{config:'RSA/ECB/PKCS1Padding',type:2,long:1,block:true});
  add('rsa',plain==='hiker-rsa' && publicPlain==='hiker-rsa-private');
}catch(e){add('rsaErr',e);}
setResult([{title:'加解密工具自检',desc:checks.join(' | '),col_type:'long_text'}]);
''',
      ),
    );

    final report = result.items.isEmpty ? '' : result.items.single.desc;
    debugPrint('[HikerCryptoTool]\n$report');
    expect(result.error, isNull, reason: result.error);
    expect(report, contains('aes=hiker-aes'));
    expect(report, contains('aesModes=true'));
    expect(report, contains('aes192=aes-192'));
    expect(report, contains('aes256=aes-256'));
    expect(report, contains('des=hiker-des'));
    expect(report, contains('3des=hiker-3des'));
    expect(report, contains('encoders=true'));
    expect(report, contains('privateJS=true'));
    expect(
      report,
      contains(
        'sha256=ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      ),
    );
    expect(
      report,
      contains(
        'hmac=f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8',
      ),
    );
    expect(report, contains('pbkdf2=0c60c80f961f0e71f3a9b524af601206'));
    expect(report, contains('rsa=true'));

    const interactionRule = HikerRule(
      raw: {
        'title': '交互即时回写自检',
        'url': 'hiker://empty',
        'find_rule':
            "js:setResult([{title:'参数 key',desc:'点击生成随机值',"
            "url:'hiker://empty',col_type:'input',"
            "extra:{id:'crypto-key',defaultValue:'旧值',titleVisible:true}}])",
      },
    );
    final initial = await runtime.execute(
      const HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
      ),
    );
    expect(initial.error, isNull, reason: initial.error);
    expect(initial.items.single.extra.defaultValue, '旧值');

    final updated = await runtime.execute(
      HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        input: '即时随机值',
        currentItems: [
          for (final item in initial.items)
            <String, dynamic>{
              ...item.raw,
              'extra': <String, dynamic>{...item.extra.raw},
            },
        ],
        scriptOverride:
            "updateItem('crypto-key',{extra:{id:'crypto-key',"
            "defaultValue:input,titleVisible:true}});",
      ),
    );
    expect(updated.error, isNull, reason: updated.error);
    expect(updated.items.single.extra.defaultValue, '即时随机值');

    final objectUpdated = await runtime.execute(
      HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        currentItems: [
          for (final item in updated.items)
            <String, dynamic>{
              ...item.raw,
              'extra': <String, dynamic>{...item.extra.raw},
            },
        ],
        scriptOverride:
            "updateItem({title:'参数 key',extra:{id:'crypto-key',"
            "defaultValue:'对象重载',titleVisible:true}});",
      ),
    );
    expect(objectUpdated.error, isNull, reason: objectUpdated.error);
    expect(objectUpdated.items.single.extra.defaultValue, '对象重载');

    final refreshed = await runtime.execute(
      const HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        scriptOverride: 'refreshPage(false);',
      ),
    );
    expect(refreshed.error, isNull, reason: refreshed.error);
    expect(refreshed.actionUrl, 'hiker-refresh://');

    final refreshWithToast = await runtime.execute(
      const HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        scriptOverride: "refreshPage(false); return 'toast://加密成功';",
      ),
    );
    expect(refreshWithToast.error, isNull, reason: refreshWithToast.error);
    expect(refreshWithToast.actionUrl, 'toast://加密成功');
    expect(refreshWithToast.refreshRequested, isTrue);

    const shareText =
        '海阔视界规则分享，当前分享的是：小程序￥home_rule￥'
        '{"title":"AppGet自检","url":"hiker://empty#noLoading#",'
        '"find_rule":"js:setResult([])"}';
    final shared = await runtime.execute(
      const HikerExecutionContext(
        rule: interactionRule,
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        scriptOverride: "return '$shareText';",
      ),
    );
    expect(shared.error, isNull, reason: shared.error);
    expect(shared.actionUrl, shareText);
    expect(shared.actionUrl, contains('#noLoading#'));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<void> _copyHiveFiles(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entry in source.listSync()) {
    if (entry is! File || !entry.path.endsWith('.hive')) continue;
    await entry.copy(path.join(target.path, path.basename(entry.path)));
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entry in source.listSync(recursive: true, followLinks: false)) {
    final relative = path.relative(entry.path, from: source.path);
    final destination = path.join(target.path, relative);
    if (entry is Directory) {
      await Directory(destination).create(recursive: true);
    } else if (entry is File) {
      await Directory(path.dirname(destination)).create(recursive: true);
      await entry.copy(destination);
    }
  }
}
