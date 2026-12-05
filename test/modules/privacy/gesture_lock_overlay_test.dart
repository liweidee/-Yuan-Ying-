import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_config.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';
import 'package:yuanying/modules/privacy/views/gesture_lock_page.dart';
import 'package:yuanying/modules/privacy/widgets/gesture_lock_overlay_host.dart';

import 'gesture_lock_test_support.dart';

void main() {
  const pattern = <int>[0, 1, 2, 5];
  const salt = '0123456789abcdef0123456789abcdef';
  final hash = GestureHasher.hashPattern(pattern, salt);

  testWidgets('锁定时隔离底层输入、焦点和语义，解锁后恢复应用', (tester) async {
    final controller = GestureLockController(
      MemoryGestureLockStore(
        GestureLockConfig(
          enabled: true,
          salt: salt,
          hash: hash,
          hashVersion: GestureHasher.currentHashVersion,
        ),
      ),
    );
    var tapCount = 0;

    await tester.pumpWidget(
      GetMaterialApp(
        home: GestureLockOverlayHost(
          controller: controller,
          child: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => tapCount++,
                child: const Text('应用主页'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(GestureLockPage), findsOneWidget);
    expect(
      tester
          .widget<AbsorbPointer>(
            find.byKey(const ValueKey<String>('gesture_lock_absorb_pointer')),
          )
          .absorbing,
      isTrue,
    );
    expect(
      tester
          .widget<ExcludeFocus>(
            find.byKey(const ValueKey<String>('gesture_lock_exclude_focus')),
          )
          .excluding,
      isTrue,
    );
    expect(
      tester
          .widget<ExcludeSemantics>(
            find.byKey(
              const ValueKey<String>('gesture_lock_exclude_semantics'),
            ),
          )
          .excluding,
      isTrue,
    );
    expect(tapCount, 0);

    expect(controller.verifyPattern(pattern), isTrue);
    await tester.pump();
    expect(find.byType(GestureLockPage), findsNothing);
    expect(find.text('应用主页'), findsOneWidget);
  });

  testWidgets('后台与恢复前台不会重新锁定', (tester) async {
    final controller = GestureLockController(
      MemoryGestureLockStore(
        GestureLockConfig(
          enabled: true,
          salt: salt,
          hash: hash,
          hashVersion: GestureHasher.currentHashVersion,
        ),
      ),
    );
    expect(controller.verifyPattern(pattern), isTrue);

    await tester.pumpWidget(
      GetMaterialApp(
        home: GestureLockOverlayHost(
          controller: controller,
          child: const Scaffold(body: Text('已解锁页面')),
        ),
      ),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(controller.isLocked.value, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(controller.isLocked.value, isFalse);
    expect(find.text('已解锁页面'), findsOneWidget);
  });
}
