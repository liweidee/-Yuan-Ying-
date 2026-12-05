import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/views/gesture_lock_page.dart';

class GestureLockOverlayHost extends StatelessWidget {
  const GestureLockOverlayHost({
    super.key,
    required this.child,
    this.controller,
  });

  final Widget child;
  final GestureLockController? controller;

  @override
  Widget build(BuildContext context) {
    final lockController = controller ?? Get.find<GestureLockController>();
    return Obx(() {
      if (!lockController.isLocked.value) return child;
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ExcludeSemantics(
            key: const ValueKey<String>('gesture_lock_exclude_semantics'),
            child: ExcludeFocus(
              key: const ValueKey<String>('gesture_lock_exclude_focus'),
              child: AbsorbPointer(
                key: const ValueKey<String>('gesture_lock_absorb_pointer'),
                child: child,
              ),
            ),
          ),
          Positioned.fill(
            child: GestureLockPage(
              key: const ValueKey<String>('gesture_lock_page'),
              controller: lockController,
            ),
          ),
        ],
      );
    });
  }
}
