import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/services/gesture_lock_store.dart';

class MemoryGestureLockStore implements GestureLockStore {
  MemoryGestureLockStore([GestureLockConfig config = const GestureLockConfig()])
    : _config = config;

  GestureLockConfig _config;

  @override
  GestureLockConfig read() => _config;

  @override
  Future<void> savePattern({
    required String salt,
    required String hash,
    required int hashVersion,
  }) async {
    _config = GestureLockConfig(
      enabled: true,
      salt: salt,
      hash: hash,
      hashVersion: hashVersion,
    );
  }

  @override
  Future<void> setEnabled(bool value) async {
    _config = _config.copyWith(enabled: value);
  }

  @override
  Future<void> clear() async {
    _config = const GestureLockConfig();
  }
}
