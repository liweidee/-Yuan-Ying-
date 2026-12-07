import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/main/views/main_page.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows 主导航可显示小程序入口并进入独立 Tab',
    (tester) async {
      final temp = await Directory.systemTemp.createTemp('yuanying_main_tab_');
      Hive.init(temp.path);
      await StorageManager.init();
      await StorageManager.setSetting(
        SettingBoxKey.defaultHomePage,
        NavigationBarType.hiker.index,
      );
      final store = await HikerRuleStore.open(root: temp);
      Get.put<HikerRuleStore>(store, permanent: true);

      try {
        await tester.pumpWidget(
          const GetMaterialApp(
            home: MainPage(),
            builder: _smartDialogBuilder,
          ),
        );
        await _pumpUntil(
          tester,
          () => find.byType(HikerPage).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
        );

        expect(find.byType(MainPage), findsOneWidget);
        expect(find.byType(HikerPage), findsOneWidget);
        expect(find.text('小程序'), findsWidgets);
        expect(
          navigationBarDisplayOrder,
          contains(NavigationBarType.hiker),
        );
      } finally {
        Get.reset();
        await Hive.close();
        if (temp.existsSync()) await temp.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Widget _smartDialogBuilder(BuildContext context, Widget? child) {
  return FlutterSmartDialog.init()(context, child);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: '等待应用界面就绪超时');
}
