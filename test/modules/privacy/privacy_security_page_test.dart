import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/views/privacy_security_page.dart';

import 'gesture_lock_test_support.dart';

void main() {
  testWidgets('设置页展示启动锁定说明且不会出现后台重锁选项', (tester) async {
    final controller = GestureLockController(MemoryGestureLockStore());

    await tester.pumpWidget(
      GetMaterialApp(
        home: PrivacySecurityPage(controller: controller),
      ),
    );

    expect(find.text('隐私与安全'), findsOneWidget);
    expect(find.text('启用手势密码'), findsOneWidget);
    expect(find.textContaining('进入后台、恢复前台不会再次锁定'), findsOneWidget);
    expect(find.textContaining('后台自动锁定'), findsNothing);
  });

  test('隐私与安全路由已注册', () {
    expect(
      AppPages.routes.any(
        (page) => page.name == AppPages.privacySecurity,
      ),
      isTrue,
    );
  });
}
