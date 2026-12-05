import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/push/models/push_route_plan.dart';

class PushRouteExecutor {
  const PushRouteExecutor();

  Future<bool> execute(PushRoutePlan plan) async {
    await _waitUntilPostFrameIfBuilding();
    final navigator = Get.key.currentState;
    if (navigator == null) return false;

    final replaceCurrent = Get.currentRoute == plan.route;
    try {
      final Future<Object?> navigation;
      if (replaceCurrent) {
        navigation = navigator.pushReplacementNamed(
          plan.route,
          arguments: plan.arguments,
        );
      } else {
        navigation = navigator.pushNamed(
          plan.route,
          arguments: plan.arguments,
        );
      }
      unawaited(
        navigation.catchError((Object error) {
          debugPrint('[PushRouteExecutor] navigation failed: $error');
          return null;
        }),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _waitUntilPostFrameIfBuilding() {
    final binding = SchedulerBinding.instance;
    final phase = binding.schedulerPhase;
    if (phase != SchedulerPhase.persistentCallbacks &&
        phase != SchedulerPhase.transientCallbacks) {
      return Future<void>.value();
    }
    final completer = Completer<void>();
    binding.addPostFrameCallback((_) => completer.complete());
    return completer.future;
  }
}
