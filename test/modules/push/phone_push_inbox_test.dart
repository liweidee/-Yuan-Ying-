import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/phone_push_inbox.dart';

void main() {
  testWidgets('远程输入插入焦点输入框并处理无焦点状态', (tester) async {
    final controller = TextEditingController(text: 'abcdef');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(controller: controller),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 3);

    final result = await PhonePushInbox.instance.handle(
      const PhonePushCommand(
        action: PhonePushActionKind.input,
        content: 'XYZ',
      ),
    );

    expect(result.statusCode, 200);
    expect(controller.text, 'abcXYZdef');
    expect(controller.selection.baseOffset, 6);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    final noFocusResult = await PhonePushInbox.instance.handle(
      const PhonePushCommand(
        action: PhonePushActionKind.input,
        content: 'hello',
      ),
    );

    expect(noFocusResult.statusCode, 409);
    expect(noFocusResult.code, 'no_focused_input');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
