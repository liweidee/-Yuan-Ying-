import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_scanner.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_store.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_trash_service.dart';
import 'package:yuanying/modules/manual_source/views/manual_source_trash_page.dart';
import 'package:yuanying/modules/py_source/models/py_local_source.dart';
import 'package:yuanying/modules/py_source/services/py_source_meta_store.dart';
import 'package:yuanying/modules/py_source/services/py_source_scanner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('yuanying-manual-trash-');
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
    await ManualSourceStore.ensureOpen();
    await PySourceMetaStore.ensureOpen();
  });

  setUp(() async {
    await Hive.box(ManualSourceStore.boxName).clear();
    await Hive.box(ManualSourceStore.orderBoxName).clear();
    await Hive.box(PySourceMetaStore.boxName).clear();
    await ManualSourceTrashService.empty();
    final spider = await ManualSourceScanner.spiderRoot();
    if (spider.existsSync()) await spider.delete(recursive: true);
    await spider.create(recursive: true);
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

  test('local HTML bundle moves to trash and restores as one unit', () async {
    final saved = await ManualSourceScanner.saveHtmlBundle([
      (
        fileName: 'demo.web.json',
        bytes: '{"name":"回收站网页源"}'.codeUnits,
      ),
      (fileName: 'demo.html', bytes: '<html></html>'.codeUnits),
      (fileName: 'demo.js', bytes: 'console.log("demo")'.codeUnits),
    ]);
    expect(saved.length, 3);

    const id = 'manual_html_demo';
    await ManualSourceStore.write(
      id,
      const ManualSourceMeta(
        searchable: 0,
        filterable: 1,
        quickSearch: 0,
        disabled: true,
        ext: 'custom',
      ),
    );
    final item = (await ManualSourceScanner.scanAll()).single;
    expect(await ManualSourceTrashService.count(), 0);

    final entry = await ManualSourceTrashService.moveToTrash(item);

    expect(await ManualSourceTrashService.count(), 1);
    expect(entry.fileCount, 3);
    expect(ManualSourceStore.read(id), isNull);
    expect(await ManualSourceScanner.scanAll(), isEmpty);
    for (final path in saved) {
      expect(File(path).existsSync(), isFalse);
    }

    await ManualSourceTrashService.restore(entry);

    final restored = (await ManualSourceScanner.scanAll()).single;
    expect(restored.id, id);
    expect(restored.disabled, isTrue);
    expect(restored.searchable, 0);
    expect(restored.quickSearch, 0);
    expect(restored.ext, 'custom');
    for (final path in saved) {
      expect(File(path).existsSync(), isTrue);
    }
    expect(await ManualSourceTrashService.count(), 0);
  });

  test('online source keeps metadata and can be restored', () async {
    const id = 'manual_online_restore_test';
    const meta = ManualSourceMeta(
      name: '在线恢复测试',
      api: 'https://example.com/api',
      sourceKey: 'manual_t4_restore_test',
      manualKind: 't4',
      online: true,
      disabled: true,
      runtimeSite: {
        'key': 'manual_t4_restore_test',
        'name': '在线恢复测试',
        'api': 'https://example.com/api',
        'type': 4,
      },
    );
    await ManualSourceStore.write(id, meta);
    final item = (await ManualSourceScanner.scanAll()).single;

    final entry = await ManualSourceTrashService.moveToTrash(item);
    expect(ManualSourceStore.read(id), isNull);
    expect(entry.fileCount, 0);

    await ManualSourceTrashService.restore(entry);

    final restored = ManualSourceStore.read(id)!;
    expect(restored.name, meta.name);
    expect(restored.api, meta.api);
    expect(restored.sourceKey, meta.sourceKey);
    expect(restored.disabled, isTrue);
    expect(restored.runtimeSite, meta.runtimeSite);
    expect(ManualSourceStore.readOrder(), contains(id));
  });

  test('PY source preserves both metadata stores across trash', () async {
    final path = await PySourceScanner.saveBytes(
      'py-trash-test.py',
      'def home(): return []'.codeUnits,
    );
    const manualId = 'manual_py_py-trash-test';
    const pyKey = 'local_py_py-trash-test';
    await ManualSourceStore.write(
      manualId,
      const ManualSourceMeta(
        disabled: true,
        searchable: 0,
        filterable: 1,
        quickSearch: 0,
      ),
    );
    await PySourceMetaStore.write(
      pyKey,
      const PySourceMeta(
        name: '移动端 PY 回收测试',
        title: '移动端标题',
        searchable: 1,
        filterable: 0,
        quickSearch: 1,
        ext: 'custom',
      ),
    );
    final item = (await ManualSourceScanner.scanAll()).single;

    final entry = await ManualSourceTrashService.moveToTrash(item);

    expect(ManualSourceStore.read(manualId), isNull);
    expect(PySourceMetaStore.read(pyKey), isNull);
    expect(await PySourceScanner.scan(), isEmpty);
    expect(await ManualSourceTrashService.count(type: ManualSourceType.py), 1);
    expect(await ManualSourceTrashService.count(type: ManualSourceType.dr3), 0);
    expect(
      (await ManualSourceTrashService.list(
        type: ManualSourceType.py,
      )).single.type,
      ManualSourceType.py,
    );

    await ManualSourceTrashService.restore(entry);

    expect(File(path).existsSync(), isTrue);
    expect(ManualSourceStore.read(manualId)?.disabled, isTrue);
    final restored = (await PySourceScanner.scan(
      metaMap: PySourceMetaStore.readAll(),
    )).single;
    expect(restored.effectiveName, '移动端 PY 回收测试');
    expect(restored.effectiveTitle, '移动端标题');
    expect(restored.effectiveSearchable, 1);
    expect(restored.effectiveFilterable, 0);
    expect(restored.effectiveQuickSearch, 1);
    expect(restored.effectiveExt, 'custom');
  });

  test(
    'permanently deleting a trashed local source removes its files',
    () async {
      final created = await ManualSourceScanner.saveBytes(
        ManualSourceType.dr3,
        'purge-me.js',
        'export default {};'.codeUnits,
      );
      final item = (await ManualSourceScanner.scanAll()).single;
      final entry = await ManualSourceTrashService.moveToTrash(item);
      expect(File(created).existsSync(), isFalse);

      await ManualSourceTrashService.purge(entry);

      expect(await ManualSourceTrashService.count(), 0);
      expect(File(created).existsSync(), isFalse);
      expect(await ManualSourceScanner.scanAll(), isEmpty);
    },
  );

  test('typed empty only removes matching PY trash entries', () async {
    await PySourceScanner.saveBytes(
      'py-only.py',
      'def home(): return []'.codeUnits,
    );
    await ManualSourceScanner.saveBytes(
      ManualSourceType.dr3,
      'keep-dr3.js',
      'export default {};'.codeUnits,
    );
    final items = await ManualSourceScanner.scanAll();
    for (final item in items) {
      await ManualSourceTrashService.moveToTrash(item);
    }
    expect(await ManualSourceTrashService.count(), 2);

    final removed = await ManualSourceTrashService.empty(
      type: ManualSourceType.py,
    );

    expect(removed, 1);
    expect(await ManualSourceTrashService.count(type: ManualSourceType.py), 0);
    expect(
      (await ManualSourceTrashService.list()).single.type,
      ManualSourceType.dr3,
    );
  });

  test('manifest cannot redirect a trashed file outside its entry', () async {
    final created = await ManualSourceScanner.saveBytes(
      ManualSourceType.js,
      'safe-path.js',
      'var rule = {};'.codeUnits,
    );
    final item = (await ManualSourceScanner.scanAll()).single;
    final entry = await ManualSourceTrashService.moveToTrash(item);
    final rootDir = await ManualSourceTrashService.root();
    final manifest = File(
      '${rootDir.path}/${entry.trashId}/'
      '${ManualSourceTrashService.manifestName}',
    );
    final data = Map<String, dynamic>.from(
      jsonDecode(await manifest.readAsString()) as Map,
    );
    data['trashId'] = '../outside';
    await manifest.writeAsString(jsonEncode(data));

    final listed = (await ManualSourceTrashService.list()).single;
    expect(listed.trashId, entry.trashId);
    await ManualSourceTrashService.restore(listed);

    expect(File(created).existsSync(), isTrue);
    expect(Directory('${rootDir.path}/../outside').existsSync(), isFalse);
  });

  testWidgets('route and empty trash page are available', (tester) async {
    expect(
      AppPages.routes.any((page) => page.name == AppPages.manualSourceTrash),
      isTrue,
    );
    Get.put(ManualSourceController());
    addTearDown(() {
      Get.delete<ManualSourceController>(force: true);
    });

    await tester.pumpWidget(
      const GetMaterialApp(home: ManualSourceTrashPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('手动源回收站'), findsOneWidget);
    expect(find.text('回收站是空的'), findsOneWidget);
  });

  testWidgets('PY route scopes the empty trash page to PY sources', (
    tester,
  ) async {
    Get.put(ManualSourceController());
    addTearDown(() {
      Get.delete<ManualSourceController>(force: true);
    });
    await tester.pumpWidget(
      GetMaterialApp(
        getPages: [
          GetPage(
            name: '/py-trash',
            page: () => const ManualSourceTrashPage(),
          ),
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Get.toNamed(
              '/py-trash',
              arguments: ManualSourceType.py,
            ),
            child: const Text('打开 PY 回收站'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开 PY 回收站'));
    await tester.pumpAndSettle();

    expect(find.text('PY 源回收站'), findsOneWidget);
    expect(find.text('PY 源回收站是空的'), findsOneWidget);
  });
}
