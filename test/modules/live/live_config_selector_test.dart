import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/models/live/live_config.dart';
import 'package:yuanying/modules/live/widgets/live_config_selector.dart';

void main() {
  final configs = [
    LiveConfig(key: 'one', name: '配置一', url: 'http://a'),
    LiveConfig(key: 'two', name: '配置二', url: 'http://b'),
  ];

  testWidgets('配置切换按钮使用齿轮图标', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LiveConfigButton()),
      ),
    );

    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(find.byIcon(Icons.playlist_play_rounded), findsNothing);
  });

  testWidgets('配置面板显示当前配置并返回选择结果', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showLiveConfigSheet(
                context: context,
                configs: configs,
                currentKey: 'one',
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('配置一'), findsOneWidget);
    expect(find.text('配置二'), findsOneWidget);
    expect(find.text('当前'), findsOneWidget);
    expect(find.text('当前生效的直播配置'), findsOneWidget);
    expect(find.text('切换到此直播配置'), findsOneWidget);

    await tester.tap(find.text('配置二'));
    await tester.pumpAndSettle();
    expect(result, 'two');
  });

  testWidgets('当前配置不可重复选择', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showLiveConfigSheet(
                context: context,
                configs: configs,
                currentKey: 'one',
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置一'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(find.text('直播配置'), findsOneWidget);
  });

  testWidgets('配置管理入口返回独立结果', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showLiveConfigSheet(
                context: context,
                configs: configs,
                currentKey: 'one',
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('管理'));
    await tester.pumpAndSettle();

    expect(result, '__manage_live_configs__');
  });
}
