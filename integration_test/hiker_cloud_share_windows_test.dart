import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows 云口令上传、系统剪贴板复制和回读', (tester) async {
    final temp = await Directory.systemTemp.createTemp(
      'yuanying_hiker_cloud_share_',
    );
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: temp);
    await store.writeRules([
      const HikerRule(
        raw: {
          'title': '云口令测试源',
          'version': 1,
          'url': 'hiker://empty',
          'find_rule': 'js:setResult([])',
        },
      ),
    ]);
    Get.put<HikerRuleStore>(store, permanent: true);
    final previousClipboard = await Clipboard.getData(Clipboard.kTextPlain);

    try {
      await tester.pumpWidget(
        GetMaterialApp(
          home: const HikerPage(),
          builder: FlutterSmartDialog.init(),
          getPages: [
            GetPage(
              name: AppPages.hikerRuleEdit,
              page: () => const HikerRuleEditPage(),
            ),
          ],
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('云口令测试源').evaluate().isNotEmpty,
      );

      await Clipboard.setData(
        const ClipboardData(
          text:
              '{"title":"系统剪贴板待确认","type":"video",'
              '"url":"hiker://empty","find_rule":"js:setResult([])"}',
        ),
      );
      await tester.tap(find.byTooltip('从剪贴板导入'));
      await tester.pumpAndSettle();
      expect(find.byType(HikerRuleEditPage), findsOneWidget);
      expect(store.rule('系统剪贴板待确认'), isNull);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('云口令测试源'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(ListView).last,
        const Offset(0, -420),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('上传云口令'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('云剪贴板6'));

      String? copied;
      for (var attempt = 0; attempt < 80; attempt++) {
        await tester.pump(const Duration(milliseconds: 250));
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        copied = data?.text?.trim();
        if (copied?.startsWith('云6oooole/xxxxxx/') == true) break;
      }
      expect(copied, startsWith('云6oooole/xxxxxx/'));

      final cloud = HikerCloudPasteService();
      final command = await _retryParse(cloud, copied!);
      expect(command, isNot(startsWith('error:')));
      expect(command, contains('云口令测试源'));

      for (final provider in HikerCloudPasteService.providers.skip(1)) {
        final token = await cloud.sharePaste(
          '源影云剪贴板连通性测试：${provider.name}',
          provider: provider.name,
        );
        expect(token, isNot(startsWith('error:')), reason: provider.name);
        final parsed = await _retryParse(cloud, token);
        expect(parsed, contains(provider.name), reason: provider.name);
      }
    } finally {
      await Clipboard.setData(
        ClipboardData(text: previousClipboard?.text ?? ''),
      );
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<String> _retryParse(
  HikerCloudPasteService service,
  String token,
) async {
  var result = '';
  for (var attempt = 0; attempt < 5; attempt++) {
    result = await service.parsePaste(token);
    if (!result.startsWith('error:') && result.trim().isNotEmpty) return result;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return result;
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition,
) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: '等待云口令界面就绪超时');
}
