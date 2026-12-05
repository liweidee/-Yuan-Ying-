import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/debug_log/widgets/debug_log_entry_card.dart';
import 'package:yuanying/services/debug_log_service.dart';

void main() {
  testWidgets('接口卡片展示状态、来源、耗时并可展开格式化 JSON', (tester) async {
    var expanded = false;
    final entry = DebugLogEntry(
      timestamp: DateTime(2026, 12, 3, 10, 20, 30),
      method: 'POST',
      url: 'https://example.com/api/detail?page=1',
      requestId: 'req-1',
      headers: const {'content-type': 'application/json'},
      requestBody: '{"id":1}',
      statusCode: 200,
      responseBody: '{"ok":true,"items":[1,2]}',
      durationMs: 123,
      source: 't4',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => DebugLogEntryCard(
              entry: entry,
              expanded: expanded,
              onToggle: () => setState(() => expanded = !expanded),
            ),
          ),
        ),
      ),
    );

    expect(find.text('POST'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    expect(find.text('t4'), findsOneWidget);
    expect(find.text('123ms'), findsOneWidget);

    await tester.tap(find.text(entry.url));
    await tester.pump();

    expect(find.text('请求头'), findsOneWidget);
    expect(find.text('请求体'), findsOneWidget);
    expect(find.text('响应体'), findsOneWidget);
    expect(find.textContaining('"ok": true'), findsOneWidget);
  });
}
