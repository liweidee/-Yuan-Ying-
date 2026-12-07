/// Converts the static ES Module subset used by Hiker dependencies to CommonJS.
///
/// Hikerurl caches modules through CommonJS (`module.exports`). The transformer
/// keeps that contract while accepting default, named, namespace, side-effect
/// imports and common export declarations.
abstract final class HikerEsmAdapter {
  static final _defaultImport = RegExp(
    r'''^\s*import\s+([A-Za-z_$][\w$]*)\s+from\s+["']([^"']+)["']\s*;?''',
    multiLine: true,
  );
  static final _namespaceImport = RegExp(
    r'''^\s*import\s+\*\s+as\s+([A-Za-z_$][\w$]*)\s+from\s+["']([^"']+)["']\s*;?''',
    multiLine: true,
  );
  static final _namedImport = RegExp(
    r'''^\s*import\s*\{([^}]+)\}\s*from\s*["']([^"']+)["']\s*;?''',
    multiLine: true,
  );
  static final _sideEffectImport = RegExp(
    r'''^\s*import\s+["']([^"']+)["']\s*;?''',
    multiLine: true,
  );
  static final _exportDeclaration = RegExp(
    r'''^\s*export\s+(const|let|var)\s+([A-Za-z_$][\w$]*)''',
    multiLine: true,
  );
  static final _exportFunction = RegExp(
    r'''^\s*export\s+((?:async\s+)?function\s+([A-Za-z_$][\w$]*)|class\s+([A-Za-z_$][\w$]*))''',
    multiLine: true,
  );
  static final _exportList = RegExp(
    r'''^\s*export\s*\{([^}]+)\}\s*;?\s*$''',
    multiLine: true,
  );
  static final _exportAll = RegExp(
    r'''^\s*export\s+\*\s+from\s+["']([^"']+)["']\s*;?\s*$''',
    multiLine: true,
  );
  static final _exportDefaultNamed = RegExp(
    r'''^\s*export\s+default\s+((?:async\s+)?function|class)\s+([A-Za-z_$][\w$]*)''',
    multiLine: true,
  );

  static bool looksLikeEsm(String source) {
    return RegExp(
      r'''^\s*(?:import\s+|export\s+)''',
      multiLine: true,
    ).hasMatch(source);
  }

  static String transform(String source) {
    if (!looksLikeEsm(source)) return source;
    var output = source;
    final exported = <String, String>{};

    output = output.replaceAllMapped(_defaultImport, (match) {
      final name = match[1]!;
      final path = _quote(match[2]!);
      return 'const $name = __hikerImportDefault(require($path));';
    });
    output = output.replaceAllMapped(_namespaceImport, (match) {
      final name = match[1]!;
      final path = _quote(match[2]!);
      return 'const $name = require($path);';
    });
    output = output.replaceAllMapped(_namedImport, (match) {
      final specifiers = match[1]!
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .map((value) => value.replaceFirst(RegExp(r'\s+as\s+'), ': '))
          .join(', ');
      return 'const { $specifiers } = require(${_quote(match[2]!)});';
    });
    output = output.replaceAllMapped(_sideEffectImport, (match) {
      return 'require(${_quote(match[1]!)});';
    });
    output = output.replaceAllMapped(_exportAll, (match) {
      return 'Object.assign(exports, require(${_quote(match[1]!)}));';
    });
    output = output.replaceAllMapped(_exportDeclaration, (match) {
      final name = match[2]!;
      exported[name] = name;
      return '${match[1]} $name';
    });
    output = output.replaceAllMapped(_exportFunction, (match) {
      final name = match[2] ?? match[3];
      if (name != null) exported[name] = name;
      return match[1]!;
    });
    output = output.replaceAllMapped(_exportList, (match) {
      for (final specifier in match[1]!.split(',')) {
        final parts = specifier.trim().split(RegExp(r'\s+as\s+'));
        if (parts.isEmpty || parts.first.isEmpty) continue;
        exported[parts.length > 1 ? parts[1] : parts.first] = parts.first;
      }
      return '';
    });
    output = output.replaceAllMapped(_exportDefaultNamed, (match) {
      final name = match[2]!;
      exported['default'] = name;
      return '${match[1]} $name';
    });
    output = output.replaceFirst(
      RegExp(r'''^\s*export\s+default\s+''', multiLine: true),
      'exports.default = ',
    );

    if (exported.isNotEmpty) {
      final assignments = exported.entries
          .map((entry) => 'exports.${entry.key} = ${entry.value};')
          .join('\n');
      output = '$output\n$assignments';
    }
    return output;
  }

  static String _quote(String value) {
    return "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
  }
}
