import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_connection_status.dart';
import 'package:yuanying/modules/live/widgets/live_connection_overlay.dart';

void main() {
  testWidgets('连接、换线、全部失败状态文案正确', (tester) async {
    await _pump(
      tester,
      const LiveConnectionOverlay(
        phase: LiveConnectionPhase.connecting,
        channelName: 'CCTV1',
        lineIndex: 0,
        lineCount: 3,
      ),
    );
    expect(find.text('正在连接 CCTV1…'), findsOneWidget);

    await _pump(
      tester,
      const LiveConnectionOverlay(
        phase: LiveConnectionPhase.switchingLine,
        channelName: 'CCTV1',
        lineIndex: 1,
        lineCount: 3,
      ),
    );
    expect(find.text('CCTV1 · 正在尝试线路 2/3'), findsOneWidget);

    await _pump(
      tester,
      const LiveConnectionOverlay(
        phase: LiveConnectionPhase.failed,
        channelName: 'CCTV1',
        lineIndex: 2,
        lineCount: 3,
      ),
    );
    expect(find.text('CCTV1 · 所有线路均不可用'), findsOneWidget);
  });

  testWidgets('播放和空闲状态不显示遮罩', (tester) async {
    await _pump(
      tester,
      const LiveConnectionOverlay(
        phase: LiveConnectionPhase.playing,
        channelName: 'CCTV1',
        lineIndex: 0,
        lineCount: 1,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('正在'), findsNothing);

    await _pump(
      tester,
      const LiveConnectionOverlay(
        phase: LiveConnectionPhase.idle,
        channelName: '',
        lineIndex: 0,
        lineCount: 0,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('正在'), findsNothing);
  });
}

Future<void> _pump(WidgetTester tester, LiveConnectionOverlay overlay) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: overlay,
      ),
    ),
  );
}
