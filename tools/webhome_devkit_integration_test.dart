import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:yuanying/modules/web_tab/models/ds_env.dart';
import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/modules/web_tab/models/webhome_runtime_entry.dart';
import 'package:yuanying/modules/web_tab/models/webhome_site.dart';
import 'package:yuanying/modules/web_tab/services/ds_bridge_service.dart';
import 'package:yuanying/modules/web_tab/services/webhome_extension_registry.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';

void main() {
  late Directory devkitRoot;
  late Directory tempDir;
  var syntaxFileIndex = 0;

  WebHomeSite siteFor(String key) {
    return WebHomeSite(
      key: key,
      name: key,
      homePage: 'https://example.com/',
      header: const {},
      chromeMode: WebHomeChromeMode.normal,
      extensions: const [],
      runtimeKind: WebTabRuntimeKind.webHome,
      raw: const {},
    );
  }

  Future<WebHomeRuntimeEntry> prepareWithUserSources(
    String siteKey,
    List<Map<String, dynamic>> sources,
  ) async {
    await WebHomeStore.saveUserSources(sources);
    return WebHomeExtensionRegistry.prepare(siteFor(siteKey));
  }

  void expectReadyExtensions(
    WebHomeRuntimeEntry entry, {
    int? count,
  }) {
    final ready = entry.extensions
        .where(
          (e) =>
              e.state == WebHomeExtensionState.ready ||
              e.state == WebHomeExtensionState.injected,
        )
        .toList();
    expect(ready, isNotEmpty);
    if (count != null) expect(ready, hasLength(count));
    final failedLogs = WebHomeStore.extensionLogs.where(
      (e) => e['message']?.toString() == '扩展源加载失败',
    );
    expect(failedLogs, isEmpty);
  }

  Future<void> expectJsSyntax(String source, String label) async {
    final file = File(
      '${tempDir.path}/generated_${syntaxFileIndex++}.js',
    );
    await file.writeAsString(source, flush: true);
    final result = Process.runSync('node', ['--check', file.path]);
    expect(
      result.exitCode,
      0,
      reason: '$label JS 语法检查失败：${result.stderr}',
    );
  }

  Future<void> checkEntrySyntax(WebHomeRuntimeEntry entry, String label) {
    return expectJsSyntax(
      [
        entry.startCode,
        entry.endCode,
        entry.idleCode,
      ].join('\n'),
      label,
    );
  }

  Map<String, dynamic> readJsonObject(File file) {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) {
      throw FormatException('${file.path} 不是 JSON 对象');
    }
    return Map<String, dynamic>.from(decoded);
  }

  List<File> manifestFiles() {
    final root = Directory('${devkitRoot.path}/examples/extensions');
    return root
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((e) => e.path.toLowerCase().endsWith('.manifest.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  List<File> scriptFiles() {
    final roots = [
      Directory('${devkitRoot.path}/examples/extensions'),
      Directory('${devkitRoot.path}/templates/extensions'),
    ];
    return roots
        .expand(
          (dir) => dir.listSync(recursive: true, followLinks: false),
        )
        .whereType<File>()
        .where((e) => e.path.toLowerCase().endsWith('.js'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  setUpAll(() async {
    final configured = Platform.environment['WEBHOME_DEVKIT_PATH']?.trim();
    if (configured == null || configured.isEmpty) {
      fail('缺少 WEBHOME_DEVKIT_PATH 环境变量');
    }
    devkitRoot = Directory(configured);
    expect(
      devkitRoot.existsSync(),
      isTrue,
      reason: 'WebHome DevKit 目录不存在：${devkitRoot.path}',
    );
    expect(
      Directory('${devkitRoot.path}/examples/extensions').existsSync(),
      isTrue,
    );
    expect(
      Directory('${devkitRoot.path}/templates/extensions').existsSync(),
      isTrue,
    );
    final node = Process.runSync('node', ['--version']);
    expect(
      node.exitCode,
      0,
      reason: '脚本语法测试需要 Node.js：${node.stderr}',
    );

    tempDir = Directory.systemTemp.createTempSync(
      'yuanying_webhome_devkit_',
    );
    Hive.init(tempDir.path);
    await WebHomeStore.ensureOpen();
  });

  setUp(() async {
    await Hive.box(WebHomeStore.configBoxName).clear();
    await Hive.box(WebHomeStore.userSourceBoxName).clear();
    await Hive.box(WebHomeStore.settingsBoxName).clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('DevKit 的 manifest 与相对脚本文件全部可解析', () async {
    final manifests = manifestFiles();
    expect(manifests.length, greaterThanOrEqualTo(4));

    for (var i = 0; i < manifests.length; i++) {
      final manifest = manifests[i];
      final json = readJsonObject(manifest);
      final extensions = json['extensions'];
      expect(extensions, isA<List>(), reason: manifest.path);
      final extensionMaps = (extensions as List).whereType<Map>().toList();
      expect(extensionMaps, isNotEmpty, reason: manifest.path);

      for (final extension in extensionMaps) {
        final scripts = extension['js'];
        expect(scripts, isA<List>(), reason: manifest.path);
        for (final script in scripts as List) {
          final path = File(
            '${manifest.parent.path}/${script.toString()}',
          ).absolute.path;
          expect(
            File(path).existsSync(),
            isTrue,
            reason: '${manifest.path} 引用了不存在的脚本 $script',
          );
        }
      }

      final entry = await prepareWithUserSources('manifest-$i', [
        {
          'id': 'manifest-source-$i',
          'name': manifest.parent.basename,
          'manifestUrl': manifest.uri.toString(),
        },
      ]);
      expectReadyExtensions(entry, count: extensionMaps.length);
      await checkEntrySyntax(entry, manifest.path);
      await Hive.box(WebHomeStore.userSourceBoxName).clear();
      await Hive.box(WebHomeStore.settingsBoxName).clear();
    }
  });

  test('源影 WebHome 自检扩展可包装且脚本语法有效', () async {
    final manifest = File(
      '${Directory.current.path}/tools/webhome_win_probe/manifest.json',
    ).absolute;
    expect(manifest.existsSync(), isTrue, reason: manifest.path);

    final entry = await prepareWithUserSources('self-test-site', [
      {
        'id': 'yuanying-webhome-selftest',
        'name': '源影 WebHome 自检',
        'manifestUrl': manifest.uri.toString(),
      },
    ]);

    expectReadyExtensions(entry, count: 1);
    expect(entry.endCode, contains('源影 WebHome 自检'));
    expect(entry.endCode, contains('扩展脚本已执行'));
    await checkEntrySyntax(entry, '源影 WebHome 自检扩展');
  });

  test('三种 WebHome 注入时机分别进入正确代码桶', () async {
    final manifest = File(
      '${Directory.current.path}/tools/webhome_win_probe/timing.manifest.json',
    ).absolute;
    expect(manifest.existsSync(), isTrue, reason: manifest.path);

    final entry = await prepareWithUserSources('timing-site', [
      {
        'id': 'yuanying-webhome-timing-source',
        'name': 'WebHome 注入时机自检',
        'manifestUrl': manifest.uri.toString(),
      },
    ]);

    expectReadyExtensions(entry, count: 4);
    expect(entry.startCode, contains('yuanying-timing-start'));
    expect(entry.endCode, contains('yuanying-timing-end'));
    expect(entry.endCode, contains('yuanying-timing-dependent'));
    expect(entry.idleCode, contains('yuanying-timing-idle'));
    expect(entry.startCode, isNot(contains('yuanying-timing-end')));
    expect(entry.endCode, isNot(contains('yuanying-timing-idle')));
    await checkEntrySyntax(entry, 'WebHome 注入时机自检');
  });

  test('添加方式：链接 manifest', () async {
    final manifest = File(
      '${devkitRoot.path}/examples/extensions/pomo/pomo.manifest.json',
    );
    final entry = await prepareWithUserSources('link-site', [
      {
        'id': 'link-pomo',
        'name': 'Pomo manifest',
        'manifestUrl': manifest.uri.toString(),
      },
    ]);

    expectReadyExtensions(entry, count: 1);
    expect(entry.endCode, isNotEmpty);
    await checkEntrySyntax(entry, '链接 manifest');
  });

  test('添加方式：JSON manifest', () async {
    final manifest = File(
      '${devkitRoot.path}/examples/extensions/gying/gying-extension.manifest.json',
    );
    final json = readJsonObject(manifest);
    final entry = await prepareWithUserSources('json-site', [
      {
        ...json,
        'id': 'json-gying',
        'name': 'Gying JSON manifest',
        'sourceBase': manifest.uri.toString(),
      },
    ]);

    expectReadyExtensions(entry, count: 1);
    expect(entry.startCode, isNotEmpty);
    await checkEntrySyntax(entry, 'JSON manifest');
  });

  test('添加方式：脚本文件或内联代码', () async {
    final script = File(
      '${devkitRoot.path}/examples/extensions/ymvid/ymvid.com.js',
    );
    final code = script.readAsStringSync();
    final entry = await prepareWithUserSources('code-site', [
      {
        'id': 'code-ymvid',
        'name': 'Ymvid code',
        'runAt': 'document-end',
        'code': code,
      },
    ]);

    expectReadyExtensions(entry, count: 1);
    expect(entry.endCode, contains('ymvid'));
    await checkEntrySyntax(entry, '脚本文件或内联代码');
  });

  test('添加方式：表单并指定匹配站点', () async {
    final script = File(
      '${devkitRoot.path}/examples/extensions/dm-xueximeng/dm.xueximeng.com.js',
    );
    final entry = await prepareWithUserSources('form-site', [
      {
        'id': 'form-dm',
        'name': 'Xueximeng form',
        'version': '1.0.0',
        'runAt': 'document-end',
        'cspKeyRegex': [r'^form-site$'],
        'code': script.readAsStringSync(),
      },
    ]);

    expectReadyExtensions(entry, count: 1);
    await checkEntrySyntax(entry, '表单添加');
  });

  test('添加方式：站点级 extensions', () async {
    final manifest = File(
      '${devkitRoot.path}/examples/extensions/pomo/pomo.manifest.json',
    );
    final entry = await WebHomeExtensionRegistry.prepare(
      WebHomeSite(
        key: 'site-level',
        name: 'Site level',
        homePage: 'https://example.com/',
        header: const {},
        chromeMode: WebHomeChromeMode.normal,
        extensions: [
          {'manifestUrl': manifest.uri.toString()},
        ],
        runtimeKind: WebTabRuntimeKind.webHome,
        raw: const {},
      ),
    );

    expectReadyExtensions(entry, count: 1);
    await checkEntrySyntax(entry, '站点级 extensions');
  });

  test('添加方式：全局 webHomeExtensions', () async {
    final manifest = File(
      '${devkitRoot.path}/examples/extensions/gying/gying-extension.manifest.json',
    );
    await WebHomeStore.saveGlobalExtensions([
      {
        'id': 'global-gying',
        'name': 'Global Gying',
        'manifestUrl': manifest.uri.toString(),
        'cspKeyRegex': [r'^global-site$'],
        'enabled': true,
      },
    ]);
    final entry = await WebHomeExtensionRegistry.prepare(
      siteFor('global-site'),
    );

    expectReadyExtensions(entry, count: 1);
    expect(entry.startCode, isNotEmpty);
    await checkEntrySyntax(entry, '全局 webHomeExtensions');
  });

  test('DevKit 全部示例与模板脚本通过 Node 语法检查', () {
    final scripts = scriptFiles();
    expect(scripts.length, greaterThanOrEqualTo(13));
    for (final script in scripts) {
      final result = Process.runSync('node', ['--check', script.path]);
      expect(
        result.exitCode,
        0,
        reason: '${script.path} 语法检查失败：${result.stderr}',
      );
    }
  });

  test('能力展示首页引用的核心 WebHome API 已由 SDK 暴露', () async {
    final source = DsBridgeService.buildSkeleton(
      DsEnv(
        version: 'devkit-test',
        platform: 'windows',
        isTv: false,
        isMobile: false,
        gwPort: 5575,
        safeInsets: const {'top': 0, 'bottom': 0, 'left': 0, 'right': 0},
      ),
    );
    final homepage = File(
      '${devkitRoot.path}/templates/homepages/app-capabilities-showcase.html',
    ).readAsStringSync();

    final apiMarkers = {
      'fm.req': 'req: function',
      'fm.res': 'res: function',
      'fm.play': 'play: function',
      'fm.vodInline': 'vodInline: function',
      'fm.pan.play': 'play: function(o)',
      'fm.ui.getViewport': 'getViewport: function',
    };
    for (final entry in apiMarkers.entries) {
      if (homepage.contains(entry.key)) {
        expect(
          source,
          contains(entry.value),
          reason: 'SDK 缺少 ${entry.key}',
        );
      }
    }
    await expectJsSyntax(source, 'SDK bridge');
  });
}

extension on Directory {
  String get basename {
    final normalized = path.replaceAll('\\', '/');
    return normalized.substring(normalized.lastIndexOf('/') + 1);
  }
}
