import 'dart:async';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;

import 'package:flutter/services.dart'
    show
        DeviceOrientation,
        MethodChannel,
        SystemChrome,
        SystemUiMode,
        SystemUiOverlay;

bool _isDesktopFullScreen = false;

/// 应用内真实全屏场景的来源。
///
/// 使用集合而不是单个 bool，避免两个全屏页面交替退出时提前解除另一个
/// 页面的全屏状态。
enum FullscreenOwner {
  video,
  live,
  browser,
  webTab,
  shortDrama,
  novelReader,
  mangaReader,
  webView,
}

final Set<FullscreenOwner> _fullscreenOwners = <FullscreenOwner>{};

/// 是否处于真正的应用全屏，而不是仅仅隐藏了系统栏或移除了安全区域。
final ValueNotifier<bool> appFullscreenActive = ValueNotifier<bool>(false);

bool get isAppFullscreen => _fullscreenOwners.isNotEmpty;

void enterAppFullscreen(FullscreenOwner owner) {
  _fullscreenOwners.add(owner);
  if (!appFullscreenActive.value) appFullscreenActive.value = true;
}

void exitAppFullscreen(FullscreenOwner owner) {
  _fullscreenOwners.remove(owner);
  final active = _fullscreenOwners.isNotEmpty;
  if (appFullscreenActive.value != active) appFullscreenActive.value = active;
}

void exitAllAppFullscreen() {
  _fullscreenOwners.clear();
  if (appFullscreenActive.value) appFullscreenActive.value = false;
}

@visibleForTesting
void resetAppFullscreenForTest() => exitAllAppFullscreen();

/// 系统栏是否被隐藏，供布局和平台 UI 状态读取。
///
/// 它不等同于应用全屏：例如“移除安全区域”也会主动隐藏系统栏。
final ValueNotifier<bool> systemBarHidden = ValueNotifier<bool>(false);

@pragma('vm:notify-debugger-on-exception')
Future<void> enterDesktopFullScreen({bool inAppFullScreen = false}) async {
  if (!inAppFullScreen && !_isDesktopFullScreen) {
    _isDesktopFullScreen = true;
    try {
      await const MethodChannel(
        'com.alexmercerind/media_kit_video',
      ).invokeMethod('Utils.EnterNativeFullscreen');
    } catch (_) {}
  }
}

@pragma('vm:notify-debugger-on-exception')
Future<void> exitDesktopFullScreen() async {
  if (_isDesktopFullScreen) {
    _isDesktopFullScreen = false;
    try {
      await const MethodChannel(
        'com.alexmercerind/media_kit_video',
      ).invokeMethod('Utils.ExitNativeFullscreen');
    } catch (_) {}
  }
}

List<DeviceOrientation>? _lastOrientation;
Future<void>? _setPreferredOrientations(List<DeviceOrientation> orientations) {
  if (_lastOrientation == orientations) {
    return null;
  }
  _lastOrientation = orientations;
  return SystemChrome.setPreferredOrientations(orientations);
}

Future<void>? portraitUpMode() {
  return _setPreferredOrientations(const [DeviceOrientation.portraitUp]);
}

Future<void>? portraitDownMode() {
  return _setPreferredOrientations(const [DeviceOrientation.portraitDown]);
}

Future<void>? landscapeLeftMode() {
  return _setPreferredOrientations(const [DeviceOrientation.landscapeLeft]);
}

Future<void>? landscapeRightMode() {
  return _setPreferredOrientations(const [DeviceOrientation.landscapeRight]);
}

Future<void>? fullMode() {
  return _setPreferredOrientations(
    const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ],
  );
}

bool _showSystemBar = true;
bool get showSystemBar_ => _showSystemBar;

Future<void>? hideSystemBar() {
  if (!_showSystemBar) {
    systemBarHidden.value = true;
    return null;
  }
  _showSystemBar = false;
  systemBarHidden.value = true;
  return SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
}

Future<void>? showSystemBar() {
  if (_showSystemBar) {
    systemBarHidden.value = false;
    return null;
  }
  _showSystemBar = true;
  systemBarHidden.value = false;
  return SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
    overlays: SystemUiOverlay.values,
  );
}
