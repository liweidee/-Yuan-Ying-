import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_control_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.fromMillisecondsSinceEpoch(0);
  final items = <ManualSourceItem>[
    ManualSourceItem(
      type: ManualSourceType.py,
      name: 'python-one',
      path: 'https://example.com/one.py',
      size: 0,
      modified: now,
      storageId: 'manual_online_1',
      sourceKey: 'manual_py_one',
      online: true,
    ),
    ManualSourceItem(
      type: ManualSourceType.py,
      name: 'python-disabled',
      path: 'https://example.com/disabled.py',
      size: 0,
      modified: now,
      storageId: 'manual_online_2',
      sourceKey: 'manual_py_disabled',
      online: true,
      disabled: true,
    ),
    ManualSourceItem(
      type: ManualSourceType.dr3,
      name: 'dr3-source',
      path: 'https://example.com/dr3.js',
      size: 0,
      modified: now,
      storageId: 'manual_online_3',
      sourceKey: 'manual_dr3_source',
      online: true,
    ),
    ManualSourceItem(
      type: ManualSourceType.js,
      name: 'cat-source',
      path: 'https://example.com/cat.js',
      size: 0,
      modified: now,
      storageId: 'manual_online_4',
      sourceKey: 'catvod_manual_js_cat-source',
      online: true,
    ),
  ];

  test('filters PY sources', () {
    final result = ManualSourceControlService.filter(items, type: 'py');
    expect(result.map((item) => item.name), ['python-one', 'python-disabled']);
    expect(
      ManualSourceControlService.filter(items, type: 'python').length,
      2,
    );
  });

  test('filters disabled and enabled sources', () {
    expect(
      ManualSourceControlService.filter(items, disabled: true).single.name,
      'python-disabled',
    );
    expect(
      ManualSourceControlService.filter(items, disabled: false).length,
      3,
    );
  });

  test('searches names and source keys with a limit', () {
    final result = ManualSourceControlService.filter(
      items,
      search: 'python',
      limit: 1,
    );
    expect(result.length, 1);
    expect(result.single.type, ManualSourceType.py);
  });

  test('accepts CAT aliases for JS sources', () {
    expect(
      ManualSourceControlService.filter(items, type: 'cat').single.name,
      'cat-source',
    );
    expect(
      ManualSourceControlService.filter(items, type: 'catvod').single.name,
      'cat-source',
    );
  });

  test('normalizes safe local source filenames', () {
    expect(
      ManualSourceControlService.normalizeLocalFileName(
        ManualSourceType.py,
        '../bad:name.py',
      ),
      'bad_name.py',
    );
    expect(
      ManualSourceControlService.normalizeLocalFileName(
        ManualSourceType.dr3,
        'source.js',
      ),
      'source.js',
    );
    expect(
      ManualSourceControlService.normalizeLocalFileName(
        ManualSourceType.html,
        'web-source',
      ),
      'web-source.html',
    );
    expect(
      () => ManualSourceControlService.normalizeLocalFileName(
        ManualSourceType.html,
        'orphan.js',
      ),
      throwsArgumentError,
    );
    expect(
      () => ManualSourceControlService.normalizeLocalFileName(
        ManualSourceType.py,
        '_lib',
      ),
      throwsArgumentError,
    );
  });

  group('local source files', () {
    late Directory tempDir;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('yuanying-source-test-');
      Hive.init(tempDir.path);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async {
              if (call.method == 'getApplicationSupportDirectory') {
                return tempDir.path;
              }
              return null;
            },
          );
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await Hive.close();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('creates, reads and overwrites a local source', () async {
      final created = await ManualSourceControlService.createLocal(
        type: 'dr3',
        name: 'AI 测试源',
        content: 'export default { home() { return []; } };',
      );
      expect(created.isLocalFile, isTrue);
      expect(created.type, ManualSourceType.dr3);

      final original = await ManualSourceControlService.read(created.id);
      expect(original['bytes'], greaterThan(0));
      expect(original['content'], contains('home()'));

      const fixed = 'export default { home() { return [{name: "已修复"}]; } };';
      final updated = await ManualSourceControlService.writeLocal(
        created.id,
        content: fixed,
      );
      expect(updated.path, created.path);
      expect(await File(created.path).readAsString(), fixed);
    });

    test('creates, repairs and deletes a local CAT source', () async {
      final created = await ManualSourceControlService.createLocal(
        type: 'cat',
        name: 'CAT 生命周期测试',
        content:
            'var rule = { title: "old", home: function() { return {}; } };',
      );
      expect(created.type, ManualSourceType.js);
      expect(created.sourceKey, startsWith('catvod_'));

      final original = await ManualSourceControlService.read(created.id);
      expect(original['content'], contains('var rule'));

      const fixed =
          'var rule = { title: "fixed", home: function() { return { class: [] }; } };';
      await ManualSourceControlService.writeLocal(
        created.id,
        content: fixed,
      );
      expect(await File(created.path).readAsString(), fixed);

      await ManualSourceControlService.delete(created.id);
      expect(File(created.path).existsSync(), isFalse);
      expect(
        await ManualSourceControlService.list(
          type: 'cat',
          search: 'CAT 生命周期测试',
        ),
        isEmpty,
      );
    });

    test('creates, repairs and deletes a local DR2 source', () async {
      final created = await ManualSourceControlService.createLocal(
        type: 'dr2',
        name: 'DR2 生命周期测试',
        content:
            'var rule = { title: "old", home: function() { return {}; } };',
      );
      expect(created.type, ManualSourceType.dr2);

      const fixed =
          'var rule = { title: "fixed", home: function() { return { class: [] }; } };';
      await ManualSourceControlService.writeLocal(
        created.id,
        content: fixed,
      );
      expect(await File(created.path).readAsString(), fixed);

      await ManualSourceControlService.delete(created.id);
      expect(File(created.path).existsSync(), isFalse);
      expect(
        await ManualSourceControlService.list(
          type: 'dr2',
          search: 'DR2 生命周期测试',
        ),
        isEmpty,
      );
    });
  });
}
