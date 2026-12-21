import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

enum HikerShareTokenFile {
  text('txt'),
  hiker('hiker');

  const HikerShareTokenFile(this.extension);

  final String extension;
}

class HikerExportService {
  HikerExportService(this.store);

  final HikerRuleStore store;

  static const String sharePrefix = '海阔视界规则分享，当前分享的是：小程序';

  String exportToken(HikerRule rule) {
    final encoded = base64Encode(utf8.encode(jsonEncode(rule.toShareJson())));
    return '$sharePrefix￥home_rule_v2￥base64://@${rule.title}@$encoded';
  }

  /// 海阔“明文口令”：保留 `home_rule` 类型，规则 JSON 不经过 Base64。
  String exportPlainToken(HikerRule rule) {
    return '$sharePrefix￥home_rule￥${exportRuleJson(rule)}';
  }

  String exportRuleJson(HikerRule rule) => jsonEncode(rule.toShareJson());

  String shareTokenFileName(
    HikerRule rule,
    HikerShareTokenFile file,
  ) {
    return '${_safeName(rule.title)}.${file.extension}';
  }

  Uint8List exportPackage(HikerRule rule) {
    final archive = Archive();
    final prefix = '${_safeName(rule.title)}.hk小程序/';
    _addText(archive, '${prefix}rule.json', jsonEncode(rule.toShareJson()));

    final libsDir = store.paths.libsFor(rule.title);
    final requireFile = File(path.join(libsDir.path, 'require.json'));
    if (requireFile.existsSync()) {
      _addBytes(
        archive,
        '${prefix}require.json',
        requireFile.readAsBytesSync(),
      );
    }
    final libsZip = _zipDirectory(libsDir, skipNames: {'require.json'});
    if (libsZip != null) {
      _addBytes(archive, '${prefix}libs.zip', libsZip);
    }
    final dataZip = _zipDirectory(
      store.paths.dataFor(rule.title),
    );
    if (dataZip != null) {
      _addBytes(archive, '${prefix}data.zip', dataZip);
    }
    final data2Zip = _zipDirectory(
      store.paths.data2For(rule.title),
    );
    if (data2Zip != null) {
      _addBytes(archive, '${prefix}data2.zip', data2Zip);
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  Uint8List exportCollection(Iterable<HikerRule> rules) {
    final archive = Archive();
    var count = 0;
    for (final rule in rules) {
      final prefix = '${_safeName(rule.title)}.hk小程序/';
      _addText(archive, '${prefix}rule.json', jsonEncode(rule.toShareJson()));
      final libsDir = store.paths.libsFor(rule.title);
      final libsZip = _zipDirectory(libsDir);
      if (libsZip != null) {
        _addBytes(archive, '${prefix}libs.zip', libsZip);
      }
      final dataZip = _zipDirectory(
        store.paths.dataFor(rule.title),
      );
      if (dataZip != null) {
        _addBytes(archive, '${prefix}data.zip', dataZip);
      }
      final data2Zip = _zipDirectory(
        store.paths.data2For(rule.title),
      );
      if (data2Zip != null) {
        _addBytes(archive, '${prefix}data2.zip', data2Zip);
      }
      count++;
    }
    if (count == 0) return Uint8List(0);
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  Uint8List? _zipDirectory(
    Directory directory, {
    Set<String> skipNames = const {},
  }) {
    if (!directory.existsSync()) return null;
    final archive = Archive();
    var count = 0;
    for (final entity in directory.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = path.relative(entity.path, from: directory.path);
      if (skipNames.contains(path.basename(relative))) continue;
      final bytes = entity.readAsBytesSync();
      _addBytes(archive, relative.replaceAll('\\', '/'), bytes);
      count++;
    }
    if (count == 0) return null;
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _safeName(String value) {
    return HikerPaths.safeSegment(value);
  }

  static void _addText(Archive archive, String name, String text) {
    _addBytes(archive, name, utf8.encode(text));
  }

  static void _addBytes(Archive archive, String name, List<int> bytes) {
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }
}
