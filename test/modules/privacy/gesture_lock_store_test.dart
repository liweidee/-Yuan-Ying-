import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_storage_keys.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';
import 'package:yuanying/modules/privacy/services/gesture_lock_store.dart';
import 'package:yuanying/services/backup/backup_registry.dart';

void main() {
  late Directory temporaryDirectory;
  late Box<dynamic> box;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'yuanying_gesture_lock_',
    );
    Hive.init(temporaryDirectory.path);
    box = await Hive.openBox<dynamic>(GestureLockStorageKeys.box);
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteFromDisk();
    await temporaryDirectory.delete(recursive: true);
  });

  test('独立 Box 持久化加盐哈希并支持清除', () async {
    final store = HiveGestureLockStore(box);
    const salt = '0123456789abcdef0123456789abcdef';
    final hash = GestureHasher.hashPattern(<int>[0, 1, 2, 5], salt);

    await store.savePattern(
      salt: salt,
      hash: hash,
      hashVersion: GestureHasher.currentHashVersion,
    );
    final saved = store.read();
    expect(saved.enabled, isTrue);
    expect(saved.salt, salt);
    expect(saved.hash, hash);
    expect(saved.hasPattern, isTrue);

    await store.clear();
    final cleared = store.read();
    expect(cleared.enabled, isFalse);
    expect(cleared.hasPattern, isFalse);
  });

  test('手势锁 Box 不进入设置备份清单', () {
    expect(
      BackupRegistry.byName(GestureLockStorageKeys.box),
      isNull,
    );
  });
}
