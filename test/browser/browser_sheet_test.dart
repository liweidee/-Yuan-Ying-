import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/browser/widgets/browser_sheet.dart';

void main() {
  testWidgets('浏览器底部弹层不会撑满屏幕高度', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showAppSheetBox<void>(
                  context,
                  builder: (_) => const SizedBox(
                    height: 1200,
                    child: Text('content'),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final sheetSize = tester.getSize(find.byType(BottomSheet));
    expect(sheetSize.height, lessThanOrEqualTo(screenHeight * 0.68 + 1));
  });
}
