import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

String get _qjsLibrary => _qjsLibraryDefine.isNotEmpty
    ? _qjsLibraryDefine
    : Platform.environment['HIKER_QJS_LIB'] ?? '';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows require 可执行 libs 缓存模块并返回 setResult', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp('hiker_cached_module_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
    addTearDown(() async {
      Get.reset();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    const title = '缓存模块加载回归';
    const moduleUrl = 'https://example.invalid/hiker/cached-module.js';
    final libs = store.paths.libsFor(title);
    await libs.create(recursive: true);
    final moduleFile = File(
      path.join(libs.path, '${md5.convert(utf8.encode(moduleUrl))}.js'),
    );
    await moduleFile.writeAsString(
      "js:setResult([{title:'缓存模块已执行',url:'hiker://empty'}]);",
      flush: true,
    );

    const rule = HikerRule(
      raw: {
        'title': title,
        'url': 'hiker://empty',
        'find_rule': "js:require('$moduleUrl');",
      },
    );
    const context = HikerExecutionContext(
      rule: rule,
      type: HikerExecutionType.home,
      url: 'hiker://empty',
    );
    final result = await HikerRuntimeService(
      store,
      libraryPathOverride: _qjsLibrary,
    ).execute(context);

    expect(result.error, isNull);
    expect(result.items.map((item) => item.title), ['缓存模块已执行']);
  });
}
