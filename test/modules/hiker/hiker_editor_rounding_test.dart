import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_rule_edit_page.dart';

void main() {
  late Directory temp;
  late HikerRuleStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_editor_rounding_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets('新增和编辑小程序页面的分组卡片统一使用全局圆角', (tester) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        home: const HikerRuleEditPage(),
        builder: FlutterSmartDialog.init(),
      ),
    );
    await tester.pumpAndSettle();

    final sections = find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'hiker-rule-section-',
          ),
    );
    expect(sections, findsNWidgets(4));
    for (final element in sections.evaluate()) {
      final section = element.widget as DecoratedBox;
      final decoration = section.decoration as BoxDecoration;
      expect(decoration.borderRadius, Style.mdRadius);
    }
  });
}
