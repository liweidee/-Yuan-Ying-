import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/utils/storage_manager.dart';

class GlobalPlayerOverlayController extends GetxController {
  final RxBool hiddenForRoute = false.obs;
  final RxInt exclusiveScopeCount = 0.obs;
  final RxString visibleRouteName = '/'.obs;

  final Set<String> _exclusiveScopes = <String>{};
  double? _savedX;
  double? _savedY;

  bool get hasSavedPosition => _savedX != null && _savedY != null;
  double get savedX => _savedX ?? 1;
  double get savedY => _savedY ?? 0;
  bool get isSuppressed =>
      hiddenForRoute.value || exclusiveScopeCount.value > 0;

  @override
  void onInit() {
    super.onInit();
    final raw = StorageManager.getSetting<Map>(
      SettingBoxKey.globalMusicOverlayPosition,
    );
    final x = raw?['x'];
    final y = raw?['y'];
    if (x is num && y is num && x.isFinite && y.isFinite) {
      _savedX = x.toDouble();
      _savedY = y.toDouble();
    }
  }

  void updateRoute(Route<dynamic>? route) {
    if (route is PopupRoute<dynamic>) {
      hiddenForRoute.value = true;
      return;
    }
    final name = route?.settings.name ?? '';
    visibleRouteName.value = name;
    hiddenForRoute.value = name == '/musicPlayer' || name == '/detail';
    if (name == '/detail') {
      enterExclusiveMedia('video-detail');
    } else {
      leaveExclusiveMedia('video-detail');
    }
  }

  /// 直播是主页面 Tab，不是独立命名路由，需要读取主壳当前选中的导航项。
  bool get isLiveTabActive {
    if (visibleRouteName.value != '/' || !Get.isRegistered<MainController>()) {
      return false;
    }
    final main = Get.find<MainController>();
    final index = main.selectedIndex.value;
    return index >= 0 &&
        index < main.navigationBars.length &&
        main.navigationBars[index] == NavigationBarType.live;
  }

  void enterExclusiveMedia(String scope) {
    if (!_exclusiveScopes.add(scope)) return;
    exclusiveScopeCount.value = _exclusiveScopes.length;
    if (Get.isRegistered<MusicPlayerController>()) {
      unawaited(Get.find<MusicPlayerController>().pauseForExclusiveMedia());
    }
  }

  void leaveExclusiveMedia(String scope) {
    if (!_exclusiveScopes.remove(scope)) return;
    exclusiveScopeCount.value = _exclusiveScopes.length;
  }

  void savePosition(double x, double y) {
    _savedX = x.clamp(0.0, 1.0).toDouble();
    _savedY = y.clamp(0.0, 1.0).toDouble();
    unawaited(
      StorageManager.setSetting(
        SettingBoxKey.globalMusicOverlayPosition,
        <String, double>{'x': _savedX!, 'y': _savedY!},
      ),
    );
  }
}

class GlobalPlayerRouteObserver extends NavigatorObserver {
  GlobalPlayerOverlayController? get _controller =>
      Get.isRegistered<GlobalPlayerOverlayController>()
      ? Get.find<GlobalPlayerOverlayController>()
      : null;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _controller?.updateRoute(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _controller?.updateRoute(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _controller?.updateRoute(newRoute);
  }
}
