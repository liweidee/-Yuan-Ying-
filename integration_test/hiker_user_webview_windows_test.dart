import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/utils/storage_manager.dart';

const _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');
const _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows dm 文件管理与数字图书馆 WebView', (tester) async {
    final hiveRoot = _value('HIKER_ACTUAL_HIVE_ROOT', _hiveRootDefine);
    final dataRoot = _value('HIKER_ACTUAL_DATA_ROOT', _dataRootDefine);
    final qjsLibrary = _value('HIKER_QJS_LIB', _qjsLibraryDefine);
    expect(File(qjsLibrary).existsSync(), isTrue);
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final temp = await Directory.systemTemp.createTemp('hiker_user_webview_');
    final hiveCopy = Directory(path.join(temp.path, 'hive'));
    final dataCopy = Directory(path.join(temp.path, 'data'));
    await _copyHiveFiles(Directory(hiveRoot), hiveCopy);
    await _copyDirectory(Directory(dataRoot), dataCopy);
    Hive.init(hiveCopy.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: dataCopy);
    Get.put<HikerRuleStore>(store, permanent: true);
    final runtime = HikerRuntimeService(store, libraryPathOverride: qjsLibrary);
    final boundaryKey = GlobalKey();
    try {
      final dm = store.rule('dm盒子');
      final digital = store.rule('数字图书馆');
      expect(dm, isNotNull);
      expect(digital, isNotNull);

      final dmPage = dm!.pageList.firstWhere(
        (page) => page.path == 'filesSystem',
      );
      final dmFiles = await runtime.execute(
        HikerExecutionContext(
          rule: dm,
          type: HikerExecutionType.detail,
          page: dmPage,
          url: 'hiker://page/filesSystem#noHistory#',
        ),
      );
      expect(dmFiles.error, isNull);
      expect(dmFiles.items, isNotEmpty);
      await tester.pumpWidget(
        _app(
          boundaryKey,
          Scaffold(
            body: HikerListRenderer(
              items: dmFiles.items,
              onOpen: (_) {},
              onInput: (item, value) {},
              onLoadMore: () {},
              onLongAction: (item, action) {},
              onOpenUrl: (url) async {},
              onWebPlayback: (payload) async {},
              onWebRule: (payload) async {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      await _capture(tester, boundaryKey, 'user-dm-files');

      final digitalHome = await runtime.execute(
        HikerExecutionContext(
          rule: digital!,
          type: HikerExecutionType.home,
          url: digital.url,
        ),
      );
      expect(digitalHome.error, isNull);
      expect(digitalHome.items, isNotEmpty);
      await tester.pumpWidget(
        _app(
          boundaryKey,
          Scaffold(
            body: HikerListRenderer(
              items: digitalHome.items,
              onOpen: (_) {},
              onInput: (item, value) {},
              onLoadMore: () {},
              onLongAction: (item, action) {},
              onOpenUrl: (url) async {},
              onWebPlayback: (payload) async {},
              onWebRule: (payload) async {},
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 10)),
      );
      await tester.pump();
      await _capture(tester, boundaryKey, 'user-digital-library-webview');
      expect(tester.takeException(), isNull);
    } finally {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Widget _app(GlobalKey boundaryKey, Widget home) {
  return RepaintBoundary(
    key: boundaryKey,
    child: GetMaterialApp(
      home: home,
      builder: FlutterSmartDialog.init(),
    ),
  );
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw StateError('截图边界不可用：$name');
  final image = await boundary.toImage(pixelRatio: 1.25);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw StateError('截图编码失败：$name');
  final directory = Directory(
    path.join(Directory.current.path, 'build', 'hiker-screenshots'),
  );
  await directory.create(recursive: true);
  await File(
    path.join(directory.path, '$name.png'),
  ).writeAsBytes(data.buffer.asUint8List(), flush: true);
}

String _value(String env, String define) {
  if (define.isNotEmpty) return define;
  return Platform.environment[env] ?? '';
}

Future<void> _copyHiveFiles(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entity in source.listSync()) {
    if (entity is File && entity.path.endsWith('.hive')) {
      await entity.copy(path.join(target.path, path.basename(entity.path)));
    }
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entity in source.listSync(recursive: true, followLinks: false)) {
    final relative = path.relative(entity.path, from: source.path);
    final destination = path.join(target.path, relative);
    if (entity is Directory) {
      await Directory(destination).create(recursive: true);
    } else if (entity is File) {
      await Directory(path.dirname(destination)).create(recursive: true);
      await entity.copy(destination);
    }
  }
}
