import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

void main() {
  group('HikerHostPathResolver', () {
    late Directory temp;
    late HikerPaths paths;
    late Set<String> approved;
    late HikerHostPathResolver resolver;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('hiker_host_paths_');
      paths = await HikerPaths.open(root: temp);
      approved = <String>{};
      resolver = HikerHostPathResolver(
        paths: paths,
        ruleTitle: '路径测试',
        approvedExternalPaths: approved,
      );
    });

    tearDown(() async {
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    test('相对路径保持在当前规则包目录', () {
      final expected = path.normalize(
        path.join(paths.rulePackageFor('路径测试').path, 'assets', 'a.js'),
      );
      expect(path.equals(resolver.resolve('assets/a.js'), expected), isTrue);
    });

    test('hiker://files 支持 libs/data/data2/cache/rules', () {
      expect(
        resolver.resolve('hiker://files/libs/sub/a.js'),
        path.normalize(
          path.join(paths.libsFor('路径测试').path, 'sub', 'a.js'),
        ),
      );
      expect(
        resolver.resolve('hiker://files/data/路径测试/a.txt'),
        path.normalize(
          path.join(paths.dataFor('路径测试').path, 'a.txt'),
        ),
      );
      expect(
        resolver.resolve('hiker://files/data2/a.txt'),
        path.normalize(
          path.join(paths.data2For('路径测试').path, 'a.txt'),
        ),
      );
      expect(
        resolver.resolve('hiker://files/cache/a.txt'),
        path.normalize(path.join(paths.cache.path, 'a.txt')),
      );
      expect(
        resolver.resolve('hiker://files/rules/a.json'),
        path.normalize(path.join(paths.rules.path, 'a.json')),
      );
    });

    test('目录穿越被拒绝', () {
      expect(
        () => resolver.resolve('hiker://files/libs/../../../../outside.txt'),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.message,
            'message',
            'Hiker 文件路径越界',
          ),
        ),
      );
    });

    test('外部文件只有精确路径或已授权目录可访问', () {
      final external = Directory(
        path.join(
          Directory.systemTemp.path,
          'hiker-approved-${temp.path.hashCode}',
        ),
      )..createSync(recursive: true);
      addTearDown(() async {
        if (external.existsSync()) await external.delete(recursive: true);
      });
      final externalFile = path.join(external.path, 'a.txt');

      expect(
        () => resolver.resolve(externalFile),
        throwsA(isA<FileSystemException>()),
      );

      approved.add(path.normalize(external.path));
      expect(path.normalize(resolver.resolve(externalFile)), externalFile);
    });

    test('Android 公共存储路径转换保持兼容', () {
      expect(
        HikerHostPathResolver.androidStorageRelative(
          '/storage/emulated/0/Download/a.txt',
        ),
        'Download/a.txt',
      );
      expect(
        HikerHostPathResolver.androidStorageRelative('/sdcard/'),
        '',
      );
      expect(
        HikerHostPathResolver.androidStorageRelative('/private/a.txt'),
        isNull,
      );
    });
  });
}
