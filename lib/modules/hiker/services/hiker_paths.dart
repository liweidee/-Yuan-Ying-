import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class HikerPaths {
  HikerPaths._(this.root);

  final Directory root;

  Directory get rules => Directory(path.join(root.path, 'rules'));
  Directory get libs => Directory(path.join(root.path, 'libs'));
  Directory get data => Directory(path.join(root.path, 'data'));
  Directory get data2 => Directory(path.join(root.path, 'data2'));
  Directory get cache => Directory(path.join(root.path, 'cache'));
  Directory get downloads => Directory(path.join(root.path, 'downloads'));
  Directory get imports => Directory(path.join(root.path, 'imports'));
  Directory get exports => Directory(path.join(root.path, 'exports'));
  Directory get temp => Directory(path.join(root.path, 'temp'));

  static Future<HikerPaths> open({Directory? root}) async {
    final resolved =
        root ??
        Directory(
          path.join((await getApplicationSupportDirectory()).path, 'hiker'),
        );
    final paths = HikerPaths._(resolved);
    await paths.ensureReady();
    return paths;
  }

  Future<void> ensureReady() async {
    for (final directory in [
      root,
      rules,
      libs,
      data,
      data2,
      cache,
      downloads,
      imports,
      exports,
      temp,
    ]) {
      if (!directory.existsSync()) {
        await directory.create(recursive: true);
      }
    }
  }

  Directory libsFor(String title) =>
      Directory(path.join(libs.path, safeSegment(title)));

  Directory dataFor(String title) =>
      Directory(path.join(data.path, safeSegment(title)));

  Directory data2For(String title) =>
      Directory(path.join(data2.path, safeSegment(title)));

  Directory rulePackageFor(String title) =>
      Directory(path.join(rules.path, safeSegment(title)));

  static String safeSegment(String value) {
    final clean = value
        .trim()
        .replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')
        .replaceAll(RegExp(r'[\u0000-\u001f]'), '')
        .trim();
    final base = clean.isEmpty || clean == '.' || clean == '..'
        ? 'rule'
        : clean;
    final digest = md5.convert(value.codeUnits).toString().substring(0, 8);
    if (base == value && base.length <= 80) return base;
    final prefix = base.substring(0, base.length > 71 ? 71 : base.length);
    return '${prefix}_$digest';
  }

  static bool isWithin(Directory root, String candidate) {
    final rootPath = path.normalize(path.absolute(root.path));
    final candidatePath = path.normalize(path.absolute(candidate));
    return candidatePath == rootPath ||
        candidatePath.startsWith('$rootPath${path.separator}');
  }
}
