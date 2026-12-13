import 'dart:io';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows 小程序长按编辑入口不再发生泛型路由强转', (tester) async {
    final temp = await Directory.systemTemp.createTemp(
      'yuanying_hiker_edit_route_',
    );
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    await store.writeRules([
      const HikerRule(
        raw: {
          'title': '编辑路由测试',
          'version': 1,
          'url': 'hiker://empty',
          'find_rule': 'js:setResult([])',
        },
      ),
    ]);
    Get.put<HikerRuleStore>(store, permanent: true);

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
      await _pumpUntilFound(tester, find.text('编辑路由测试'));

      await tester.longPress(find.text('编辑路由测试'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑规则'));
      await _pumpUntilFound(tester, find.text('编辑小程序'));

      expect(tester.takeException(), isNull);
      expect(find.text('编辑小程序'), findsOneWidget);

      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('编辑路由测试'), findsOneWidget);
    } finally {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}
