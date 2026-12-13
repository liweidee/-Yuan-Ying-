import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

void main() {
  group('HikerHostFileService', () {
    late Directory temp;
    late HikerPaths paths;
    late HikerHostPathResolver resolver;
    late HikerHostFileService service;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('hiker_host_files_');
      paths = await HikerPaths.open(root: temp);
      resolver = HikerHostPathResolver(
        paths: paths,
        ruleTitle: '文件测试',
        approvedExternalPaths: <String>{},
      );
      service = HikerHostFileService(pathResolver: resolver);
    });

    tearDown(() async {
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    test('文本、Base64、二进制追加和 Hex 读写', () async {
      await service.writeText('data/a.txt', '中文');
      expect(service.read(rawPath: 'data/a.txt', base64Mode: false), '中文');
      expect(
        service.read(rawPath: 'data/a.txt', base64Mode: true),
        base64Encode(utf8.encode('中文')),
      );

      await service.writeBinary('data/a.bin', [1, 2]);
      await service.appendBinary('data/a.bin', [3, 4]);
      expect(
        File(
          resolver.resolve('data/a.bin'),
        ).readAsBytesSync(),
        [1, 2, 3, 4],
      );

      await service.writeHex('data/a.hex', '0A 0b\nFF');
      expect(
        File(
          resolver.resolve('data/a.hex'),
        ).readAsBytesSync(),
        [10, 11, 255],
      );
    });

    test('文件元数据、目录排序和重命名保持稳定', () async {
      await service.writeText('data/z.txt', 'z');
      await service.writeText('data/a.txt', 'a');
      Directory(resolver.resolve('data/sub')).createSync(recursive: true);

      final info = service.fileInfo('data/a.txt');
      expect(info['exists'], isTrue);
      expect(info['file'], isTrue);
      expect(info['size'], 1);

      final entries = service.listFiles('data');
      expect(entries.first['directory'], isTrue);
      expect(entries.skip(1).map((entry) => entry['name']), [
        'a.txt',
        'z.txt',
      ]);

      final renamed = service.rename('data/a.txt', 'b.txt');
      expect(path.basename(renamed), 'b.txt');
      expect(service.fileInfo('data/b.txt')['exists'], isTrue);
    });

    test('文件和目录复制及大小格式化', () async {
      await service.writeText('data/source/a.txt', 'a');
      await service.writeText('data/source/sub/b.txt', 'b');
      Directory(resolver.resolve('data/target')).createSync(recursive: true);

      expect(service.copyFiles('data/source', 'data/target'), 3);
      expect(
        File(
          resolver.resolve('data/target/sub/b.txt'),
        ).readAsStringSync(),
        'b',
      );
      expect(service.copyFiles('data/source/a.txt', 'data/copied.txt'), 1);
      expect(
        File(
          resolver.resolve('data/copied.txt'),
        ).readAsStringSync(),
        'a',
      );

      expect(HikerHostFileService.formatSize(0), '0B');
      expect(HikerHostFileService.formatSize(1024), '1.00KB');
      expect(HikerHostFileService.formatSize(1536), '1.50KB');
    });
  });
}
