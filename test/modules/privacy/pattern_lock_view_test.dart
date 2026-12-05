import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_lock_view.dart';

void main() {
  testWidgets('跨越非相邻点时会自动补入中间点', (tester) async {
    List<int>? completed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 300,
              child: PatternLockView(
                onComplete: (pattern) => completed = pattern,
              ),
            ),
          ),
        ),
      ),
    );

    final view = find.byType(PatternLockView);
    final topLeft = tester.getTopLeft(view);
    final size = tester.getSize(view);
    final first = topLeft + Offset(size.width / 6, size.height / 6);
    final third = topLeft + Offset(size.width * 5 / 6, size.height / 6);

    final gesture = await tester.startGesture(first);
    await gesture.moveTo(third);
    await gesture.up();
    await tester.pump();

    expect(completed, <int>[0, 1, 2]);
  });

  testWidgets('重复经过已选点不会重复写入图案', (tester) async {
    List<int>? completed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 300,
              child: PatternLockView(
                onComplete: (pattern) => completed = pattern,
              ),
            ),
          ),
        ),
      ),
    );

    final view = find.byType(PatternLockView);
    final topLeft = tester.getTopLeft(view);
    final size = tester.getSize(view);
    final first = topLeft + Offset(size.width / 6, size.height / 6);
    final second = topLeft + Offset(size.width / 2, size.height / 6);

    final gesture = await tester.startGesture(first);
    await gesture.moveTo(second);
    await gesture.moveTo(first);
    await gesture.moveTo(second);
    await gesture.up();
    await tester.pump();

    expect(completed, <int>[0, 1]);
  });
}
