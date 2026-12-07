import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_detector.dart';

Future<void> main(List<String> args) async {
  final roots = _parseRoots(args);
  if (roots.isEmpty) {
    stderr.writeln('用法: dart run tools/hiker_contract_scan.dart --root <目录>');
    exitCode = 64;
    return;
  }

  final result = _ScanResult();
  for (final root in roots) {
    final type = FileSystemEntity.typeSync(root);
    if (type == FileSystemEntityType.file) {
      await _scanFile(File(root), result);
      continue;
    }
    final directory = Directory(root);
    if (!directory.existsSync()) {
      result.errors.add('目录不存在: $root');
      continue;
    }
    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) continue;
      await _scanFile(entity, result);
    }
  }

  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert(result.toJson()),
  );
  if (result.errors.isNotEmpty) exitCode = 1;
}

List<String> _parseRoots(List<String> args) {
  final roots = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--root' && i + 1 < args.length) {
      roots.add(args[++i]);
    }
  }
  return roots;
}

Future<void> _scanFile(File file, _ScanResult result) async {
  final lower = file.path.toLowerCase();
  try {
    if (lower.endsWith('.hkzip') ||
        lower.endsWith('.zip') ||
        lower.endsWith('.apk')) {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      result.zipFiles++;
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        final content = entry.content;
        final name = entry.name;
        if (_isTextPath(name)) {
          _scanText(
            utf8.decode(content, allowMalformed: true),
            sourceName: '${file.path}!/$name',
            result: result,
          );
        }
      }
      return;
    }
    if (!_isTextPath(lower) || await file.length() > 12 * 1024 * 1024) {
      return;
    }
    _scanText(
      await file.readAsString(),
      sourceName: file.path,
      result: result,
    );
  } catch (error) {
    result.errors.add('${file.path}: $error');
  }
}

bool _isTextPath(String path) {
  final lower = path.toLowerCase();
  return lower.endsWith('.json') ||
      lower.endsWith('.hiker') ||
      lower.endsWith('.txt') ||
      lower.endsWith('.js') ||
      lower.endsWith('.mjs') ||
      lower.endsWith('.cjs');
}

void _scanText(
  String text, {
  required String sourceName,
  required _ScanResult result,
}) {
  result.textFiles++;
  if (sourceName.toLowerCase().endsWith('.js') ||
      sourceName.toLowerCase().endsWith('.mjs') ||
      sourceName.toLowerCase().endsWith('.cjs')) {
    result
      ..esmImports += RegExp(
        r'''^\s*import\s+(?:[^;]+\s+from\s+)?['"]''',
        multiLine: true,
      ).allMatches(text).length
      ..esmExports += RegExp(
        r'^\s*export\s+(?:default|class|function|const|let|var|\{)',
        multiLine: true,
      ).allMatches(text).length
      ..requireCalls += RegExp(r'\brequire\s*\(').allMatches(text).length;
  }
  if (sourceName.toLowerCase().endsWith('hikerurl.js') &&
      RegExp(
        r'require\.eval\s*=\s*function\s*\([^)]*\bid\b[^)]*\)\s*\{[\s\S]{0,160}?\blet\s+id\b',
      ).hasMatch(text)) {
    result.hikerUrlDuplicateId = true;
  }

  final candidate = HikerImportDetector.detect(text);
  _addRules(candidate.rules, sourceName, result);

  if (candidate.kind == HikerImportKind.unsupported) {
    final decoded = _tryJson(text);
    if (decoded != null) {
      _addRules(_extractRules(decoded), sourceName, result);
    }
  }
}

Object? _tryJson(String text) {
  final value = text.trim();
  if (value.isEmpty || (value[0] != '{' && value[0] != '[')) return null;
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}

void _addRules(
  Iterable<HikerRule> rules,
  String sourceName,
  _ScanResult result,
) {
  for (final rule in rules) {
    result.rules++;
    result.pages += rule.pageList.length;
    if (rule.hasInvalidPages) {
      result.invalidPages.add('$sourceName#${rule.title}');
    }
    if (rule.findRule.startsWith('js:') ||
        rule.searchFind.startsWith('js:') ||
        rule.detailFindRule.startsWith('js:')) {
      result.jsRules++;
    }
  }
}

List<HikerRule> _extractRules(Object? value) {
  if (value is List) {
    return [
      for (final entry in value) ..._extractRules(entry),
    ];
  }
  if (value is! Map) return const [];
  final raw = value.map((key, value) => MapEntry(key.toString(), value));
  final rule = HikerRule.tryParse(raw);
  return rule == null ? const [] : [rule];
}

class _ScanResult {
  int textFiles = 0;
  int zipFiles = 0;
  int rules = 0;
  int pages = 0;
  int jsRules = 0;
  int esmImports = 0;
  int esmExports = 0;
  int requireCalls = 0;
  bool hikerUrlDuplicateId = false;
  final List<String> invalidPages = [];
  final List<String> errors = [];

  Map<String, dynamic> toJson() {
    return {
      'textFiles': textFiles,
      'zipFiles': zipFiles,
      'rules': rules,
      'pages': pages,
      'jsRules': jsRules,
      'esmImports': esmImports,
      'esmExports': esmExports,
      'requireCalls': requireCalls,
      'hikerUrlDuplicateId': hikerUrlDuplicateId,
      'invalidPages': invalidPages,
      'errors': errors,
    };
  }
}
