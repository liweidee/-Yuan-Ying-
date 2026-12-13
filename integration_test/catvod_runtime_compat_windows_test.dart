import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qjs_ultra/qjs_ultra.dart';
import 'package:yuanying/t4/services/qjs_catvod_runtime_js.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('CatVod 原有 pdfh/pdfa/pd/pdfl 语义无回归', (tester) async {
    final libraryPath = _qjsLibraryPath();
    expect(libraryPath, isNotNull, reason: '未找到 quickjs_bridge.dll');
    final engine = QuickjsEngine.createWith(
      const JsEngineConfig(
        stackSize: 1024 * 1024,
        memoryLimit: 192 * 1024 * 1024,
        timeoutMs: 30 * 1000,
      ),
      libPath: libraryPath!,
    );
    addTearDown(engine.dispose);

    final cheerio = await File(
      _projectPath('assets/js/lib/cheerio.min.js'),
    ).readAsString();
    engine.evaluate(
      '$cheerio\n$qjsCatVodHtmlParserJs',
      fileName: 'catvod-parser-loader.js',
    );
    final result = engine.evaluate(
      r'''
(function() {
  var html = '<div id="list"><ul>' +
    '<li class="item"><a href="/a" title="A">One</a></li>' +
    '<li class="item"><a href="//cdn.example/b" title="B">Two</a></li>' +
    '</ul></div>';
  var checks = {
    list: pdfa(html, 'body&&#list&&ul&&li').length === 2,
    text: pdfh(html, '#list&&.item&&a&&Text') === 'One',
    attr: pdfh(html, '#list&&.item&&a&&title') === 'A',
    join: pd(html, '#list&&.item&&a&&href', 'https://site.example/dir/page') ===
      'https://site.example/a',
    pdfl: pdfl(
      html,
      'body&&#list&&ul&&li',
      'a&&Text',
      'a&&href',
      'https://site.example/dir/page'
    ).join('|') ===
      'One$https://site.example/a|Two$https://cdn.example/b',
    jsp: typeof jsp.pdfh === 'function' &&
      typeof jsp.pdfa === 'function' &&
      typeof jsp.pd === 'function' &&
      typeof jsp.pdfl === 'function',
    emptyArray: JSON.stringify(pdfa('', 'body&&li')) === '[]',
    emptyText: pdfh('', 'Text') === ''
  };
  return JSON.stringify({
    checks: checks,
    failed: Object.keys(checks).filter(function(key) {
      return !checks[key];
    })
  });
})();
''',
      fileName: 'catvod-parser-probe.js',
    );
    final output = result?.toString() ?? '';
    final payload = jsonDecode(output) as Map;
    debugPrint('[CatVodParser] $output');
    expect(payload['failed'], isEmpty);
  });
}

String? _qjsLibraryPath() {
  final explicit = Platform.environment['HIKER_QJS_LIB'];
  if (explicit != null && File(explicit).existsSync()) return explicit;
  final appData = Platform.environment['APPDATA'];
  if (appData == null) return null;
  final root = Directory('$appData\\com.example\\yuanying\\plugins\\qjs-win');
  if (!root.existsSync()) return null;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is File &&
        entity.path.toLowerCase().endsWith('quickjs_bridge.dll')) {
      return entity.path;
    }
  }
  return null;
}

String _projectPath(String relative) {
  var directory = Directory.current;
  while (true) {
    if (File('${directory.path}\\pubspec.yaml').existsSync()) {
      return '${directory.path}\\${relative.replaceAll('/', '\\')}';
    }
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  return '${Directory.current.path}\\${relative.replaceAll('/', '\\')}';
}
