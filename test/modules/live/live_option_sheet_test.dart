import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/widgets/live_option_sheet.dart';

void main() {
  testWidgets('弹窗最大高度按矮窗口的 72% 收缩', (tester) async {
    tester.view.physicalSize = const Size(320, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    double? maxHeight;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              maxHeight = liveSheetMaxHeight(context, preferred: 460);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(maxHeight, closeTo(302.4, 0.01));
  });

  testWidgets('高窗口仍受业务上限约束', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    double? maxHeight;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              maxHeight = liveSheetMaxHeight(context, preferred: 440);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(maxHeight, 440);
  });
}
