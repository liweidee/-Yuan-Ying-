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
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows qjs 真实 lazy 线路切换和 input 内部搜索',
    (tester) async {
      final temp = await Directory.systemTemp.createTemp(
        'yuanying_hiker_lazy_search_',
      );
      Hive.init(temp.path);
      await StorageManager.init();
      HttpClientFactory.init();
      final store = await HikerRuleStore.open(root: temp);
      final library = Platform.environment['HIKER_QJS_LIB'];
      expect(library, isNotNull);
      final runtime = HikerRuntimeService(store, libraryPathOverride: library);
      const rule = HikerRule(
        raw: {
          'title': '真实懒解析搜索测试',
          'url': 'hiker://empty',
          'find_rule': 'js:setResult([])',
          'search_url': 'https://example.com/search?q=**&page=fypage',
          'searchFind':
              "js:setResult([{title:'真实搜索-'+MY_KEYWORD,col_type:'text_1'}]);",
        },
      );
      final controller = HikerContentController(
        rule,
        store,
        runtime: runtime,
      );
      Map<String, dynamic>? lineArguments;

      try {
        await tester.pumpWidget(
          GetMaterialApp(
            home: const Scaffold(body: Text('HIKER_REAL_HOME')),
            builder: FlutterSmartDialog.init(),
            getPages: [
              GetPage(
                name: AppPages.detail,
                page: () {
                  lineArguments = Get.arguments as Map<String, dynamic>?;
                  return const Scaffold(body: Text('HIKER_REAL_LINE_ROUTE'));
                },
              ),
            ],
          ),
        );

        final openLine = controller.openItem(
          const HikerItem(
            raw: {
              'title': '线路2第3集',
              'url':
                  'hiker://empty##https://page.example.com/play/3'
                  "@lazyRule=.js:return 'https://cdn.example.com/line2/3.mp4'",
              'col_type': 'icon_small_3',
            },
          ),
        );
        for (var attempt = 0; attempt < 300; attempt++) {
          if (find.text('HIKER_REAL_LINE_ROUTE').evaluate().isNotEmpty) break;
          if (controller.lastActionError.value.isNotEmpty) break;
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          find.text('HIKER_REAL_LINE_ROUTE'),
          findsOneWidget,
          reason:
              'target=${controller.lastActionTarget.value}; '
              'error=${controller.lastActionError.value}',
        );
        expect(
          lineArguments?['directUrl'],
          'https://cdn.example.com/line2/3.mp4',
        );
        Get.back();
        await tester.pump();
        await tester.pump();
        await openLine;

        await controller.executeInput(
          const HikerItem(
            raw: {
              'title': '搜索',
              'url': '"hiker://search?s="+input+"&rule=真实懒解析搜索测试"',
              'col_type': 'input',
            },
          ),
          '源影',
        );
        expect(controller.error.value, isEmpty);
        expect(controller.items.single.title, '真实搜索-源影');
      } finally {
        await SmartDialog.dismiss();
        Get.reset();
        await Hive.close();
        if (temp.existsSync()) await temp.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
