import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_import_plan.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/models/online_source_draft.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_scanner.dart';
import 'package:yuanying/modules/manual_source/widgets/manual_source_edit_dialog.dart';

void main() {
  group('ManualSourceImportParser', () {
    test('classifies DSPlayer online sources and skips local paths', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode({
          'sites': [
            {
              'key': 'drpyS_demo',
              'name': 'T4 Demo',
              'api': 'https://example.com/api/demo',
              'ext': '',
              'sourceType': 't4',
              'more': {
                'actions': ['play'],
              },
            },
            {
              'key': 'catvod_demo',
              'name': 'JS Demo',
              'api': 'https://example.com/demo.js',
              'ext': '',
              'sourceType': 'qjs-online',
            },
            {
              'key': 'local_web_demo',
              'name': 'Local Web',
              'api': r'C:\Users\demo\spider\html\demo.html',
              'ext': '',
              'sourceType': 'web',
            },
            {
              'key': 'web_demo',
              'name': 'Remote Web',
              'api': 'https://example.com/',
              'ext': '',
              'sourceType': 'web',
            },
          ],
        }),
        const [],
      );

      expect(plan.total, 4);
      expect(plan.candidates.map((e) => e.type), [
        ManualSourceType.t4,
        ManualSourceType.js,
        ManualSourceType.html,
      ]);
      expect(plan.issues.single.name, 'Local Web');
      expect(plan.candidates.first.entryUri, 'https://example.com/api/demo');
      expect(plan.candidates.first.site['more'], isNotNull);
      expect(plan.candidates[1].key, 'catvod_demo');
      expect(plan.candidates[1].site['type'], 3);
      expect(plan.candidates[1].site['lang'], 'js');
      expect(plan.candidates.last.entryUri, 'web://https://example.com/');
    });

    test('detects duplicate keys inside one import', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode([
          {
            'key': 'same',
            'name': 'First',
            'api': 'https://example.com/one',
            'sourceType': 't4',
          },
          {
            'key': 'same',
            'name': 'Second',
            'api': 'https://example.com/two',
            'sourceType': 't4',
          },
        ]),
        const [],
      );

      expect(plan.candidates, hasLength(1));
      expect(plan.issues.single.reason, contains('key 重复'));
    });

    test('maps DR2 script URL to entry URI and preserves runtime site', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode({
          'sites': [
            {
              'key': 'drpy2_demo',
              'name': 'DR2 Demo',
              'api': 'https://example.com/drpy2.min.js',
              'ext': 'https://example.com/source.js',
              'sourceType': 'qjs-online',
            },
          ],
        }),
        const [],
      );

      expect(plan.candidates.single.type, ManualSourceType.dr2);
      expect(
        plan.candidates.single.entryUri,
        'https://example.com/source.js',
      );
      expect(plan.candidates.single.site['ext'], contains('source.js'));
    });

    test('accepts built-in csp interfaces from jar-online entries', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode({
          'sites': [
            {
              'key': 'movie-heaven',
              'name': '电影天堂',
              'api': 'csp_AppCMS',
              'ext': 'https://example.com/api.php/app/',
              'sourceType': 'jar-online',
              'jarUrl': 'https://example.com/runtime.jar',
            },
          ],
        }),
        const [],
      );

      expect(plan.issues, isEmpty);
      expect(plan.candidates.single.type, ManualSourceType.xbpq);
      expect(plan.candidates.single.site['api'], 'csp_AppCMS');
      expect(plan.candidates.single.site['jarUrl'], isNotNull);
    });

    test('normalizes generic JS keys for the CatVod runtime', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode({
          'sites': [
            {
              'key': 'demo-js',
              'name': 'Demo JS',
              'api': 'https://example.com/source.js',
              'sourceType': 'qjs-online',
            },
          ],
        }),
        const [],
      );

      expect(plan.candidates.single.key, 'catvod_demo-js');
      expect(plan.candidates.single.site['originalKey'], 'demo-js');
    });

    test('uses exported manualKind to disambiguate online DR3', () {
      final plan = ManualSourceImportParser.prepare(
        jsonEncode({
          'sites': [
            {
              'key': 'manual_dr3_demo',
              'name': 'DR3 Demo',
              'api': 'https://example.com/source.js',
              'ext': '',
              'sourceType': 'qjs-online',
              'manualKind': 'dr3',
            },
          ],
        }),
        const [],
      );

      expect(plan.candidates.single.type, ManualSourceType.dr3);
      expect(plan.candidates.single.site['lang'], 'dr3');
    });
  });

  test('web address accepts both direct and web scheme', () {
    expect(
      OnlineSourceDraft.isAcceptableAddress(
        ManualSourceType.html,
        'https://example.com/',
      ),
      isTrue,
    );
    expect(
      OnlineSourceDraft.isAcceptableAddress(
        ManualSourceType.html,
        'web://https://example.com/',
      ),
      isTrue,
    );
    expect(
      OnlineSourceDraft.normalizeAddress(
        ManualSourceType.html,
        'https://example.com/',
      ),
      'web://https://example.com/',
    );
  });

  test('all non-web online types expose and apply ext', () {
    for (final type in ManualSourceType.values) {
      final draft = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: 'https://example.com/source',
        ext: 'https://example.com/ext.js',
      );
      expect(draft.acceptsExt, type != ManualSourceType.html);
    }

    final dr2 = OnlineSourceDraft(
      type: ManualSourceType.dr2,
      name: 'DR2',
      api: '',
      ext: 'https://example.com/config.json',
    ).buildRuntimeSite(key: 'drpy2_demo');
    expect(dr2['api'], 'assets://js/lib/drpy2/drpy2.min.js');
    expect(dr2['ext'], 'https://example.com/config.json');

    final dr2WithoutExt = OnlineSourceDraft(
      type: ManualSourceType.dr2,
      name: 'DR2',
      api: 'https://example.com/dr2.js',
    ).buildRuntimeSite(key: 'drpy2_demo');
    expect(dr2WithoutExt.containsKey('ext'), isFalse);

    final xbpq = OnlineSourceDraft(
      type: ManualSourceType.xbpq,
      name: 'XBPQ',
      api: '',
      ext: 'https://example.com/ext.json',
    ).buildRuntimeSite(key: 'xbpq_demo');
    expect(xbpq['api'], 'csp_XBPQ');
    expect(xbpq['ext'], 'https://example.com/ext.json');

    final t4WithoutExt = OnlineSourceDraft(
      type: ManualSourceType.t4,
      name: 'T4',
      api: 'https://example.com/api',
    ).buildRuntimeSite(key: 'manual_t4_demo');
    expect(t4WithoutExt.containsKey('ext'), isFalse);
  });

  test('DR2 and DR3 use built-in libraries and require crawler ext URLs', () {
    for (final type in [ManualSourceType.dr2, ManualSourceType.dr3]) {
      final valid = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: '',
        ext: 'https://example.com/crawler.js',
      );
      expect(valid.hasValidConfiguration, isTrue);
      expect(
        valid.buildRuntimeSite(key: 'demo')['api'],
        type == ManualSourceType.dr2
            ? 'assets://js/lib/drpy2/drpy2.min.js'
            : 'assets://js/lib/drpy3/drpy3-qjs.bundle.js',
      );
      expect(
        valid.buildRuntimeSite(key: 'demo')['ext'],
        'https://example.com/crawler.js',
      );

      final missingExt = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: '',
      );
      expect(missingExt.hasValidConfiguration, isFalse);
    }
  });

  test('XBPQ and XYQ require ext and generate API automatically', () {
    for (final type in [ManualSourceType.xbpq, ManualSourceType.xyq]) {
      final missingExt = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: '',
      );
      expect(missingExt.usesAutomaticApi, isTrue);
      expect(missingExt.hasValidConfiguration, isFalse);

      final valid = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: '',
        ext: 'https://example.com/spider.json',
      );
      expect(valid.hasValidConfiguration, isTrue);
      expect(
        valid.automaticApi,
        type == ManualSourceType.xbpq ? 'csp_XBPQ' : 'csp_XYQHiker',
      );

      final localPath = OnlineSourceDraft(
        type: type,
        name: 'Demo',
        api: '',
        ext: r'C:\spider\demo.json',
      );
      expect(localPath.hasValidConfiguration, isFalse);
    }
  });

  test('manual source metadata round-trips online runtime data', () {
    const meta = ManualSourceMeta(
      name: 'Demo',
      api: 'web://https://example.com/',
      sourceKey: 'manual_web_demo',
      manualKind: 'html',
      online: true,
      runtimeSite: {'key': 'manual_web_demo', 'type': 4},
    );

    final decoded = ManualSourceMeta.fromJson(
      Map<String, dynamic>.from(meta.toJson()),
    );
    expect(decoded.online, isTrue);
    expect(decoded.sourceKey, 'manual_web_demo');
    expect(decoded.runtimeSite?['type'], 4);
  });

  test('same-name online sources keep distinct internal ids', () {
    ManualSourceItem source(String id) => ManualSourceItem(
      type: ManualSourceType.t4,
      name: '同名源',
      path: 'https://example.com/$id',
      size: 0,
      modified: DateTime.fromMillisecondsSinceEpoch(0),
      storageId: id,
      sourceKey: id,
      online: true,
    );

    expect(source('manual_online_1').id, isNot(source('manual_online_2').id));
  });

  test('dialog labels are detailed while tab labels stay short', () {
    expect(ManualSourceType.t4.dialogLabel, 'T4 接口');
    expect(ManualSourceType.html.dialogLabel, 'HTML 网页源');
    expect(ManualSourceType.t4.label, 'T4');
    expect(ManualSourceType.html.label, 'HTML');
  });

  test('invert selection only applies to the visible filtered list', () {
    final controller = ManualSourceController();
    ManualSourceItem source(String id, ManualSourceType type) =>
        ManualSourceItem(
          type: type,
          name: id,
          path: 'https://example.com/$id',
          size: 0,
          modified: DateTime.fromMillisecondsSinceEpoch(0),
          storageId: id,
          sourceKey: id,
          online: true,
        );

    controller.all.addAll([
      source('a', ManualSourceType.t4),
      source('b', ManualSourceType.t4),
      source('c', ManualSourceType.html),
    ]);
    controller.search.value = 'a';
    expect(controller.canReorder, isFalse);
    controller.search.value = '';
    controller.setFilterType(ManualSourceType.t4);
    controller.enterSelection('a');
    controller.invertSelection();

    expect(controller.selectedIds.toList(), ['b']);
    expect(controller.selectionMode.value, isTrue);

    controller.selectAll();
    controller.invertSelection();
    expect(controller.selectedIds, isEmpty);
    expect(controller.selectionMode.value, isTrue);

    controller.exitSelection();
    expect(controller.selectionMode.value, isFalse);
  });

  test('controller exports online runtime fields and local web companion', () {
    final controller = ManualSourceController();
    controller.all.addAll([
      ManualSourceItem(
        type: ManualSourceType.js,
        name: '在线 JS',
        path: 'https://example.com/source.js',
        size: 0,
        modified: DateTime.fromMillisecondsSinceEpoch(0),
        storageId: 'manual_online_1',
        sourceKey: 'catvod_online_js',
        online: true,
        runtimeSite: {
          'key': 'catvod_online_js',
          'name': '在线 JS',
          'api': 'https://example.com/source.js',
          'type': 3,
          'lang': 'js',
          'originalKey': 'online_js',
          'more': {
            'actions': ['play'],
          },
        },
      ),
      ManualSourceItem(
        type: ManualSourceType.html,
        name: 'local-web',
        path: '/tmp/local-web.html',
        size: 1,
        modified: DateTime.fromMillisecondsSinceEpoch(0),
        storageId: 'manual_html_local-web',
        sourceKey: 'manual_html_local-web',
      ),
    ]);

    final exported = controller.exportSites();
    expect(exported.first['key'], 'online_js');
    expect(exported.first['sourceType'], 'qjs-online');
    expect(exported.first['manualKind'], 'js');
    expect(exported.first['originalKey'], isNull);
    expect(exported.last['sourceType'], 'web');
    expect(exported.last['ext'], '/tmp/local-web.js');
  });

  test('local DR3 exports built-in library API and crawler path ext', () {
    final controller = ManualSourceController();
    controller.all.add(
      ManualSourceItem(
        type: ManualSourceType.dr3,
        name: 'demo-dr3',
        path: '/tmp/demo-dr3.js',
        size: 1,
        modified: DateTime.fromMillisecondsSinceEpoch(0),
        storageId: 'manual_dr3_demo-dr3',
        sourceKey: 'manual_dr3_demo-dr3',
      ),
    );

    final exported = controller.exportSites().single;
    expect(exported['sourceType'], 'drpy3-local');
    expect(exported['api'], 'assets://js/lib/drpy3/drpy3-qjs.bundle.js');
    expect(exported['ext'], '/tmp/demo-dr3.js');
  });

  test('dependency library files are excluded from local source lists', () {
    expect(
      ManualSourceScanner.isDependencyLibrary('/tmp/_lib.utils.js'),
      isTrue,
    );
    expect(
      ManualSourceScanner.isDependencyLibrary(r'C:\spider\_lib.a.js'),
      isTrue,
    );
    expect(ManualSourceScanner.isDependencyLibrary('/tmp/source.js'), isFalse);
  });

  testWidgets('local library-backed dialogs hide ext while PY keeps it', (
    tester,
  ) async {
    Future<void> openDialog(ManualSourceType type) async {
      final source = ManualSourceItem(
        type: type,
        name: 'demo',
        path: '/tmp/demo.${type.ext}',
        size: 1,
        modified: DateTime.fromMillisecondsSinceEpoch(0),
        storageId: 'manual_${type.name}_demo',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showManualSourceEditDialog(context, existing: source),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    for (final type in [
      ManualSourceType.dr2,
      ManualSourceType.dr3,
      ManualSourceType.xbpq,
      ManualSourceType.xyq,
    ]) {
      await openDialog(type);
      expect(find.textContaining('ext 配置'), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    }

    await openDialog(ManualSourceType.py);
    expect(find.textContaining('ext 配置'), findsOneWidget);
  });
}
