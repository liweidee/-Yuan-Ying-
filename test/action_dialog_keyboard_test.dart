import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/action/widgets/action_dialog.dart';

void main() {
  testWidgets('action dialog stays above the keyboard', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(bottom: 34),
            viewPadding: EdgeInsets.only(bottom: 34),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: Material(
            child: ActionDialog(
              visible: true,
              title: '输入动作',
              showClose: false,
              child: SizedBox(
                width: 300,
                height: 300,
                child: TextField(
                  decoration: const InputDecoration(hintText: '请输入'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dialogRect = tester.getRect(
      find.byKey(const ValueKey('action-dialog-content')),
    );
    const keyboardTop = 500.0;

    expect(dialogRect.bottom, lessThanOrEqualTo(keyboardTop));
    expect(dialogRect.top, greaterThanOrEqualTo(0));
  });
}
