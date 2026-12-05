import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/widgets/live_desktop_split_handle.dart';

void main() {
  testWidgets('拖拽分隔条持续上报纵向增量并在结束回调', (tester) async {
    final deltas = <double>[];
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: LiveDesktopSplitHandle(
                onDragDelta: deltas.add,
                onDragEnd: () => ended++,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byType(LiveDesktopSplitHandle),
      const Offset(0, 40),
    );
    await tester.pump();

    expect(deltas, isNotEmpty);
    expect(deltas.fold<double>(0, (sum, value) => sum + value), greaterThan(0));
    expect(ended, 1);
  });

  testWidgets('双击分隔条触发默认比例恢复', (tester) async {
    var resets = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: LiveDesktopSplitHandle(
                onDragDelta: (_) {},
                onDragEnd: () {},
                onReset: () => resets++,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(LiveDesktopSplitHandle));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(LiveDesktopSplitHandle));
    await tester.pumpAndSettle();

    expect(resets, 1);
  });
}
