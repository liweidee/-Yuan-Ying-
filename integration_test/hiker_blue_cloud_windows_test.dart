import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const String _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');
const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows 蓝奏下载资源海阔视界分类可加载文件列表', (tester) async {
    final hiveRoot = _value(_hiveRootDefine, 'HIKER_ACTUAL_HIVE_ROOT');
    final dataRoot = _value(_dataRootDefine, 'HIKER_ACTUAL_DATA_ROOT');
    final qjsLibrary = _value(_qjsLibraryDefine, 'HIKER_QJS_LIB');
    expect(hiveRoot, isNotEmpty);
    expect(dataRoot, isNotEmpty);
    expect(File(qjsLibrary).existsSync(), isTrue, reason: qjsLibrary);

    final temp = await Directory.systemTemp.createTemp('hiker_blue_cloud_');
    final hiveCopy = Directory(path.join(temp.path, 'hive'));
    final dataCopy = Directory(path.join(temp.path, 'data'));
    await _copyHiveFiles(Directory(hiveRoot), hiveCopy);
    await _copyDirectory(Directory(dataRoot), dataCopy);
    Hive.init(hiveCopy.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: dataCopy);
    Get.put<HikerRuleStore>(store, permanent: true);
    addTearDown(() async {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final rule = store.allRules.firstWhere(
      (item) => item.title == '蓝奏下载资源',
    );
    final controller = HikerContentController(
      rule,
      store,
      runtime: HikerRuntimeService(store, libraryPathOverride: qjsLibrary),
    );
    await _waitController(tester, controller, controller.refreshPage);

    debugPrint(
      '[HikerBlueCloud] home error=${controller.error.value} '
      'titles=${controller.items.map((item) => item.title).join(' | ')}',
    );
    final software = controller.items.firstWhere(
      (item) => item.title.contains('软件'),
      orElse: () => throw StateError('未找到“软件”分类'),
    );
    await _waitController(
      tester,
      controller,
      () => controller.openItem(software),
    );

    final haikuo = controller.items.firstWhere(
      (item) => item.title.contains('海阔视界'),
      orElse: () => throw StateError('未找到“海阔视界”入口'),
    );
    await _waitController(
      tester,
      controller,
      () => controller.openItem(haikuo),
    );

    expect(controller.error.value, isEmpty);
    expect(
      controller.items.any(
        (item) =>
            item.title.contains('海阔视界_V8.82') ||
            item.title.contains('嗅觉浏览器_V6.82'),
      ),
      isTrue,
      reason: controller.items.map((item) => item.title).join(' | '),
    );
    await controller.closePage();
  }, timeout: const Timeout(Duration(minutes: 3)));
}

String _value(String defined, String environmentKey) {
  if (defined.isNotEmpty) return defined;
  return Platform.environment[environmentKey] ?? '';
}

Future<void> _waitController(
  WidgetTester tester,
  HikerContentController controller,
  Future<void> Function() action,
) async {
  var completed = false;
  Object? failure;
  unawaited(
    action()
        .then((_) {
          completed = true;
        })
        .catchError((Object error) {
          failure = error;
          completed = true;
        }),
  );
  final deadline = DateTime.now().add(const Duration(seconds: 90));
  while (!completed && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (failure != null) throw failure!;
  if (!completed) {
    throw TimeoutException('页面执行超过 90 秒: ${controller.currentUrl}');
  }
}

Future<void> _copyHiveFiles(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entry in source.listSync()) {
    if (entry is! File || !entry.path.endsWith('.hive')) continue;
    await entry.copy(path.join(target.path, path.basename(entry.path)));
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  for (final entry in source.listSync(recursive: true, followLinks: false)) {
    final relative = path.relative(entry.path, from: source.path);
    final destination = path.join(target.path, relative);
    if (entry is Directory) {
      await Directory(destination).create(recursive: true);
    } else if (entry is File) {
      await Directory(path.dirname(destination)).create(recursive: true);
      await entry.copy(destination);
    }
  }
}
