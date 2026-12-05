import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/live/controllers/live_controller.dart';
import 'package:yuanying/modules/live/models/epg_programme.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/widgets/live_desktop_channel_panel.dart';

void main() {
  testWidgets('桌面频道面板展示当前节目和全天节目列表', (tester) async {
    final now = DateTime.now();
    final programmes = [
      EpgProgramme(
        start: now.subtract(const Duration(minutes: 30)),
        stop: now.add(const Duration(minutes: 30)),
        title: '正在播放',
      ),
      EpgProgramme(
        start: now.add(const Duration(minutes: 30)),
        stop: now.add(const Duration(minutes: 90)),
        title: '下一档节目',
      ),
    ];
    final controller = _FakeLiveController(programmes);
    controller.currentChannel.value = LiveChannel(
      name: 'CCTV1',
      urls: ['http://a/1', 'http://b/1'],
    );
    Get
      ..reset()
      ..put<LiveController>(controller, tag: 'live', permanent: true);
    addTearDown(Get.reset);
    tester.view
      ..physicalSize = const Size(900, 360)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LiveDesktopChannelPanel(),
        ),
      ),
    );

    expect(find.text('CCTV1'), findsOneWidget);
    expect(find.textContaining('正在播放'), findsWidgets);
    expect(find.text('下一档节目'), findsOneWidget);
    expect(find.text('正在播'), findsWidgets);
    expect(find.text('1/2'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _FakeLiveController extends LiveController {
  final List<EpgProgramme> _programmes;

  _FakeLiveController(this._programmes);

  // 测试只渲染纯 UI，不能初始化 media_kit 原生播放器。
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  EpgProgramme? get currentProgramme =>
      _programmes.isEmpty ? null : _programmes.first;

  @override
  EpgProgramme? get nextProgramme =>
      _programmes.length < 2 ? null : _programmes[1];

  @override
  List<EpgProgramme> get todayProgrammes => _programmes;
}
