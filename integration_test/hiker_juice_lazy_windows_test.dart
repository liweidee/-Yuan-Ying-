import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows JZ1 lazyRule 返回直链和请求头后再进入播放器',
    (tester) async {
      final qjsLibrary = Platform.environment['HIKER_QJS_LIB'] ?? '';
      expect(File(qjsLibrary).existsSync(), isTrue, reason: qjsLibrary);
      final temp = await Directory.systemTemp.createTemp('hiker_jz1_lazy_');
      Hive.init(temp.path);
      await StorageManager.init();
      HttpClientFactory.init();
      final store = await HikerRuleStore.open(root: temp);
      Get.put<HikerRuleStore>(store, permanent: true);

      Map<String, dynamic>? playbackArguments;
      try {
        const rule = HikerRule(
          raw: {
            'title': 'JZ1 lazy 播放自检',
            'url': 'hiker://empty',
            'find_rule': 'js:setResult([]);',
            'pages': [
              {
                'name': '橘汁数据',
                'path': 'jzdata',
                'col_type': '',
                'rule': r'''
js:
$.exports = {
  play: function(token) {
    if (String(token) !== 'token') return {err: 'token mismatch'};
    return {
      url: 'https://cdn.example.com/jz1/direct.mp4',
      headers: {'Referer': 'https://page.example.com/', 'User-Agent': 'Hiker'}
    };
  }
};''',
              },
              {
                'name': 'MINO数据',
                'path': 'mino',
                'col_type': '',
                'rule': r'''
js:
$.exports = {play: function() { return 'toast://MINO fallback'; }};''',
              },
            ],
          },
        );
        await tester.pumpWidget(
          GetMaterialApp(
            home: const Scaffold(body: Text('JZ1_HOME')),
            builder: FlutterSmartDialog.init(),
            getPages: [
              GetPage(
                name: AppPages.detail,
                page: () {
                  playbackArguments = Get.arguments as Map<String, dynamic>?;
                  return const Scaffold(body: Text('JZ1_PLAYER'));
                },
              ),
              GetPage(
                name: AppPages.webview,
                page: () => const Scaffold(body: Text('JZ1_WEBVIEW')),
              ),
            ],
          ),
        );
        final runtime = HikerRuntimeService(
          store,
          libraryPathOverride: qjsLibrary,
        );
        final controller = HikerContentController(
          rule,
          store,
          runtime: runtime,
        );
        final opening = controller.openUrl(
          r'''JZ1:token@lazyRule=.js:(()=>{var t=String(input||"");if(0===t.indexOf("JZ2:")){var e=$.require("jzdata2");if(!e)return"toast://橘汁模块未加载";var r=e.play(t.slice(4));if(r&&r.url&&/^https?:/.test(String(r.url))){var i=String(r.url);try{r.headers&&Object.keys(r.headers).length&&(i+="#headers="+JSON.stringify(r.headers))}catch(t){}return i+""}return"toast://橘汁解析失败"+(r&&r.err?"("+r.err+")":"")}if(0===t.indexOf("JZ1:")){var a=$.require("jzdata");if(!a)return"toast://jzdata模块未加载";var l=a.play(t.slice(4));if(l&&l.url&&/^https?:/.test(String(l.url))){var _=String(l.url);try{l.headers&&Object.keys(l.headers).length&&(_+="#headers="+JSON.stringify(l.headers))}catch(t){}return _+""}return"toast://橘汁解析失败"+(l&&l.err?"("+l.err+")":"")}var n=$.require("mino");if(!n)return"toast://MINO模块未加载";var s=String(n.play(t));return/^https?:/.test(s)?s+"":s||"toast://MINO解析失败"})()''',
          itemTitle: 'JZ1 直链测试',
        );
        await _waitUntil(
          tester,
          () =>
              playbackArguments != null ||
              controller.lastActionError.value.isNotEmpty,
          timeout: const Duration(seconds: 60),
        );

        final directUrl =
            playbackArguments?['directUrl']?.toString().trim() ?? '';
        debugPrint(
          '[HikerJZ1] target=${controller.lastActionTarget.value} '
          'direct=$directUrl error=${controller.lastActionError.value}',
        );
        expect(
          controller.lastActionError.value,
          isEmpty,
          reason: controller.lastActionError.value,
        );
        expect(playbackArguments, isNotNull, reason: '未进入播放器');
        expect(directUrl, isNotEmpty);
        expect(directUrl, isNot(contains('@lazyRule=')));
        expect(directUrl, isNot(contains('.js:')));
        expect(
          controller.lastActionTarget.value,
          startsWith('https://cdn.example.com/jz1/direct.mp4'),
        );

        if (Get.currentRoute == AppPages.detail ||
            Get.currentRoute == AppPages.webview) {
          Get.back();
          await tester.pumpAndSettle();
        }
        await opening;
      } finally {
        await SmartDialog.dismiss();
        Get.reset();
        await Hive.close();
        if (temp.existsSync()) await temp.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  required Duration timeout,
}) async {
  final attempts = timeout.inMilliseconds ~/ 100;
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: '等待 JZ1 lazy 播放超时');
}
