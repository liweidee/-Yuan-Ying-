import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_detector.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

class HikerImportResult {
  const HikerImportResult({
    required this.kind,
    this.rules = const [],
    this.imported = 0,
    this.overwritten = 0,
    this.renamed = 0,
    this.skipped = 0,
    this.warnings = const [],
    this.error,
  });

  final HikerImportKind kind;
  final List<HikerRule> rules;
  final int imported;
  final int overwritten;
  final int renamed;
  final int skipped;
  final List<String> warnings;
  final String? error;

  bool get success => error == null && rules.isNotEmpty;
}

class HikerImportPreview {
  const HikerImportPreview({
    required this.kind,
    this.rules = const [],
    this.warnings = const [],
    this.error,
  });

  final HikerImportKind kind;
  final List<HikerRule> rules;
  final List<String> warnings;
  final String? error;

  bool get success => error == null && rules.isNotEmpty;
}

class HikerImportService {
  HikerImportService(this.store, {this.cloudPasteService});

  final HikerRuleStore store;
  final HikerCloudPasteService? cloudPasteService;

  static const int _maxDownloadBytes = 64 * 1024 * 1024;
  static const int _maxArchiveEntries = 5000;

  /// 只解析剪贴板内容，不写入规则库。
  ///
  /// 单个规则由编辑页确认后再保存；多规则和外部订阅仍交给现有批量导入
  /// 流程处理：此处返回空规则，由调用方继续走 `importText`。
  Future<HikerImportPreview> previewText(String text) async {
    final cloudEntries = HikerCloudPasteService.extractEntries(text);
    var candidate = HikerImportDetector.detect(text);
    if (candidate.kind == HikerImportKind.unsupported &&
        cloudEntries.length == 1) {
      final cloud = await (cloudPasteService ?? HikerCloudPasteService())
          .parsePaste(cloudEntries.single.token);
      if (!cloud.startsWith('error:')) {
        candidate = HikerImportDetector.detect(cloud);
      } else {
        return HikerImportPreview(
          kind: HikerImportKind.unsupported,
          warnings: candidate.warnings,
          error: cloud.substring('error:'.length),
        );
      }
    }
    if (candidate.kind == HikerImportKind.unsupported) {
      return HikerImportPreview(
        kind: candidate.kind,
        warnings: candidate.warnings,
        error: '没有识别到可编辑的小程序规则',
      );
    }
    if (candidate.externalUrl case final source?) {
      return previewExternalSource(source, warnings: candidate.warnings);
    }
    return HikerImportPreview(
      kind: candidate.kind,
      rules: candidate.rules,
      warnings: candidate.warnings,
    );
  }

  Future<HikerImportPreview> previewExternalSource(
    String source, {
    List<String> warnings = const [],
  }) async {
    final normalized = source.trim();
    try {
      List<int> bytes;
      if (normalized.startsWith('http://') ||
          normalized.startsWith('https://')) {
        final response = await HttpClientFactory.http11Dio.get<List<int>>(
          normalized,
          options: Options(responseType: ResponseType.bytes),
        );
        final status = response.statusCode ?? 0;
        if (status < 200 || status >= 300) {
          return HikerImportPreview(
            kind: HikerImportKind.externalUrl,
            warnings: warnings,
            error: '规则来源下载失败：HTTP $status',
          );
        }
        bytes = response.data ?? const [];
      } else {
        final file = _resolveLocalRuleSource(normalized);
        if (file == null) {
          return HikerImportPreview(
            kind: HikerImportKind.externalUrl,
            warnings: warnings,
            error: '规则来源必须是 http、file:// 或 hiker:// 地址',
          );
        }
        if (!file.existsSync()) {
          return HikerImportPreview(
            kind: HikerImportKind.externalUrl,
            warnings: warnings,
            error: '规则文件不存在：$normalized',
          );
        }
        bytes = await file.readAsBytes();
      }
      if (bytes.length > _maxDownloadBytes) {
        return HikerImportPreview(
          kind: HikerImportKind.externalUrl,
          warnings: warnings,
          error: '规则来源超过 64 MB，已拒绝解析',
        );
      }
      final candidate = HikerImportDetector.detect(
        utf8.decode(bytes, allowMalformed: true),
      );
      if (!candidate.isImportable) {
        return HikerImportPreview(
          kind: candidate.kind,
          warnings: [...warnings, ...candidate.warnings],
          error: '没有识别到可编辑的小程序规则',
        );
      }
      return HikerImportPreview(
        kind: candidate.kind,
        rules: candidate.rules,
        warnings: [...warnings, ...candidate.warnings],
      );
    } catch (error) {
      return HikerImportPreview(
        kind: HikerImportKind.externalUrl,
        warnings: warnings,
        error: '读取规则来源失败：$error',
      );
    }
  }

  Future<HikerImportResult> importText(
    String text, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final cloudEntries = HikerCloudPasteService.extractEntries(text);
    if (cloudEntries.length > 1) {
      return importCloudEntries(
        cloudEntries,
        conflictPolicy: conflictPolicy,
      );
    }
    final candidate = HikerImportDetector.detect(text);
    if (candidate.kind == HikerImportKind.unsupported) {
      if (cloudEntries.isNotEmpty ||
          HikerCloudPasteService.containsCloudToken(text)) {
        final cloud = await (cloudPasteService ?? HikerCloudPasteService())
            .parsePaste(cloudEntries.firstOrNull?.token ?? text);
        if (!cloud.startsWith('error:')) {
          final cloudCandidate = HikerImportDetector.detect(cloud);
          if (cloudCandidate.kind != HikerImportKind.unsupported) {
            return _writeCandidate(cloudCandidate, conflictPolicy);
          }
        }
      }
      return HikerImportResult(
        kind: candidate.kind,
        warnings: candidate.warnings,
        error: '没有识别到可导入的小程序规则',
      );
    }
    if (candidate.externalUrl case final url?) {
      return importExternalSource(url, conflictPolicy: conflictPolicy);
    }
    return _writeCandidate(candidate, conflictPolicy);
  }

  Future<HikerImportResult> importRules(
    Iterable<HikerRule> rules, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final selected = rules.toList(growable: false);
    if (selected.isEmpty) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '没有选择要导入的小程序',
      );
    }
    return _writeCandidate(
      HikerImportCandidate(
        kind: selected.length == 1
            ? HikerImportKind.rule
            : HikerImportKind.ruleCollection,
        rules: selected,
      ),
      conflictPolicy,
    );
  }

  Future<HikerImportResult> importCloudEntries(
    Iterable<HikerCloudPasteEntry> entries, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    var merged = const HikerImportResult(
      kind: HikerImportKind.ruleCollection,
    );
    final resolver = cloudPasteService ?? HikerCloudPasteService();
    for (final entry in entries) {
      final cloud = await resolver.parsePaste(entry.token);
      if (cloud.startsWith('error:')) {
        merged = _mergeResults(
          merged,
          HikerImportResult(
            kind: HikerImportKind.unsupported,
            warnings: [
              '${entry.displayTitle}：${cloud.substring('error:'.length)}',
            ],
          ),
        );
        continue;
      }
      final candidate = HikerImportDetector.detect(cloud);
      if (!candidate.isImportable) {
        merged = _mergeResults(
          merged,
          HikerImportResult(
            kind: HikerImportKind.unsupported,
            warnings: ['${entry.displayTitle}：没有识别到小程序规则'],
          ),
        );
        continue;
      }
      final result = candidate.externalUrl == null
          ? await _writeCandidate(candidate, conflictPolicy)
          : await importExternalSource(
              candidate.externalUrl!,
              conflictPolicy: conflictPolicy,
            );
      merged = _mergeResults(merged, result);
    }
    if (merged.rules.isEmpty) {
      return HikerImportResult(
        kind: HikerImportKind.unsupported,
        warnings: merged.warnings,
        error: merged.warnings.isEmpty ? '没有识别到可导入的小程序规则' : '云端口令均未导入成功',
      );
    }
    return merged;
  }

  Future<HikerImportResult> importUrl(
    String url, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '订阅链接必须是 http 或 https 地址',
      );
    }
    try {
      final response = await HttpClientFactory.http11Dio.get<List<int>>(
        uri.toString(),
        options: Options(responseType: ResponseType.bytes),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        return HikerImportResult(
          kind: HikerImportKind.unsupported,
          error: '订阅下载失败：HTTP $status',
        );
      }
      final bytes = response.data ?? const [];
      if (bytes.length > _maxDownloadBytes) {
        return const HikerImportResult(
          kind: HikerImportKind.unsupported,
          error: '订阅内容超过 64 MB，已拒绝导入',
        );
      }
      return importBytes(
        Uint8List.fromList(bytes),
        sourceName: uri.pathSegments.isEmpty ? uri.host : uri.pathSegments.last,
        conflictPolicy: conflictPolicy,
      );
    } catch (error) {
      return HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '订阅下载失败：$error',
      );
    }
  }

  Future<HikerImportResult> importExternalSource(
    String source, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final normalized = source.trim();
    if (normalized.startsWith('http://') || normalized.startsWith('https://')) {
      return importUrl(normalized, conflictPolicy: conflictPolicy);
    }
    final file = _resolveLocalRuleSource(normalized);
    if (file == null) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '规则来源必须是 http、file:// 或 hiker:// 地址',
      );
    }
    if (!file.existsSync()) {
      return HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '规则文件不存在：$normalized',
      );
    }
    try {
      return importBytes(
        await file.readAsBytes(),
        sourceName: path.basename(file.path),
        conflictPolicy: conflictPolicy,
      );
    } catch (error) {
      return HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '读取规则文件失败：$error',
      );
    }
  }

  File? _resolveLocalRuleSource(String source) {
    if (source.toLowerCase().startsWith('file://')) {
      final uri = Uri.tryParse(source);
      return uri == null ? null : File.fromUri(uri);
    }
    if (!source.toLowerCase().startsWith('hiker://files/')) return null;
    var relative = source.substring('hiker://files/'.length);
    try {
      relative = Uri.decodeFull(relative);
    } on ArgumentError {
      // Keep raw Unicode paths when the URL contains unescaped characters.
    }
    final candidate = path.normalize(
      path.join(store.paths.root.path, relative.replaceAll('\\', '/')),
    );
    if (!HikerPaths.isWithin(store.paths.root, candidate)) return null;
    return File(candidate);
  }

  Future<HikerImportResult> importFile(
    File file, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    if (!file.existsSync()) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '文件不存在',
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      builder.add(chunk);
      if (builder.length > _maxDownloadBytes) break;
    }
    final bytes = builder.takeBytes();
    if (bytes.length > _maxDownloadBytes) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '文件超过 64 MB，已拒绝导入',
      );
    }
    return importBytes(
      bytes,
      sourceName: file.path,
      conflictPolicy: conflictPolicy,
    );
  }

  Future<HikerImportResult> importBytes(
    Uint8List bytes, {
    required String sourceName,
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) {
    if (_looksLikeZip(bytes)) {
      return _importZip(
        bytes,
        sourceName: sourceName,
        conflictPolicy: conflictPolicy,
      );
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    return importText(text, conflictPolicy: conflictPolicy);
  }

  Future<HikerImportResult> _writeCandidate(
    HikerImportCandidate candidate,
    HikerImportConflictPolicy conflictPolicy,
  ) async {
    final writes = await store.writeRules(
      candidate.rules,
      conflictPolicy: conflictPolicy,
    );
    return HikerImportResult(
      kind: candidate.kind,
      rules: writes.map((write) => write.rule).toList(growable: false),
      imported: writes
          .where((write) => write.action == HikerRuleWriteAction.imported)
          .length,
      overwritten: writes
          .where((write) => write.action == HikerRuleWriteAction.overwritten)
          .length,
      renamed: writes
          .where((write) => write.action == HikerRuleWriteAction.renamed)
          .length,
      skipped: writes
          .where((write) => write.action == HikerRuleWriteAction.skipped)
          .length,
      warnings: candidate.warnings,
    );
  }

  Future<HikerImportResult> _importZip(
    Uint8List bytes, {
    required String sourceName,
    required HikerImportConflictPolicy conflictPolicy,
  }) async {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      if (archive.files.length > _maxArchiveEntries) {
        return const HikerImportResult(
          kind: HikerImportKind.unsupported,
          error: '压缩包文件数量超过限制',
        );
      }
      final rules = <HikerRule>[];
      final warnings = <String>[];
      final dependencyEntries = <ArchiveFile>[];
      final nestedPackages = <ArchiveFile>[];
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        final name = _stripCommonRoot(_normalizeArchivePath(entry.name));
        final lower = name.toLowerCase();
        if (lower.endsWith('rule.json')) {
          final parsed = _parseRuleJson(
            utf8.decode(entry.content, allowMalformed: true),
          );
          rules.addAll(parsed);
        } else if (lower.endsWith('require.json') ||
            lower.endsWith('libs.zip') ||
            lower.endsWith('data.zip') ||
            lower.endsWith('data2.zip') ||
            name.startsWith('data/') ||
            name.startsWith('data2/')) {
          dependencyEntries.add(entry);
        } else if (lower.endsWith('.zip') || lower.endsWith('.hkzip')) {
          nestedPackages.add(entry);
        } else if (lower.endsWith('.hiker') ||
            lower.endsWith('.json') ||
            lower.endsWith('.txt')) {
          final candidate = HikerImportDetector.detect(
            utf8.decode(entry.content, allowMalformed: true),
          );
          rules.addAll(candidate.rules);
        }
      }
      if (rules.isEmpty && nestedPackages.isEmpty) {
        return HikerImportResult(
          kind: HikerImportKind.unsupported,
          error: '压缩包中没有有效的 rule.json',
          warnings: warnings,
        );
      }
      HikerImportResult writeResult;
      if (rules.isNotEmpty) {
        writeResult = await _writeCandidate(
          HikerImportCandidate(
            kind: rules.length == 1
                ? HikerImportKind.rule
                : HikerImportKind.ruleCollection,
            rules: rules,
            warnings: warnings,
          ),
          conflictPolicy,
        );
        if (!writeResult.success) return writeResult;

        final primaryTitle = writeResult.rules.first.title;
        for (final entry in dependencyEntries) {
          try {
            await _restoreDependency(entry, primaryTitle);
          } catch (error) {
            warnings.add('${entry.name}: $error');
          }
        }
      } else {
        writeResult = HikerImportResult(
          kind: HikerImportKind.ruleCollection,
          warnings: warnings,
        );
      }

      for (final nested in nestedPackages) {
        final nestedResult = await _importZip(
          nested.content,
          sourceName: '$sourceName!/${nested.name}',
          conflictPolicy: conflictPolicy,
        );
        writeResult = _mergeResults(writeResult, nestedResult);
      }
      return writeResult;
    } catch (error) {
      return HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '压缩包解析失败：$error',
      );
    }
  }

  Future<void> _restoreDependency(
    ArchiveFile entry,
    String title,
  ) async {
    final name = _stripCommonRoot(_normalizeArchivePath(entry.name));
    final lower = name.toLowerCase();
    if (lower.endsWith('libs.zip')) {
      await _extractNestedZip(entry.content, store.paths.libsFor(title));
      return;
    }
    if (lower.endsWith('data.zip')) {
      await _extractNestedZip(entry.content, store.paths.dataFor(title));
      return;
    }
    if (lower.endsWith('data2.zip')) {
      await _extractNestedZip(entry.content, store.paths.data2For(title));
      return;
    }
    if (lower.endsWith('require.json')) {
      final target = store.paths.libsFor(title);
      await target.create(recursive: true);
      await File(path.join(target.path, 'require.json')).writeAsBytes(
        entry.content,
        flush: true,
      );
      return;
    }
    final dataPrefix = name.startsWith('data/')
        ? 'data/'
        : (name.startsWith('data2/') ? 'data2/' : null);
    if (dataPrefix != null) {
      final target = dataPrefix == 'data/'
          ? store.paths.dataFor(title)
          : store.paths.data2For(title);
      final relative = name.substring(dataPrefix.length);
      await _writeSafeFile(target, relative, entry.content);
    }
  }

  Future<void> _extractNestedZip(
    Uint8List bytes,
    Directory target,
  ) async {
    final archive = ZipDecoder().decodeBytes(bytes);
    if (archive.files.length > _maxArchiveEntries) {
      throw const FormatException('嵌套压缩包文件数量超过限制');
    }
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      await _writeSafeFile(
        target,
        _stripCommonRoot(_normalizeArchivePath(entry.name)),
        entry.content,
      );
    }
  }

  Future<void> _writeSafeFile(
    Directory target,
    String relative,
    Uint8List bytes,
  ) async {
    final normalized = _normalizeArchivePath(relative);
    if (normalized.isEmpty || normalized.startsWith('../')) {
      throw const FormatException('压缩包路径不安全');
    }
    final output = File(path.join(target.path, normalized));
    if (!HikerPathGuard.isWithin(target, output.path)) {
      throw const FormatException('压缩包路径穿越');
    }
    await output.parent.create(recursive: true);
    await output.writeAsBytes(bytes, flush: true);
  }

  static List<HikerRule> _parseRuleJson(String text) {
    try {
      final value = jsonDecode(text);
      if (value is List) {
        return [
          for (final entry in value) ?HikerRule.tryParse(entry),
        ];
      }
      final rule = HikerRule.tryParse(value);
      return rule == null ? const [] : [rule];
    } on FormatException {
      return const [];
    }
  }

  static HikerImportResult _mergeResults(
    HikerImportResult first,
    HikerImportResult second,
  ) {
    return HikerImportResult(
      kind: HikerImportKind.ruleCollection,
      rules: [...first.rules, ...second.rules],
      imported: first.imported + second.imported,
      overwritten: first.overwritten + second.overwritten,
      renamed: first.renamed + second.renamed,
      skipped: first.skipped + second.skipped,
      warnings: [...first.warnings, ...second.warnings],
      error: second.error,
    );
  }

  static bool _looksLikeZip(List<int> bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4b &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }

  static String _normalizeArchivePath(String value) {
    final normalized = value.replaceAll('\\', '/');
    return normalized.startsWith('/') ? normalized.substring(1) : normalized;
  }

  static String _stripCommonRoot(String value) {
    final slash = value.indexOf('/');
    if (slash < 0) return value;
    final first = value.substring(0, slash);
    if (first.endsWith('.hk小程序') ||
        first.endsWith('.hk合集') ||
        first.endsWith('.hkpkg')) {
      return value.substring(slash + 1);
    }
    return value;
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

abstract final class HikerPathGuard {
  static bool isWithin(Directory root, String candidate) {
    final rootPath = path.normalize(path.absolute(root.path));
    final candidatePath = path.normalize(path.absolute(candidate));
    return candidatePath == rootPath ||
        candidatePath.startsWith('$rootPath${path.separator}');
  }
}
