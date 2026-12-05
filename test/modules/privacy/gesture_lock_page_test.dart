import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';
import 'package:yuanying/modules/privacy/views/gesture_lock_page.dart';

import 'gesture_lock_test_support.dart';

void main() {
  testWidgets('锁屏使用源影标题且不显示忘记密码入口', (tester) async {
    const pattern = <int>[0, 1, 2, 5];
    const salt = '0123456789abcdef0123456789abcdef';
    final controller = GestureLockController(
      MemoryGestureLockStore(
        GestureLockConfig(
          enabled: true,
          salt: salt,
          hash: GestureHasher.hashPattern(pattern, salt),
          hashVersion: GestureHasher.currentHashVersion,
        ),
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        home: GestureLockPage(controller: controller),
      ),
    );

    expect(find.text('源影 隐私保护'), findsOneWidget);
    expect(find.text('请绘制手势图案解锁'), findsOneWidget);
    expect(find.text('应用冷启动时自动守护'), findsOneWidget);
    expect(find.text('忘记手势密码'), findsNothing);
  });

  testWidgets('壁纸透明主题下锁屏仍保持完全不透明', (tester) async {
    const pattern = <int>[0, 1, 2, 5];
    const salt = '0123456789abcdef0123456789abcdef';
    final controller = GestureLockController(
      MemoryGestureLockStore(
        GestureLockConfig(
          enabled: true,
          salt: salt,
          hash: GestureHasher.hashPattern(pattern, salt),
          hashVersion: GestureHasher.currentHashVersion,
        ),
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          scaffoldBackgroundColor: Colors.transparent,
        ),
        home: GestureLockPage(controller: controller),
      ),
    );

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor?.a, 1);
  });
}
