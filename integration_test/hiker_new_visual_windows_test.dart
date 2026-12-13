import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const String _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');
const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('新视觉影院相对链接和详情解析', () async {
    final temp = await Directory.systemTemp.createTemp(
      'yuanying_hiker_new_visual_',
    );
    final hiveCopy = Directory(path.join(temp.path, 'hive'));
    final dataCopy = Directory(path.join(temp.path, 'data'));
    await _copyHiveFiles(
      Directory(_env(_hiveRootDefine, 'HIKER_ACTUAL_HIVE_ROOT')),
      hiveCopy,
    );
    await _copyDirectory(
      Directory(_env(_dataRootDefine, 'HIKER_ACTUAL_DATA_ROOT')),
      dataCopy,
    );
    Hive.init(hiveCopy.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: dataCopy);
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: _env(_qjsLibraryDefine, 'HIKER_QJS_LIB'),
    );
    try {
      final rule = store.rule('新视觉影院');
      expect(rule, isNotNull);
      final controller = HikerContentController(
        rule!,
        store,
        runtime: runtime,
      );
      for (var attempt = 0; attempt < 3; attempt++) {
        await controller.refreshPage();
        if (controller.error.value.isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(controller.error.value, isEmpty);
      final card = controller.items.firstWhere(
        (item) =>
            item.colType.startsWith('movie_') && item.url.startsWith('http'),
      );
      debugPrint('[NewVisual] card=${card.title} url=${card.url}');
      final htmlProbe = await runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.eval,
          url: card.url,
          scriptOverride:
              "var h=request('${card.url}');"
              "var list=pdfa(h,'.module-items&&.module-item');"
              "return JSON.stringify({html:typeof h,list:typeof list,"
              "size:list.length,first:typeof list[0],"
              "title:list.length?pdfh(list[0],'a&&title'):'',"
              "header:pdfh(h,'.module-info-item,6&&Text')});",
        ),
      );
      debugPrint(
        '[NewVisual] probe=${htmlProbe.rawResult} error=${htmlProbe.error}',
      );
      await controller.openItem(card);
      debugPrint(
        '[NewVisual] error=${controller.error.value}\n'
        '[NewVisual] actionError=${controller.lastActionError.value}\n'
        '[NewVisual] target=${controller.lastActionTarget.value}\n'
        '[NewVisual] items=${controller.items.map((item) => '${item.colType} | ${item.title} | ${item.url}').join('\n')}',
      );
      expect(controller.error.value, isEmpty);
      expect(controller.items, isNotEmpty);
    } finally {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

String _env(String define, String name) {
  return define.isNotEmpty ? define : Platform.environment[name] ?? '';
}

Future<void> _copyHiveFiles(Directory source, Directory target) async {
  await target.create(recursive: true);
  if (!source.existsSync()) return;
  await for (final entity in source.list(followLinks: false)) {
    if (entity is! File ||
        !path.basename(entity.path).startsWith('hiker_rules')) {
      continue;
    }
    await entity.copy(path.join(target.path, path.basename(entity.path)));
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  if (!source.existsSync()) return;
  await for (final entity in source.list(
    recursive: true,
    followLinks: false,
  )) {
    final relative = path.relative(entity.path, from: source.path);
    final destination = path.join(target.path, relative);
    if (entity is Directory) {
      await Directory(destination).create(recursive: true);
    } else if (entity is File) {
      await File(destination).parent.create(recursive: true);
      await entity.copy(destination);
    }
  }
}
