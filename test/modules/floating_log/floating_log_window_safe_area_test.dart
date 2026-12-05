import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/modules/floating_log/views/floating_log_window.dart';
import 'package:yuanying/services/debug_log_service.dart';

void main() {
  const screen = Size(390, 844);
  const safeArea = EdgeInsets.only(top: 47, bottom: 34);

  setUp(() {
    if (!Get.isRegistered<DebugLogService>()) {
      Get.put(DebugLogService());
    }
  });

  tearDown(Get.reset);

  testWidgets('iOS 简单模式底部操作栏避开手势条，实时和接口一致', (tester) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = FloatingLogWindowController()
      ..mode = FloatingLogMode.simple
      ..preset = FloatingLogPreset.custom
      ..loaded = true
      ..lastScreen = screen
      ..debugSetRect(Offset.zero & screen);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Builder(
          builder: (context) {
            final media = MediaQuery.of(context).copyWith(
              size: screen,
              padding: safeArea,
              viewPadding: safeArea,
            );
            return MediaQuery(
              data: media,
              child: Scaffold(
                body: Stack(
                  children: [
                    FloatingLogWindow(
                      controller: controller,
                      screen: screen,
                      padding: safeArea,
                      onClose: () {},
                      onShowMore: () {},
                      onShutdown: () {},
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    _expectActionsAboveHomeIndicator(tester);

    await tester.tap(find.byKey(const ValueKey('floating.log.tab.1')));
    await tester.pump();
    _expectActionsAboveHomeIndicator(tester);
  });
}

void _expectActionsAboveHomeIndicator(WidgetTester tester) {
  const safeBottomY = 844.0 - 34.0;
  for (final label in ['清空', '复制', '导出']) {
    final rect = tester.getRect(find.text(label));
    expect(
      rect.bottom,
      lessThanOrEqualTo(safeBottomY),
      reason: '$label 不得进入 iOS 底部手势条安全区',
    );
  }
}
