import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

/// 修复历史版本或规则自身在共享 `hiker://files` 中留下的可确定损坏文件。
abstract final class HikerLegacyFileRepair {
  static const String _duanNianParseSuffix = '/rules/duannian/myparse.json';
  static String sanitizeText(String resolvedPath, String content) {
    final normalized = resolvedPath.replaceAll('\\', '/').toLowerCase();
    if (!normalized.endsWith(_duanNianParseSuffix)) return content;
    final trimmed = content.trimRight();
    final match = RegExp(
      r'^([\s\S]*\})\r?\n[ \t]*x1[ \t]*$',
    ).firstMatch(trimmed);
    return match == null ? content : match.group(1)!;
  }

  static Future<void> repair(HikerPaths paths) async {
    final parseFile = File(
      path.join(paths.rules.path, 'DuanNian', 'MyParse.json'),
    );
    if (parseFile.existsSync()) {
      final source = parseFile.readAsStringSync();
      final repaired = sanitizeText(parseFile.path, source);
      if (repaired != source) {
        await parseFile.writeAsString(repaired, flush: true);
      }
    }
    await _repairLyricsThemeManifests(paths);
  }

  static Future<void> _repairLyricsThemeManifests(HikerPaths paths) async {
    final themeRoot = Directory(
      path.join(
        paths.rules.path,
        'Thomas',
        'gcsp1999',
        'theme',
      ),
    );
    if (!themeRoot.existsSync()) return;
    final manifests = themeRoot
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => path.basename(file.path) == 'install.json')
        .toList(growable: false);
    for (final manifest in manifests) {
      String? themeName;
      try {
        final decoded = jsonDecode(manifest.readAsStringSync());
        if (decoded is Map) {
          final current = decoded['this']?.toString().trim() ?? '';
          final names = decoded['name'];
          final first = names is List && names.isNotEmpty
              ? names.first.toString().trim()
              : '';
          themeName = current.isNotEmpty ? current : first;
        }
      } on Object {
        themeName = null;
      }
      if (themeName == null || themeName.isEmpty) continue;
      final digest = md5.convert(utf8.encode(themeName)).toString();
      final dataFile = File(
        path.join(path.dirname(manifest.path), '$digest.json'),
      );
      if (!dataFile.existsSync()) {
        await manifest.delete();
      }
    }
  }
}
