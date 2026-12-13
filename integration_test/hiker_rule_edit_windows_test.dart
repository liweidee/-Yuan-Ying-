import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows 小程序编辑新增、子页面、覆盖更新和重命名闭环', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp(
      'yuanying_hiker_rule_edit_windows_',
    );
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);

    try {
      await tester.pumpWidget(
        GetMaterialApp(
          home: const _EditorLaunchPage(),
          builder: FlutterSmartDialog.init(),
          getPages: [
            GetPage(
              name: AppPages.hikerRuleEdit,
              page: () => const HikerRuleEditPage(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('新增规则'));
      await tester.pumpAndSettle();
      expect(find.text('新增小程序'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Windows编辑规则');
      await _save(tester);

      final created = store.rule('Windows编辑规则');
      expect(created, isNotNull);
      expect(created?.version, 1);

      await tester.tap(find.text('编辑现有规则'));
      await tester.pumpAndSettle();
      expect(find.text('编辑小程序'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Windows重命名规则');
      await tester.tap(find.text('子页面'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新增页面'));
      await tester.pumpAndSettle();
      expect(find.text('编辑子页面'), findsOneWidget);
      final pageFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(pageFields.at(0), '详情');
      await tester.enterText(pageFields.at(1), 'detail');
      await tester.enterText(
        pageFields.at(4),
        'js:setResult([{title:"子页面已完成",url:"hiker://empty"}]);',
      );
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      await _save(tester);

      expect(store.rule('Windows编辑规则'), isNull);
      final renamed = store.rule('Windows重命名规则');
      expect(renamed, isNotNull);
      expect(renamed?.pageList.single.path, 'detail');
      expect(renamed?.pageList.single.rule, contains('子页面已完成'));

      await tester.tap(find.text('新增规则'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Windows重命名规则');
      await _save(tester);
      await tester.pumpAndSettle();
      expect(find.text('温馨提示'), findsOneWidget);
      expect(find.text('版本+1更新'), findsOneWidget);
      await tester.tap(find.text('版本+1更新'));
      await tester.pumpAndSettle();

      expect(store.rule('Windows重命名规则')?.version, 2);
    } finally {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

class _EditorLaunchPage extends StatelessWidget {
  const _EditorLaunchPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton(
              onPressed: () => Get.toNamed(AppPages.hikerRuleEdit),
              child: const Text('新增规则'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                final store = Get.find<HikerRuleStore>();
                HikerRule? rule;
                for (final title in store.ruleOrder) {
                  final candidate = store.rule(title);
                  if (candidate?.title.startsWith('Windows') == true) {
                    rule = candidate;
                    break;
                  }
                }
                Get.toNamed(
                  AppPages.hikerRuleEdit,
                  arguments: {'rule': rule},
                );
              },
              child: const Text('编辑现有规则'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.check));
  await tester.pumpAndSettle();
}
