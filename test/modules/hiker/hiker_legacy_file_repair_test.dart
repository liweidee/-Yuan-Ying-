import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_legacy_file_repair.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

void main() {
  test('修复 dm盒子 写坏的 MyParse.json 并识别歌词适配残缺主题清单', () async {
    final temp = await Directory.systemTemp.createTemp('hiker_file_repair_');
    addTearDown(() async {
      if (temp.existsSync()) await temp.delete(recursive: true);
    });
    final paths = await HikerPaths.open(root: temp);

    final parseFile = File(
      path.join(paths.rules.path, 'DuanNian', 'MyParse.json'),
    );
    await parseFile.parent.create(recursive: true);
    await parseFile.writeAsString(
      '{"settings":{},"title":[],"codes":{}}\n    x1\n',
      flush: true,
    );

    final themeDir = Directory(
      path.join(
        paths.rules.path,
        'Thomas',
        'gcsp1999',
        'theme',
        'home',
      ),
    );
    await themeDir.create(recursive: true);
    final orphanManifest = File(path.join(themeDir.path, 'install.json'));
    await orphanManifest.writeAsString(
      jsonEncode(<String, Object>{
        'this': '程序默认',
        'name': ['程序默认'],
      }),
      flush: true,
    );

    final healthyDir = Directory(path.join(themeDir.path, 'healthy'));
    await healthyDir.create(recursive: true);
    final healthyManifest = File(
      path.join(healthyDir.path, 'install.json'),
    );
    await healthyManifest.writeAsString(
      jsonEncode(<String, Object>{
        'this': '正常主题',
        'name': ['正常主题'],
      }),
      flush: true,
    );
    final healthyDigest = md5.convert(utf8.encode('正常主题')).toString();
    await File(
      path.join(healthyDir.path, '$healthyDigest.json'),
    ).writeAsString('[]', flush: true);

    await HikerLegacyFileRepair.repair(paths);

    final repaired = jsonDecode(parseFile.readAsStringSync());
    expect(repaired, isA<Map>());
    expect(parseFile.readAsStringSync(), isNot(contains('x1')));
    expect(orphanManifest.existsSync(), isFalse);
    expect(healthyManifest.existsSync(), isTrue);
  });

  test('只清洗 DuanNian/MyParse.json 的确定尾部，不改其他规则文件', () {
    const source = '{"codes":{}}\n x1\n';
    expect(
      HikerLegacyFileRepair.sanitizeText(
        r'C:\temp\hiker\rules\DuanNian\MyParse.json',
        source,
      ),
      '{"codes":{}}',
    );
    expect(
      HikerLegacyFileRepair.sanitizeText(
        r'C:\temp\hiker\rules\Other\config.json',
        source,
      ),
      source,
    );
  });
}
