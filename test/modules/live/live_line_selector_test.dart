import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/widgets/live_line_selector.dart';

void main() {
  Widget host(LiveLineButton button) => MaterialApp(
    home: Scaffold(body: Center(child: button)),
  );

  testWidgets('单线路不显示入口', (tester) async {
    final channel = LiveChannel(name: 'CCTV1', urls: ['http://a/1']);

    await tester.pumpWidget(
      host(
        LiveLineButton(
          channel: channel,
          onSelected: (_) async {},
        ),
      ),
    );

    expect(find.byIcon(Icons.playlist_play_rounded), findsNothing);
  });

  testWidgets('多线路显示当前编号并可选择其他线路', (tester) async {
    final channel = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1', 'http://c/1'],
    );
    int? selected;

    await tester.pumpWidget(
      host(
        LiveLineButton(
          channel: channel,
          onSelected: (index) async {
            selected = index;
          },
        ),
      ),
    );

    expect(find.text('1/3'), findsOneWidget);
    expect(find.byIcon(Icons.playlist_play_rounded), findsOneWidget);
    await tester.tap(find.text('1/3'));
    await tester.pumpAndSettle();
    expect(find.text('播放线路'), findsOneWidget);
    expect(find.text('线路 1'), findsOneWidget);
    expect(find.text('线路 2'), findsOneWidget);
    expect(find.text('线路 3'), findsOneWidget);
    expect(find.text('当前正在使用此线路'), findsOneWidget);

    await tester.tap(find.text('线路 2'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(find.text('线路 2'), findsNothing);
  });

  testWidgets('当前线路不可重复触发', (tester) async {
    final channel = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
      currentUrlIndex: 1,
    );
    var calls = 0;

    await tester.pumpWidget(
      host(
        LiveLineButton(
          channel: channel,
          onSelected: (_) async {
            calls++;
          },
        ),
      ),
    );

    await tester.tap(find.text('2/2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('线路 2'));
    await tester.pumpAndSettle();

    expect(calls, 0);
  });

  testWidgets('窄屏多线路入口不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final channel = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1', 'http://c/1'],
    );

    await tester.pumpWidget(
      host(
        LiveLineButton(
          channel: channel,
          onSelected: (_) async {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('1/3'), findsOneWidget);
  });
}
