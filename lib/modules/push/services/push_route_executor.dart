import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show NavigatorState;
import 'package:get/get.dart';
import 'package:yuanying/modules/push/models/push_route_plan.dart';
import 'package:yuanying/modules/pan_drive/pan_cloud_entry.dart';
import 'package:yuanying/core/routes/app_pages.dart';

class PushRouteExecutor {
  const PushRouteExecutor();

  Future<bool> execute(PushRoutePlan plan) async {
    await _waitUntilPostFrameIfBuilding();
    final navigator = Get.key.currentState;
    if (navigator == null) return false;

    Future<bool> navigateOriginal() => _navigate(plan, navigator);
    final site = plan.arguments['site'];
    final vodId = plan.arguments['vodId'];
    if (plan.route == AppPages.detail &&
        site is Map &&
        vodId is String &&
        (site['key'] == 'push_agent' ||
            site['name'].toString().contains('push_agent'))) {
      final context = navigator.context;
      if (!context.mounted) return false;
      final handled = await openPanCloudEntry(
        context: context,
        content: vodId,
        openOnline: () async {
          await navigateOriginal();
        },
      );
      if (handled) return true;
    }
    return navigateOriginal();
  }

  Future<bool> _navigate(
    PushRoutePlan plan,
    NavigatorState navigator,
  ) async {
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
