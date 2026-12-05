import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/views/gesture_setup_page.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_dot_painter.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_lock_view.dart';

import 'gesture_lock_test_support.dart';

void main() {
  testWidgets('设置页连续绘制两次相同图案后保存并返回', (tester) async {
    final controller = GestureLockController(MemoryGestureLockStore());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<bool>(
                      builder: (_) => GestureSetupPage(controller: controller),
                    ),
                  );
                },
                child: const Text('打开设置'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开设置'));
    await tester.pumpAndSettle();
    expect(find.byType(GestureSetupPage), findsOneWidget);

    tester.widget<PatternLockView>(find.byType(PatternLockView)).onComplete(
      const <int>[0, 1, 2, 5],
    );
    await tester.pump();
    expect(find.text('再次绘制图案以确认'), findsOneWidget);
    tester.widget<PatternLockView>(find.byType(PatternLockView)).onComplete(
      const <int>[0, 1, 2, 5],
    );
    await tester.pumpAndSettle();

    expect(controller.hasPattern.value, isTrue);
    expect(controller.enabled.value, isTrue);
    expect(find.text('打开设置'), findsOneWidget);
  });

  testWidgets('第一次绘制完成进入确认步骤时清空旧手势', (tester) async {
    final controller = GestureLockController(MemoryGestureLockStore());
    await tester.pumpWidget(
      MaterialApp(
        home: GestureSetupPage(controller: controller),
      ),
    );

    await _drawPattern(tester, const <int>[0, 1, 2, 5]);

    expect(find.text('再次绘制图案以确认'), findsOneWidget);
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(PatternLockView),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;
    expect(painter, isA<PatternDotPainter>());
    expect((painter! as PatternDotPainter).selectedDots, isEmpty);
  });
}

Future<void> _drawPattern(WidgetTester tester, List<int> dots) async {
  final canvas = find.descendant(
    of: find.byType(PatternLockView),
    matching: find.byType(CustomPaint),
  );
  final topLeft = tester.getTopLeft(canvas);
  final size = tester.getSize(canvas);

  Offset center(int dot) {
    final row = dot ~/ 3;
    final column = dot % 3;
    return topLeft +
        Offset(
          size.width * (column + 0.5) / 3,
          size.height * (row + 0.5) / 3,
        );
  }

  final gesture = await tester.startGesture(center(dots.first));
  for (final dot in dots.skip(1)) {
    await gesture.moveTo(center(dot));
  }
  await gesture.up();
  await tester.pump();
}
