import 'package:get/get.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';
import 'package:yuanying/modules/privacy/services/gesture_lock_store.dart';

class GestureLockController extends GetxController {
  GestureLockController(this._store) {
    reloadFromStorage(lockOnLoad: true);
  }

  final GestureLockStore _store;

  final RxBool isLocked = false.obs;
  final RxBool enabled = false.obs;
  final RxBool hasPattern = false.obs;

  GestureLockConfig _config = const GestureLockConfig();

  void reloadFromStorage({bool lockOnLoad = false}) {
    _config = _store.read();
    final configured = _config.hasPattern;
    final active = configured && _config.enabled;
    hasPattern.value = configured;
    enabled.value = active;
    isLocked.value = active && lockOnLoad;
  }

  bool verifyPattern(List<int> pattern) {
    if (!_config.hasPattern || !GestureHasher.isValidPattern(pattern)) {
      return false;
    }
    final target = GestureHasher.hashPattern(pattern, _config.salt);
    final matches = GestureHasher.constantTimeEquals(target, _config.hash);
    if (matches && isLocked.value) {
      isLocked.value = false;
    }
    return matches;
  }

  Future<void> savePattern(List<int> pattern) async {
    if (!GestureHasher.isValidPattern(pattern)) {
      throw ArgumentError('手势至少需要连接 4 个不重复的点');
    }
    final salt = GestureHasher.generateSalt();
    final hash = GestureHasher.hashPattern(pattern, salt);
    const hashVersion = GestureHasher.currentHashVersion;
    await _store.savePattern(
      salt: salt,
      hash: hash,
      hashVersion: hashVersion,
    );
    _config = GestureLockConfig(
      enabled: true,
      salt: salt,
      hash: hash,
      hashVersion: hashVersion,
    );
    hasPattern.value = true;
    enabled.value = true;
    isLocked.value = false;
  }

  Future<void> setEnabled(bool value) async {
    if (value && !_config.hasPattern) {
      throw StateError('请先设置手势密码');
    }
    await _store.setEnabled(value);
    _config = _config.copyWith(enabled: value);
    enabled.value = value;
    if (!value) {
      isLocked.value = false;
    }
  }

  Future<void> clearPattern() async {
    await _store.clear();
    _config = const GestureLockConfig();
    enabled.value = false;
    hasPattern.value = false;
    isLocked.value = false;
  }
}
