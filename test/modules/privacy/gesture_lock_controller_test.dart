import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';

import 'gesture_lock_test_support.dart';

void main() {
  const pattern = <int>[0, 1, 2, 5];
  const salt = '0123456789abcdef0123456789abcdef';
  final hash = GestureHasher.hashPattern(pattern, salt);

  GestureLockConfig config({bool enabled = true}) {
    return GestureLockConfig(
      enabled: enabled,
      salt: salt,
      hash: hash,
      hashVersion: GestureHasher.currentHashVersion,
    );
  }

  test('未设置手势时冷启动保持可访问', () {
    final controller = GestureLockController(MemoryGestureLockStore());

    expect(controller.hasPattern.value, isFalse);
    expect(controller.enabled.value, isFalse);
    expect(controller.isLocked.value, isFalse);
  });

  test('已启用手势时冷启动锁定，正确手势才解锁', () {
    final controller = GestureLockController(
      MemoryGestureLockStore(config()),
    );

    expect(controller.isLocked.value, isTrue);
    expect(controller.verifyPattern(<int>[0, 1, 2, 6]), isFalse);
    expect(controller.isLocked.value, isTrue);
    expect(controller.verifyPattern(pattern), isTrue);
    expect(controller.isLocked.value, isFalse);
  });

  test('保存手势后当前会话不锁定，再次冷启动会锁定', () async {
    final store = MemoryGestureLockStore();
    final firstSession = GestureLockController(store);

    await firstSession.savePattern(pattern);
    expect(firstSession.hasPattern.value, isTrue);
    expect(firstSession.enabled.value, isTrue);
    expect(firstSession.isLocked.value, isFalse);

    final nextSession = GestureLockController(store);
    expect(nextSession.isLocked.value, isTrue);
    expect(nextSession.verifyPattern(pattern), isTrue);
    expect(nextSession.isLocked.value, isFalse);
  });

  test('关闭和删除手势后不再冷启动锁定', () async {
    final store = MemoryGestureLockStore(config());
    final controller = GestureLockController(store);
    expect(controller.verifyPattern(pattern), isTrue);

    await controller.setEnabled(false);
    expect(controller.enabled.value, isFalse);
    expect(GestureLockController(store).isLocked.value, isFalse);

    await controller.clearPattern();
    expect(controller.hasPattern.value, isFalse);
    expect(controller.enabled.value, isFalse);
    expect(controller.isLocked.value, isFalse);
  });

  test('配置损坏时不形成无法进入应用的死锁', () {
    final controller = GestureLockController(
      MemoryGestureLockStore(
        const GestureLockConfig(enabled: true, salt: 'broken'),
      ),
    );

    expect(controller.hasPattern.value, isFalse);
    expect(controller.enabled.value, isFalse);
    expect(controller.isLocked.value, isFalse);
  });
}
