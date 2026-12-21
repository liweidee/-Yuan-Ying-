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
  static final _dynamicImport = RegExp(
    r'''\bimport\s*\(\s*(["'])([^"']+)\1\s*\)''',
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
    r'''\bexport\s*\{([^}]+)\}\s*;?''',
  );
  static final _exportAll = RegExp(
    r'''^\s*export\s+\*\s+from\s+["']([^"']+)["']\s*;?\s*$''',
    multiLine: true,
  );
  static final _exportDefaultNamed = RegExp(
    r'''^\s*export\s+default\s+((?:async\s+)?function|class)\s+([A-Za-z_$][\w$]*)''',
    multiLine: true,
  );
  static final _legacyArrowParameter = RegExp(
    r'([(,]\s*)\[([^\]\r\n]+)\]\s*=>',
  );
  static final _rhinoForEach = RegExp(
    r'\bfor\s+each\s*\(\s*([^)]*?)\s+in\s+([^)]*)\)',
  );
  static final _rhinoAttribute = RegExp(
    r'([A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*)\.@([A-Za-z_$][\w$]*)',
  );
  static final _duplicateLexicalValue = RegExp(
    r'''\b(?:let|const)\s+([A-Za-z_$][\w$]*)\s*=\s*\1\b''',
  );
  static final _duplicateLexicalAfterComma = RegExp(
    r'''(\b(?:let|const)\s+[A-Za-z_$][\w$]*)\s*,\s*([A-Za-z_$][\w$]*)\s*=\s*\2\b''',
  );

  static bool looksLikeEsm(String source) {
    final pattern = RegExp(
      r'\b(?:import|export)\b',
    );
    final mask = _CodeMask.scan(source);
    return pattern
        .allMatches(source)
        .any((match) => mask.isCodeRange(match.start, match.end));
  }

  static String transform(String source) {
    var output = _normalizeRhinoSyntax(source);
    output = transformRegExpTests(output);
    if (!looksLikeEsm(output)) return output;
    final exported = <String, String>{};

    output = _replaceCode(output, _defaultImport, (match) {
      final name = match[1]!;
      final path = _quote(match[2]!);
      return 'const $name = __hikerImportDefault(require($path));';
    }, anchorOnly: true);
    output = _replaceCode(output, _namespaceImport, (match) {
      final name = match[1]!;
      final path = _quote(match[2]!);
      return 'const $name = require($path);';
    }, anchorOnly: true);
    output = _replaceCode(output, _namedImport, (match) {
      final specifiers = match[1]!
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .map((value) => value.replaceFirst(RegExp(r'\s+as\s+'), ': '))
          .join(', ');
      return 'const { $specifiers } = require(${_quote(match[2]!)});';
    }, anchorOnly: true);
    output = _replaceCode(output, _sideEffectImport, (match) {
      return 'require(${_quote(match[1]!)});';
    }, anchorOnly: true);
    output = _replaceCode(
      output,
      _dynamicImport,
      (match) => '__hikerDynamicImport(${_quote(match[2]!)})',
      anchorOnly: true,
    );
    output = _replaceCode(output, _exportAll, (match) {
      return 'Object.assign(exports, require(${_quote(match[1]!)}));';
    }, anchorOnly: true);
    output = _replaceCode(output, _exportDeclaration, (match) {
      final name = match[2]!;
      exported[name] = name;
      return '${match[1]} $name';
    }, anchorOnly: true);
    output = _replaceCode(output, _exportFunction, (match) {
      final name = match[2] ?? match[3];
      if (name != null) exported[name] = name;
      return match[1]!;
    }, anchorOnly: true);
    output = _replaceCode(output, _exportList, (match) {
      for (final specifier in match[1]!.split(',')) {
        final parts = specifier.trim().split(RegExp(r'\s+as\s+'));
        if (parts.isEmpty || parts.first.isEmpty) continue;
        exported[parts.length > 1 ? parts[1] : parts.first] = parts.first;
      }
      return '';
    });
    output = _replaceCode(output, _exportDefaultNamed, (match) {
      final name = match[2]!;
      exported['default'] = name;
      return '${match[1]} $name';
    }, anchorOnly: true);
    output = _replaceCode(
      output,
      RegExp(r'''^\s*export\s+default\s+''', multiLine: true),
      (_) => 'exports.default = ',
      anchorOnly: true,
    );

    if (exported.isNotEmpty) {
      final assignments = exported.entries
          .map((entry) => 'exports.${entry.key} = ${entry.value};')
          .join('\n');
      output = '$output\n$assignments';
    }
    return output;
  }

  /// Hiker rules often execute `eval(page.rule)` to inject shared helpers into
  /// the calling function. Rhino exposes top-level lexical declarations from
  /// that eval; standards-compliant engines keep them in eval's own scope.
  static String transformEvalRule(String source) {
    final output = transformEvalCalls(
      _exposeTopLevelDeclarations(transform(source)),
    );
    final mask = _CodeMask.scan(source);
    final hasEval = RegExp(r'\beval\s*\(')
        .allMatches(source)
        .any(
          (match) => mask.isCodeRange(match.start, match.end),
        );
    if (!hasEval) return output;
    // Rhino rule scripts commonly use `let` without TDZ while sharing values
    // with direct eval helpers. Keep eval in the caller scope and relax only
    // scripts that actually use eval, avoiding TDZ-only failures such as
    // `let data` in a home page and `data = [...]` in its eval'ed helper.
    return _relaxFunctionScopeLexicals(output);
  }

  /// Hiker page modules rely on top-level declarations from one module being
  /// visible to another. CommonJS `new Function` keeps them module-local, so
  /// explicitly publish top-level names after the module body completes.
  static String exposeModuleGlobals(String source) {
    // 聚阅等模块会在函数内部直接 eval("let 数据 = ...")，随后在该函数
    // 作用域读取“数据”。Rhino 会保留该声明，标准 JS 的 let 只存在于 eval
    // 内部。模块体也必须经过与页面规则相同的直接 eval 适配。
    final transformed = transformEvalCalls(source);
    final names = _topLevelDeclarationNames(transformed);
    if (names.isEmpty) return transformed;
    final assignments = names
        .map((name) => ';globalThis[${_quote(name)}] = $name;')
        .join();
    return '$transformed$assignments';
  }

  static List<String> _topLevelDeclarationNames(String source) {
    final mask = _CodeMask.scan(source);
    final names = <String>[];
    var braces = 0;
    var parens = 0;
    var brackets = 0;
    for (var index = 0; index < source.length; index++) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      final value = source[index];
      if (value == '{') {
        braces++;
        continue;
      }
      if (value == '}') {
        if (braces > 0) braces--;
        continue;
      }
      if (value == '(') {
        parens++;
        continue;
      }
      if (value == ')') {
        if (parens > 0) parens--;
        continue;
      }
      if (value == '[') {
        brackets++;
        continue;
      }
      if (value == ']') {
        if (brackets > 0) brackets--;
        continue;
      }
      if (braces != 0 || parens != 0 || brackets != 0) continue;
      if (index > 0 &&
          (_CodeMask._isIdentifierPart(source[index - 1]) ||
              source[index - 1] == '.')) {
        continue;
      }
      final declaration = RegExp(
        r'^(?:var|let|const|function|class)\s+(?:\*\s*)?([A-Za-z_$][\w$]*)',
      ).firstMatch(source.substring(index));
      if (declaration == null) continue;
      final name = declaration.group(1)!;
      if (!names.contains(name)) names.add(name);
    }
    return names;
  }

  /// Wraps direct `eval(...)` calls while preserving direct-eval scope.
  static String transformEvalCalls(String source) {
    final pattern = RegExp(r'\beval\s*\(');
    final mask = _CodeMask.scan(source);
    final calls = <({int start, int open, int end})>[];
    for (final match in pattern.allMatches(source)) {
      if (!mask.isCodeRange(match.start, match.end)) continue;
      final before = source.substring(0, match.start).trimRight();
      if (RegExp(r'\(\s*0\s*,\s*$').hasMatch(before)) continue;
      final previous = _previousCodeCharacter(source, mask, match.start);
      if (previous != null &&
          (_CodeMask._isIdentifierPart(previous) || previous == '.')) {
        continue;
      }
      final open = match.end - 1;
      final end = _matchingDelimiter(source, mask, open, '(', ')');
      if (end == null) continue;
      final argument = source.substring(open + 1, end).trimLeft();
      if (argument.startsWith('__hikerPrepareEvalSource(')) continue;
      calls.add((start: match.start, open: open, end: end));
    }
    final innermost = [
      for (final call in calls)
        if (!calls.any(
          (other) => other.start > call.start && other.end < call.end,
        ))
          call,
    ];
    if (innermost.isEmpty) return source;
    innermost.sort((left, right) => left.start.compareTo(right.start));
    final output = StringBuffer();
    var offset = 0;
    for (final call in innermost) {
      output
        ..write(source.substring(offset, call.open + 1))
        ..write('__hikerPrepareEvalSource(')
        ..write(source.substring(call.open + 1, call.end))
        ..write(')');
      offset = call.end;
    }
    output.write(source.substring(offset));
    return output.toString();
  }

  /// QuickJS 会在字节码中内联正则字面量的 `.test()`，绕过 JS 层覆写，
  /// 导致后续 `RegExp.$1` 没有更新。仅对可静态确认是 RegExp 的接收者
  /// 改写为等价的 `.exec() !== null`，保持 lastIndex 和判定结果一致。
  static String transformRegExpTests(String source) {
    var output = source;
    for (var round = 0; round < 20; round++) {
      final mask = _CodeMask.scan(output);
      final regexVariables = <String>{};
      for (final match in RegExp(
        r'''\b(?:var|let|const)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:/(?![/*])|new\s+RegExp\b)''',
      ).allMatches(output)) {
        if (mask.isCodeRange(match.start, match.end)) {
          regexVariables.add(match[1]!);
        }
      }
      final calls = <({int start, int dot, int open, int end})>[];
      for (final match in RegExp(r'\.test\s*\(').allMatches(output)) {
        if (!mask.isCodeRange(match.start, match.end)) continue;
        final start = _regExpReceiverStart(
          output,
          mask,
          match.start,
          regexVariables,
        );
        if (start == null) continue;
        final open = match.end - 1;
        final end = _matchingDelimiter(output, mask, open, '(', ')');
        if (end == null) continue;
        calls.add((start: start, dot: match.start, open: open, end: end));
      }
      if (calls.isEmpty) return output;
      final innermost = [
        for (final call in calls)
          if (!calls.any(
            (other) => other.start > call.start && other.end < call.end,
          ))
            call,
      ];
      final ordered = List.of(innermost)
        ..sort((left, right) => left.start.compareTo(right.start));
      final buffer = StringBuffer();
      var offset = 0;
      for (final call in ordered) {
        buffer.write(output.substring(offset, call.start));
        if (output[call.start] == '/') {
          buffer
            ..write('(RegExp.prototype.test.call(')
            ..write(output.substring(call.start, call.dot))
            ..write(', ')
            ..write(output.substring(call.open + 1, call.end).trimLeft())
            ..write('))');
        } else {
          buffer
            ..write('(')
            ..write(output.substring(call.start, call.dot))
            ..write('.exec')
            ..write(output.substring(call.open, call.end + 1))
            ..write(' !== null)');
        }
        offset = call.end + 1;
      }
      buffer.write(output.substring(offset));
      output = buffer.toString();
    }
    return output;
  }

  static int? _regExpReceiverStart(
    String source,
    _CodeMask mask,
    int dot,
    Set<String> regexVariables,
  ) {
    var index = dot - 1;
    while (index >= 0 && _CodeMask._isWhitespace(source[index])) {
      index--;
    }
    if (index < 0) return null;
    if (!mask.isCodeRange(index, index + 1)) {
      while (index >= 0 && !mask.isCodeRange(index, index + 1)) {
        index--;
      }
      return index + 1;
    }
    if (!_CodeMask._isIdentifierPart(source[index])) return null;
    final end = index + 1;
    while (index >= 0 &&
        (_CodeMask._isIdentifierPart(source[index]) || source[index] == '.')) {
      index--;
    }
    final start = index + 1;
    final receiver = source.substring(start, end);
    final name = receiver.split('.').last;
    return regexVariables.contains(name) ? start : null;
  }

  static String? _previousCodeCharacter(
    String source,
    _CodeMask mask,
    int start,
  ) {
    for (var index = start - 1; index >= 0; index--) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      if (_CodeMask._isWhitespace(source[index])) continue;
      return source[index];
    }
    return null;
  }

  static String _exposeTopLevelDeclarations(String source) {
    final mask = _CodeMask.scan(source);
    final output = StringBuffer();
    var depth = 0;
    var lineStart = true;
    var offset = 0;
    var index = 0;
    while (index < source.length) {
      if (!mask.isCodeRange(index, index + 1)) {
        index++;
        continue;
      }
      final value = source[index];
      if (value == '\n') {
        lineStart = true;
        index++;
        continue;
      }
      if (_isAdapterWhitespace(value) && lineStart) {
        index++;
        continue;
      }
      if (lineStart && depth == 0) {
        final declaration = RegExp(
          r'(?:let|const)\b',
        ).matchAsPrefix(source, index);
        if (declaration != null) {
          output
            ..write(source.substring(offset, index))
            ..write('var');
          offset = declaration.end;
          index = declaration.end;
          lineStart = false;
          continue;
        }
      }
      lineStart = false;
      if (value == '{') {
        depth++;
      } else if (value == '}' && depth > 0) {
        depth--;
      }
      index++;
    }
    if (offset == 0) return source;
    output.write(source.substring(offset));
    return output.toString();
  }

  /// Rhino 200 evaluates rule helpers with lax TDZ behaviour. Convert
  /// declarations in script/function scope to `var`, but keep declarations in
  /// nested blocks lexical: modules such as 聚阅 deliberately shadow globals
  /// with `if (...) { let setResult = ... }` and depend on the outer API being
  /// restored after the block.
  static String _relaxFunctionScopeLexicals(String source) {
    final mask = _CodeMask.scan(source);
    final functionBodies = <bool>[];
    final output = StringBuffer();
    var offset = 0;
    var index = 0;
    while (index < source.length) {
      if (!mask.isCodeRange(index, index + 1)) {
        index++;
        continue;
      }
      final value = source[index];
      if (value == '{') {
        functionBodies.add(_isFunctionBodyBrace(source, mask, index));
        index++;
        continue;
      }
      if (value == '}') {
        if (functionBodies.isNotEmpty) functionBodies.removeLast();
        index++;
        continue;
      }
      if (!_CodeMask._isIdentifierStart(value)) {
        index++;
        continue;
      }
      final start = index++;
      while (index < source.length &&
          mask.isCodeRange(index, index + 1) &&
          _CodeMask._isIdentifierPart(source[index])) {
        index++;
      }
      final word = source.substring(start, index);
      if ((word == 'let' || word == 'const') &&
          (functionBodies.isEmpty || functionBodies.last)) {
        output
          ..write(source.substring(offset, start))
          ..write('var');
        offset = index;
      }
    }
    if (offset == 0) return source;
    output.write(source.substring(offset));
    return output.toString();
  }

  static bool _isFunctionBodyBrace(
    String source,
    _CodeMask mask,
    int brace,
  ) {
    var previous = brace - 1;
    while (previous >= 0 &&
        (!mask.isCodeRange(previous, previous + 1) ||
            _CodeMask._isWhitespace(source[previous]))) {
      previous--;
    }
    if (previous < 0) return false;
    if (source[previous] == '>') {
      var arrow = previous - 1;
      while (arrow >= 0 &&
          (!mask.isCodeRange(arrow, arrow + 1) ||
              _CodeMask._isWhitespace(source[arrow]))) {
        arrow--;
      }
      return arrow >= 0 && source[arrow] == '=';
    }
    if (source[previous] != ')') return false;
    final openParen = _matchingDelimiterBackward(
      source,
      mask,
      previous,
      '(',
      ')',
    );
    if (openParen == null) return false;
    var cursor = openParen - 1;
    while (cursor >= 0 &&
        (!mask.isCodeRange(cursor, cursor + 1) ||
            _CodeMask._isWhitespace(source[cursor]))) {
      cursor--;
    }
    final wordEnd = cursor + 1;
    while (cursor >= 0 &&
        mask.isCodeRange(cursor, cursor + 1) &&
        _CodeMask._isIdentifierPart(source[cursor])) {
      cursor--;
    }
    final before = source.substring(cursor + 1, wordEnd);
    const controlKeywords = <String>{
      'if',
      'for',
      'while',
      'switch',
      'catch',
      'with',
    };
    return !controlKeywords.contains(before);
  }

  static bool _isAdapterWhitespace(String value) {
    return value == ' ' || value == '\t' || value == '\r' || value == '\f';
  }

  /// Rhino 接受 `[a, b] => ...`，标准 JavaScript 要求写成 `([a, b]) => ...`。
  static String _normalizeLegacyArrowParameters(String source) {
    return _replaceCode(
      source,
      _legacyArrowParameter,
      (match) => '${match[1]}([${match[2]}]) =>',
    );
  }

  /// Rhino 1.7 的 E4X 扩展在 ES5/ES6 引擎中不是合法语法。
  static String _normalizeRhinoSyntax(String source) {
    var output = source.replaceAll(
      'if (b != null && b.length() > 0) {',
      'if (b != null && b.length > 0) {',
    );
    output = _normalizeLegacyArrowParameters(output);
    output = _replaceCode(
      output,
      _rhinoForEach,
      (match) => 'for (${match[1]} of __hikerE4XValues(${match[2]!.trim()}))',
    );
    return _replaceCode(
      output,
      _rhinoAttribute,
      (match) => '${match[1]}.attribute(${_quote(match[2]!)})',
    );
  }

  static String transformLegacyDeclarations(String source) {
    var output = _normalizeLegacyArrowParameters(source);
    output = _replaceCode(
      output,
      _duplicateLexicalValue,
      (match) => '${match[1]} = ${match[1]}',
    );
    output = _replaceCode(
      output,
      _duplicateLexicalAfterComma,
      (match) => '${match[1]}; ${match[2]} = ${match[2]}',
    );
    output = _replaceCode(
      output,
      RegExp(
        r'\b(?:if|while|for)\s*\([^)]*\)\s*(let|const)\b',
        multiLine: true,
      ),
      (match) {
        final text = match[0]!;
        final keyword = match[1]!;
        final index = text.lastIndexOf(keyword);
        return '${text.substring(0, index)}var'
            '${text.substring(index + keyword.length)}';
      },
    );
    output = _rewriteParameterShadowing(output);
    output = _rewriteImplicitLoopLexicalConflicts(output);
    return _rewriteLexicalVarConflicts(output);
  }

  static String _replaceCode(
    String source,
    RegExp pattern,
    String Function(Match match) replace, {
    bool anchorOnly = false,
  }) {
    final mask = _CodeMask.scan(source);
    final output = StringBuffer();
    var offset = 0;
    for (final match in pattern.allMatches(source)) {
      if (anchorOnly) {
        final anchor = _skipSpace(source, match.start);
        if (anchor >= match.end || !mask.isCodeRange(anchor, anchor + 1)) {
          continue;
        }
      } else if (!mask.isCodeRange(match.start, match.end)) {
        continue;
      }
      output
        ..write(source.substring(offset, match.start))
        ..write(replace(match));
      offset = match.end;
    }
    if (offset == 0) return source;
    output.write(source.substring(offset));
    return output.toString();
  }

  static String _rewriteParameterShadowing(String source) {
    final mask = _CodeMask.scan(source);
    final edits = <({int start, int end})>[];
    for (final scope in _functionScopeRanges(source, mask)) {
      final bodyStart = scope.bodyStart;
      final bodyEnd = scope.bodyEnd;
      final parameterNames = _parameterNames(scope.parameters);
      if (parameterNames.isEmpty) continue;

      var depth = 0;
      for (var index = bodyStart + 1; index < bodyEnd; index++) {
        if (!mask.isCodeRange(index, index + 1)) continue;
        final value = source[index];
        if (value == '{') {
          depth++;
          continue;
        }
        if (value == '}') {
          if (depth > 0) depth--;
          continue;
        }
        if (depth != 0) continue;
        final declaration = RegExp(
          r'\b(let|const)\b',
        ).matchAsPrefix(source, index);
        if (declaration == null) {
          continue;
        }
        final declarationEnd = _declarationEnd(
          source,
          mask,
          declaration.end,
        );
        if (!_declarationBindsParameter(
          source,
          mask,
          declaration.end,
          declarationEnd,
          parameterNames,
        )) {
          continue;
        }
        edits.add((
          start: declaration.start,
          end: declaration.end,
        ));
        index = declarationEnd;
      }
    }
    if (edits.isEmpty) return source;
    edits.sort((left, right) => right.start.compareTo(left.start));
    var output = source;
    for (final edit in edits) {
      output = output.replaceRange(edit.start, edit.end, 'var');
    }
    return output;
  }

  static String _rewriteImplicitLoopLexicalConflicts(String source) {
    final mask = _CodeMask.scan(source);
    final scopes = _functionScopeRanges(source, mask);
    final loops =
        RegExp(
          r'\bfor\s*\(\s*([A-Za-z_$][\w$]*)\s+(?:in|of)\b',
        ).allMatches(source).where((match) {
          return mask.isCodeRange(match.start, match.end);
        });
    final declarations =
        RegExp(
              r'\b(let|const)\s+([A-Za-z_$][\w$]*)',
            )
            .allMatches(source)
            .where((match) {
              return mask.isCodeRange(match.start, match.end);
            })
            .toList(growable: false);
    final edits = <({int start, int end, String replacement})>[];
    final rewritten = <String>{};
    for (final loop in loops) {
      final name = loop[1]!;
      final containing =
          scopes
              .where(
                (scope) =>
                    loop.start > scope.bodyStart && loop.end < scope.bodyEnd,
              )
              .toList()
            ..sort(
              (left, right) => (left.bodyEnd - left.bodyStart).compareTo(
                right.bodyEnd - right.bodyStart,
              ),
            );
      final scopeStart = containing.isEmpty ? 0 : containing.first.bodyStart;
      final scopeEnd = containing.isEmpty
          ? source.length
          : containing.first.bodyEnd;
      final key = '$scopeStart:$name';
      if (!rewritten.add(key)) continue;
      for (final declaration in declarations) {
        if (declaration[2] != name ||
            declaration.start <= loop.start ||
            declaration.start >= scopeEnd) {
          continue;
        }
        final declarationScopes =
            scopes
                .where(
                  (scope) =>
                      declaration.start > scope.bodyStart &&
                      declaration.end < scope.bodyEnd,
                )
                .toList()
              ..sort(
                (left, right) => (left.bodyEnd - left.bodyStart).compareTo(
                  right.bodyEnd - right.bodyStart,
                ),
              );
        final declarationScopeStart = declarationScopes.isEmpty
            ? 0
            : declarationScopes.first.bodyStart;
        if (declarationScopeStart != scopeStart) continue;
        final keyword = declaration[1]!;
        final keywordStart =
            declaration.start + declaration[0]!.indexOf(keyword);
        edits
          ..add((
            start: loop.start + loop[0]!.indexOf(name),
            end: loop.start + loop[0]!.indexOf(name),
            replacement: 'var ',
          ))
          ..add((
            start: keywordStart,
            end: keywordStart + keyword.length,
            replacement: 'var',
          ));
        break;
      }
    }
    if (edits.isEmpty) return source;
    edits.sort((left, right) => right.start.compareTo(left.start));
    var output = source;
    for (final edit in edits) {
      output = output.replaceRange(edit.start, edit.end, edit.replacement);
    }
    return output;
  }

  static int _declarationEnd(
    String source,
    _CodeMask mask,
    int start,
  ) {
    var depth = 0;
    for (var index = start; index < source.length; index++) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      final value = source[index];
      if (value == '(' || value == '[' || value == '{') {
        depth++;
        continue;
      }
      if (value == ')' || value == ']' || value == '}') {
        if (depth > 0) depth--;
        continue;
      }
      if (depth == 0 && value == ';') return index + 1;
      if (depth == 0 && (value == '\n' || value == '\r')) return index;
    }
    return source.length;
  }

  static bool _declarationBindsParameter(
    String source,
    _CodeMask mask,
    int start,
    int end,
    Set<String> parameterNames,
  ) {
    var segmentStart = start;
    var depth = 0;
    var conflict = false;
    void inspect(int segmentEnd) {
      final segment = source.substring(segmentStart, segmentEnd);
      final equals = segment.indexOf('=');
      final binding = (equals < 0 ? segment : segment.substring(0, equals))
          .trim();
      final identifier = RegExp(
        r'^[A-Za-z_$][\w$]*',
      ).firstMatch(binding)?.group(0);
      if (identifier != null && parameterNames.contains(identifier)) {
        conflict = true;
      }
    }

    for (var index = start; index < end; index++) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      final value = source[index];
      if (value == '(' || value == '[' || value == '{') {
        depth++;
        continue;
      }
      if (value == ')' || value == ']' || value == '}') {
        if (depth > 0) depth--;
        continue;
      }
      if (depth != 0 || value != ',') continue;
      inspect(index);
      segmentStart = index + 1;
    }
    inspect(end);
    return conflict;
  }

  static String _rewriteLexicalVarConflicts(String source) {
    final mask = _CodeMask.scan(source);
    final scopes = _functionScopeRanges(source, mask);
    final declarations =
        <
          ({
            String keyword,
            String name,
            int start,
            int end,
            int scopeStart,
            int scopeEnd,
          })
        >[];
    final pattern = RegExp(
      r'\b(let|const|var)\s+([A-Za-z_$][\w$]*)',
    );
    for (final match in pattern.allMatches(source)) {
      if (!mask.isCodeRange(match.start, match.end)) continue;
      final containing =
          scopes
              .where(
                (scope) =>
                    match.start > scope.bodyStart && match.end < scope.bodyEnd,
              )
              .toList()
            ..sort(
              (left, right) => (left.bodyEnd - left.bodyStart).compareTo(
                right.bodyEnd - right.bodyStart,
              ),
            );
      declarations.add((
        keyword: match[1]!,
        name: match[2]!,
        start: match.start,
        end: match.end,
        scopeStart: containing.isEmpty ? 0 : containing.first.bodyStart,
        scopeEnd: containing.isEmpty ? source.length : containing.first.bodyEnd,
      ));
    }

    final edits = <({int start, int end})>[];
    final byScopeAndName =
        <String, List<({String keyword, String name, int start, int end})>>{};
    for (final declaration in declarations) {
      final key =
          '${declaration.scopeStart}:${declaration.scopeEnd}:${declaration.name}';
      byScopeAndName.putIfAbsent(key, () => []).add((
        keyword: declaration.keyword,
        name: declaration.name,
        start: declaration.start,
        end: declaration.end,
      ));
    }
    for (final values in byScopeAndName.values) {
      final hasVar = values.any((value) => value.keyword == 'var');
      final hasLexical = values.any(
        (value) => value.keyword == 'let' || value.keyword == 'const',
      );
      if (!hasVar || !hasLexical) continue;
      for (final value in values) {
        if (value.keyword == 'var') continue;
        final keywordIndex = source.indexOf(value.keyword, value.start);
        edits.add((
          start: keywordIndex,
          end: keywordIndex + value.keyword.length,
        ));
      }
    }
    if (edits.isEmpty) return source;
    edits.sort((left, right) => right.start.compareTo(left.start));
    var output = source;
    for (final edit in edits) {
      output = output.replaceRange(edit.start, edit.end, 'var');
    }
    return output;
  }

  static List<_FunctionScopeRange> _functionScopeRanges(
    String source,
    _CodeMask mask,
  ) {
    final output = <_FunctionScopeRange>[];
    final functionPattern = RegExp(r'\bfunction\b');
    final identifier = RegExp(r'[A-Za-z_$][\w$]*');
    for (final match in functionPattern.allMatches(source)) {
      if (!mask.isCodeRange(match.start, match.end)) continue;
      var cursor = _skipSpace(source, match.end);
      final name = identifier.matchAsPrefix(source, cursor);
      if (name != null) cursor = _skipSpace(source, name.end);
      if (cursor >= source.length || source[cursor] != '(') continue;
      final parameterEnd = _matchingDelimiter(source, mask, cursor, '(', ')');
      if (parameterEnd == null) continue;
      final bodyStart = _skipSpace(source, parameterEnd + 1);
      if (bodyStart >= source.length || source[bodyStart] != '{') continue;
      final bodyEnd = _matchingDelimiter(source, mask, bodyStart, '{', '}');
      if (bodyEnd == null) continue;
      output.add(
        _FunctionScopeRange(
          bodyStart: bodyStart,
          bodyEnd: bodyEnd,
          parameters: source.substring(cursor + 1, parameterEnd),
        ),
      );
    }
    output.addAll(_arrowScopeRanges(source, mask));
    return output;
  }

  static List<_FunctionScopeRange> _arrowScopeRanges(
    String source,
    _CodeMask mask,
  ) {
    final output = <_FunctionScopeRange>[];
    for (final match in RegExp(r'=>').allMatches(source)) {
      if (!mask.isCodeRange(match.start, match.end)) continue;
      var parameterEnd = match.start - 1;
      while (parameterEnd >= 0 &&
          _CodeMask._isWhitespace(source[parameterEnd])) {
        parameterEnd--;
      }
      if (parameterEnd < 0) continue;
      String? parameters;
      if (source[parameterEnd] == ')') {
        final parameterStart = _matchingDelimiterBackward(
          source,
          mask,
          parameterEnd,
          '(',
          ')',
        );
        if (parameterStart != null) {
          parameters = source.substring(parameterStart + 1, parameterEnd);
        }
      } else {
        var parameterStart = parameterEnd;
        while (parameterStart >= 0 &&
            _CodeMask._isIdentifierPart(source[parameterStart])) {
          parameterStart--;
        }
        parameterStart++;
        if (parameterStart <= parameterEnd &&
            _CodeMask._isIdentifierStart(source[parameterStart])) {
          parameters = source.substring(parameterStart, parameterEnd + 1);
        }
      }
      if (parameters == null) continue;
      final bodyStart = _skipSpace(source, match.end);
      if (bodyStart >= source.length || source[bodyStart] != '{') continue;
      final bodyEnd = _matchingDelimiter(source, mask, bodyStart, '{', '}');
      if (bodyEnd == null) continue;
      output.add(
        _FunctionScopeRange(
          bodyStart: bodyStart,
          bodyEnd: bodyEnd,
          parameters: parameters,
        ),
      );
    }
    return output;
  }

  static int _skipSpace(String source, int index) {
    while (index < source.length &&
        (source.codeUnitAt(index) == 0x20 ||
            source.codeUnitAt(index) == 0x0A ||
            source.codeUnitAt(index) == 0x0D ||
            source.codeUnitAt(index) == 0x09)) {
      index++;
    }
    return index;
  }

  static Set<String> _parameterNames(String source) {
    final output = <String>{};
    var start = 0;
    var depth = 0;
    for (var index = 0; index <= source.length; index++) {
      final value = index < source.length ? source[index] : ',';
      if (value == '(' || value == '[' || value == '{') depth++;
      if (value == ')' || value == ']' || value == '}') depth--;
      if (value != ',' || depth != 0) continue;
      var binding = source.substring(start, index).trim();
      start = index + 1;
      if (binding.startsWith('...')) {
        binding = binding.substring(3).trim();
      }
      final equals = _topLevelEquals(binding);
      if (equals >= 0) binding = binding.substring(0, equals).trim();
      for (final match in RegExp(r'[A-Za-z_$][\w$]*').allMatches(binding)) {
        var next = match.end;
        while (next < binding.length && (binding[next].trim().isEmpty)) {
          next++;
        }
        if (next < binding.length && binding[next] == ':') continue;
        output.add(match[0]!);
      }
    }
    return output;
  }

  static int _topLevelEquals(String source) {
    var depth = 0;
    for (var index = 0; index < source.length; index++) {
      final value = source[index];
      if (value == '(' || value == '[' || value == '{') depth++;
      if (value == ')' || value == ']' || value == '}') depth--;
      if (value == '=' && depth == 0) return index;
    }
    return -1;
  }

  static int? _matchingDelimiter(
    String source,
    _CodeMask mask,
    int start,
    String open,
    String close,
  ) {
    var depth = 0;
    for (var index = start; index < source.length; index++) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      final value = source[index];
      if (value == open) depth++;
      if (value != close) continue;
      depth--;
      if (depth == 0) return index;
    }
    return null;
  }

  static int? _matchingDelimiterBackward(
    String source,
    _CodeMask mask,
    int start,
    String open,
    String close,
  ) {
    var depth = 0;
    for (var index = start; index >= 0; index--) {
      if (!mask.isCodeRange(index, index + 1)) continue;
      final value = source[index];
      if (value == close) depth++;
      if (value != open) continue;
      depth--;
      if (depth == 0) return index;
    }
    return null;
  }

  static String _quote(String value) {
    return "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
  }
}

class _CodeMask {
  const _CodeMask(this._code);

  final List<bool> _code;

  bool isCodeRange(int start, int end) {
    for (var index = start; index < end; index++) {
      if (!_code[index]) return false;
    }
    return true;
  }

  static _CodeMask scan(String source) {
    final code = List<bool>.filled(source.length, true);
    var canEndExpression = false;
    var index = 0;
    while (index < source.length) {
      final value = source[index];
      final next = index + 1 < source.length ? source[index + 1] : '';
      if (value == '/' && next == '/') {
        final end = source.indexOf('\n', index + 2);
        final stop = end < 0 ? source.length : end;
        _mark(code, index, stop);
        index = stop;
        continue;
      }
      if (value == '/' && next == '*') {
        final end = source.indexOf('*/', index + 2);
        final stop = end < 0 ? source.length : end + 2;
        _mark(code, index, stop);
        index = stop;
        continue;
      }
      if (value == "'" || value == '"' || value == '`') {
        final stop = _quotedEnd(source, index, value);
        _mark(code, index, stop);
        canEndExpression = true;
        index = stop;
        continue;
      }
      if (value == '/' && !canEndExpression) {
        final stop = _regexEnd(source, index);
        if (stop > index + 1) {
          _mark(code, index, stop);
          canEndExpression = true;
          index = stop;
          continue;
        }
      }
      if (_isIdentifierStart(value)) {
        final match = RegExp(r'[A-Za-z_$][\w$]*').matchAsPrefix(
          source,
          index,
        );
        final word = match?[0] ?? value;
        canEndExpression = !const {
          'await',
          'case',
          'delete',
          'do',
          'else',
          'in',
          'instanceof',
          'new',
          'of',
          'return',
          'throw',
          'typeof',
          'void',
          'yield',
        }.contains(word);
        index += word.length;
        continue;
      }
      if (_isDigit(value)) {
        final match = RegExp(
          r'(?:0[xX][0-9a-fA-F]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)',
        ).matchAsPrefix(source, index);
        index += match?[0]?.length ?? 1;
        canEndExpression = true;
        continue;
      }
      if (value == ')' || value == ']' || value == '}') {
        canEndExpression = true;
      } else if (!_isWhitespace(value) && !const {'+', '-'}.contains(value)) {
        canEndExpression = false;
      }
      index++;
    }
    return _CodeMask(code);
  }

  static int _quotedEnd(String source, int start, String quote) {
    var index = start + 1;
    while (index < source.length) {
      if (source[index] == '\\') {
        index += 2;
        continue;
      }
      if (source[index] == quote) return index + 1;
      index++;
    }
    return source.length;
  }

  static int _regexEnd(String source, int start) {
    var inClass = false;
    var index = start + 1;
    while (index < source.length) {
      final value = source[index];
      if (value == '\\') {
        index += 2;
        continue;
      }
      if (value == '[') inClass = true;
      if (value == ']') inClass = false;
      if (value == '/' && !inClass) {
        index++;
        while (index < source.length && _isIdentifierPart(source[index])) {
          index++;
        }
        return index;
      }
      if (value == '\n' || value == '\r') return start;
      index++;
    }
    return start;
  }

  static void _mark(List<bool> code, int start, int end) {
    for (var index = start; index < end && index < code.length; index++) {
      code[index] = false;
    }
  }

  static bool _isIdentifierStart(String value) {
    final code = value.codeUnitAt(0);
    return code == 0x24 ||
        code == 0x5F ||
        code >= 0x41 && code <= 0x5A ||
        code >= 0x61 && code <= 0x7A;
  }

  static bool _isIdentifierPart(String value) {
    final code = value.codeUnitAt(0);
    return _isIdentifierStart(value) || code >= 0x30 && code <= 0x39;
  }

  static bool _isDigit(String value) {
    final code = value.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  static bool _isWhitespace(String value) {
    final code = value.codeUnitAt(0);
    return code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;
  }
}

class _FunctionScopeRange {
  const _FunctionScopeRange({
    required this.bodyStart,
    required this.bodyEnd,
    required this.parameters,
  });

  final int bodyStart;
  final int bodyEnd;
  final String parameters;
}
