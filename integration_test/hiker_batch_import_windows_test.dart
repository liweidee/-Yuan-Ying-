import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const String _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');

String get _hiveRoot => _hiveRootDefine.isNotEmpty
    ? _hiveRootDefine
    : Platform.environment['HIKER_ACTUAL_HIVE_ROOT'] ?? '';
String get _dataRoot => _dataRootDefine.isNotEmpty
    ? _dataRootDefine
    : Platform.environment['HIKER_ACTUAL_DATA_ROOT'] ?? '';
String get _tokens => Platform.environment['HIKER_BATCH_TOKENS'] ?? '';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows 第二批云口令增量导入',
    (tester) async {
      expect(_hiveRoot, isNotEmpty, reason: '缺少 HIKER_ACTUAL_HIVE_ROOT');
      expect(_dataRoot, isNotEmpty, reason: '缺少 HIKER_ACTUAL_DATA_ROOT');
      expect(_tokens.trim(), isNotEmpty, reason: '缺少 HIKER_BATCH_TOKENS');

      Hive.init(_hiveRoot);
      await StorageManager.init();
      HttpClientFactory.init();
      final store = await HikerRuleStore.open(root: Directory(_dataRoot));
      addTearDown(Hive.close);

      final entries = HikerCloudPasteService.extractEntries(_tokens);
      final beforeTitles = store.allRules.map((rule) => rule.title).toSet();
      final result = await HikerImportService(store).importCloudEntries(
        entries,
        conflictPolicy: HikerImportConflictPolicy.skip,
      );
      final afterTitles = store.allRules.map((rule) => rule.title).toSet();
      final addedTitles = afterTitles.difference(beforeTitles).toList()..sort();
      final report = {
        'generatedAt': DateTime.now().toIso8601String(),
        'requestedEntries': [
          for (var index = 0; index < entries.length; index++)
            {
              'index': index + 1,
              'title': entries[index].title ?? '',
            },
        ],
        'requestedCount': entries.length,
        'beforeCount': beforeTitles.length,
        'afterCount': afterTitles.length,
        'addedTitles': addedTitles,
        'imported': result.imported,
        'overwritten': result.overwritten,
        'renamed': result.renamed,
        'skipped': result.skipped,
        'warnings': result.warnings,
        'error': result.error,
      };
      final output = File(
        path.join(
          Directory.current.path,
          'build',
          'hiker-audit',
          'second-batch-import.json',
        ),
      );
      await output.parent.create(recursive: true);
      await output.writeAsString(
        const JsonEncoder.withIndent('  ').convert(report),
        flush: true,
      );
      debugPrint(
        '[HikerBatchImport] entries=${entries.length} '
        'added=${addedTitles.length} skipped=${result.skipped} '
        'warnings=${result.warnings.length} report=${output.path}',
      );
      expect(entries, isNotEmpty);
      expect(result.error, isNull, reason: result.warnings.join('\n'));
      expect(
        afterTitles.length,
        greaterThanOrEqualTo(beforeTitles.length),
        reason: '增量导入不得删除已有规则',
      );
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
