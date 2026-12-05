import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/sandbox/views/sandbox_page.dart';

void main() {
  testWidgets('sandbox actions fit a narrow mobile viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const GetMaterialApp(home: SandboxPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alpine 3.22.7'), findsOneWidget);
    expect(find.text('Ubuntu 24.04.3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('创建示例'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('创建示例'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
