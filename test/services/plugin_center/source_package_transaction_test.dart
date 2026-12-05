import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yuanying/modules/plugin_center/services/resource_install_transaction.dart';

void main() {
  test('source package strips only the top-level payload directory', () async {
    final staging = await Directory.systemTemp.createTemp('source-payload-');
    final dataRoot = await Directory.systemTemp.createTemp('source-data-');
    try {
      final catLib = Directory(p.join(staging.path, 'payload', 'catLib'));
      await catLib.create(recursive: true);
      await File(p.join(catLib.path, 'cat.js')).writeAsString('export {};');

      final spider = Directory(p.join(staging.path, 'spider', 'dr3'));
      await spider.create(recursive: true);
      await File(p.join(spider.path, 'demo.js')).writeAsString('export {};');
      await File(
        p.join(staging.path, 'source.json'),
      ).writeAsString('{"target":"dsplayer"}');

      await SourcePackageTransaction.run<void>(
        tag: 'test-payload',
        staging: staging,
        dataRoot: dataRoot,
        isCancelled: () => false,
        afterFilesCommitted: () async {},
      );

      expect(
        File(p.join(dataRoot.path, 'catLib', 'cat.js')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(dataRoot.path, 'spider', 'dr3', 'demo.js')).existsSync(),
        isTrue,
      );
      expect(Directory(p.join(dataRoot.path, 'payload')).existsSync(), isFalse);
      expect(File(p.join(dataRoot.path, 'source.json')).existsSync(), isFalse);
    } finally {
      await staging.delete(recursive: true);
      await dataRoot.delete(recursive: true);
    }
  });
}
