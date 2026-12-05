import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/widgets/live_line_selector.dart';

void main() {
  testWidgets('换线尝试索引会立即覆盖频道对象中的当前索引', (tester) async {
    final channel = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1', 'http://c/1'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: LiveLineButton(
              channel: channel,
              currentIndex: 1,
              onSelected: (_) async {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('2/3'), findsOneWidget);
    await tester.tap(find.text('2/3'));
    await tester.pumpAndSettle();
    expect(find.text('线路 2'), findsOneWidget);
    expect(find.text('当前正在使用此线路'), findsOneWidget);
  });
}
