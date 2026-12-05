import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_storage_keys.dart';

abstract interface class GestureLockStore {
  GestureLockConfig read();

  Future<void> savePattern({
    required String salt,
    required String hash,
    required int hashVersion,
  });

  Future<void> setEnabled(bool value);

  Future<void> clear();
}

class HiveGestureLockStore implements GestureLockStore {
  HiveGestureLockStore(this._box);

  final Box<dynamic> _box;

  @override
  GestureLockConfig read() {
    final salt = _box.get(GestureLockStorageKeys.salt);
    final hash = _box.get(GestureLockStorageKeys.hash);
    final hashVersion = _box.get(GestureLockStorageKeys.hashVersion);
    return GestureLockConfig(
      enabled: _box.get(GestureLockStorageKeys.enabled) == true,
      salt: salt is String ? salt : '',
      hash: hash is String ? hash : '',
      hashVersion: hashVersion is int ? hashVersion : 0,
    );
  }

  @override
  Future<void> savePattern({
    required String salt,
    required String hash,
    required int hashVersion,
  }) async {
    await _box.putAll(<String, dynamic>{
      GestureLockStorageKeys.salt: salt,
      GestureLockStorageKeys.hash: hash,
      GestureLockStorageKeys.hashVersion: hashVersion,
      GestureLockStorageKeys.enabled: true,
    });
  }

  @override
  Future<void> setEnabled(bool value) async {
    await _box.put(GestureLockStorageKeys.enabled, value);
  }

  @override
  Future<void> clear() async {
    await _box.deleteAll(const <String>[
      GestureLockStorageKeys.enabled,
      GestureLockStorageKeys.salt,
      GestureLockStorageKeys.hash,
      GestureLockStorageKeys.hashVersion,
    ]);
  }
}
