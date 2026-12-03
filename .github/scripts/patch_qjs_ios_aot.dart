import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const _entryPointPragma = "@pragma('vm:entry-point')";

/// qjs_ultra 仅用于 Android/Windows，但它的 FFI 类型仍会进入 iOS Release
/// AOT。当前 Dart 工具链会把未 root 的 QjsValue Struct 写成 illegal cid，
/// 导致 gen_snapshot 异常退出。这里只补 AOT entry-point，不修改任何运行逻辑。
void main() {
  final packageConfigFile = File('.dart_tool/package_config.json');
  if (!packageConfigFile.existsSync()) {
    throw StateError('缺少 .dart_tool/package_config.json，请先执行 flutter pub get');
  }

  final config =
      jsonDecode(packageConfigFile.readAsStringSync()) as Map<String, dynamic>;
  final packages = config['packages'] as List<dynamic>;
  final qjs = packages.cast<Map<String, dynamic>>().firstWhere(
    (package) => package['name'] == 'qjs_ultra',
    orElse: () => throw StateError('package_config.json 中没有 qjs_ultra'),
  );

  final rootUri = Uri.parse(qjs['rootUri'] as String);
  final packageDir = Directory.fromUri(
    rootUri.isAbsolute
        ? rootUri
        : packageConfigFile.absolute.uri.resolveUri(rootUri),
  );
  final bindingsFile = File(
    p.join(packageDir.path, 'lib', 'src', 'qjs_bindings.dart'),
  );
  if (!bindingsFile.existsSync()) {
    throw StateError('未找到 qjs_ultra FFI 绑定: ${bindingsFile.path}');
  }

  var source = bindingsFile.readAsStringSync();
  source = _markAsAotEntryPoint(
    source,
    'final class QjsValueUnion extends Union {',
  );
  source = _markAsAotEntryPoint(
    source,
    'final class QjsValue extends Struct {',
  );

  final dryRun = Platform.environment['QJS_PATCH_DRY_RUN'] == '1';
  if (!dryRun) {
    bindingsFile.writeAsStringSync(source);
  }
  stdout.writeln(
    '${dryRun ? 'Verified' : 'Patched'} qjs_ultra iOS AOT bindings: '
    '${bindingsFile.path}',
  );
}

String _markAsAotEntryPoint(String source, String declaration) {
  if (source.contains('$_entryPointPragma\n$declaration')) return source;
  if (!source.contains(declaration)) {
    throw StateError('qjs_ultra 绑定结构已变化，缺少声明: $declaration');
  }
  return source.replaceFirst(
    declaration,
    '$_entryPointPragma\n$declaration',
  );
}
