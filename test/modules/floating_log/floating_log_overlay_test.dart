import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/debug_log/widgets/debug_log_entry_card.dart';
import 'package:yuanying/modules/floating_log/panels/network_log_panel.dart';
import 'package:yuanying/modules/floating_log/views/floating_log_overlay_host.dart';
import 'package:yuanying/modules/floating_log/views/floating_log_window.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/services/runtime_log/floating_log_settings.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';

void main() {
  setUp(() {
    FloatingLogSettings.enabled.value = true;
    if (!Get.isRegistered<DebugLogService>()) {
      Get.put(DebugLogService());
    }
  });

  tearDown(() {
    FloatingLogSettings.enabled.value = false;
    FloatingLogSettings.backHandler = null;
    resetAppFullscreenForTest();
    systemBarHidden.value = false;
    Get.reset();
  });

  Widget wrap(Widget child) => MaterialApp(
    home: FloatingLogOverlayHost(child: child),
  );

  testWidgets('悬浮层不吞页面事件，并可在按钮和窗口间切换', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var taps = 0;

    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: TextButton(
              onPressed: () => taps++,
              child: const Text('page-button'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);
    await tester.tap(find.text('page-button'));
    expect(taps, 1);

    await tester.tap(find.byKey(const ValueKey('floating.log.fab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floating.log.window')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('floating.log.tab.1')));
    await tester.pumpAndSettle();
    final window = tester.widget<FloatingLogWindow>(
      find.byType(FloatingLogWindow),
    );
    expect(window.controller.tabIndex, 1);
    expect(find.byType(NetworkLogPanel), findsOneWidget);
    expect(find.text('暂无接口日志'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('返回键只关闭悬浮窗，不消费悬浮按钮状态', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const Scaffold()));
    await tester.pump();
    expect(FloatingLogSettings.backHandler!(), isFalse);

    await tester.tap(find.byKey(const ValueKey('floating.log.fab')));
    await tester.pumpAndSettle();
    expect(FloatingLogSettings.backHandler!(), isTrue);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.window')), findsNothing);
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('关闭开关后悬浮按钮和窗口完全移除', (tester) async {
    await tester.pumpWidget(wrap(const Scaffold()));
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);

    FloatingLogSettings.enabled.value = false;
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsNothing);
    expect(find.byKey(const ValueKey('floating.log.window')), findsNothing);
  });

  testWidgets('应用全屏时隐藏悬浮层，退出后恢复按钮', (tester) async {
    await tester.pumpWidget(wrap(const Scaffold()));
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);

    enterAppFullscreen(FullscreenOwner.video);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsNothing);

    exitAppFullscreen(FullscreenOwner.video);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);
  });

  testWidgets('悬浮窗展开时进入全屏会收起，退出后不自动重开', (tester) async {
    await tester.pumpWidget(wrap(const Scaffold()));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('floating.log.fab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floating.log.window')), findsOneWidget);

    enterAppFullscreen(FullscreenOwner.video);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.window')), findsNothing);
    expect(find.byKey(const ValueKey('floating.log.fab')), findsNothing);

    exitAppFullscreen(FullscreenOwner.video);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.window')), findsNothing);
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);
  });

  testWidgets('仅隐藏系统栏或移除安全区不会误隐藏按钮', (tester) async {
    await tester.pumpWidget(wrap(const Scaffold()));
    await tester.pump();
    systemBarHidden.value = true;
    await tester.pump();
    expect(find.byKey(const ValueKey('floating.log.fab')), findsOneWidget);
  });

  test('多个全屏来源按 owner 计数，退出一个不会提前解除全屏', () {
    resetAppFullscreenForTest();
    enterAppFullscreen(FullscreenOwner.video);
    enterAppFullscreen(FullscreenOwner.browser);
    expect(appFullscreenActive.value, isTrue);
    exitAppFullscreen(FullscreenOwner.video);
    expect(appFullscreenActive.value, isTrue);
    exitAppFullscreen(FullscreenOwner.browser);
    expect(appFullscreenActive.value, isFalse);
  });

  testWidgets('小屏大字体下实时和接口 Tab 均无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RuntimeLogBuffer.instance
      ..clear()
      ..log(
        RuntimeLogLevel.info,
        'player',
        '播放地址已解析，准备切换下一集并更新播放状态',
      );
    final debugLog = DebugLogService.instance..enabled.value = true;
    final requestId = debugLog.logRequest(
      method: 'GET',
      url: 'https://example.com/api/home?page=1',
      source: 'catvod',
    );
    debugLog.logResponse(
      requestId: requestId,
      method: 'GET',
      url: 'https://example.com/api/home?page=1',
      statusCode: 200,
      responseBody: '{"ok":true}',
      durationMs: 120,
      source: 'catvod',
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
          ),
          child: child!,
        ),
        home: const FloatingLogOverlayHost(child: Scaffold()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('floating.log.fab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floating.log.window')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('floating.log.tab.1')));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkLogPanel), findsOneWidget);
    expect(find.byType(DebugLogEntryCard), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('小屏大字体下更多菜单可展开且无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
          ),
          child: child!,
        ),
        home: const FloatingLogOverlayHost(child: Scaffold()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('floating.log.fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();

    expect(find.text('窗口形态'), findsOneWidget);
    expect(find.text('关闭悬浮日志'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
