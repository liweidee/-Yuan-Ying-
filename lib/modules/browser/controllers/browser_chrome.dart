import 'package:flutter/foundation.dart' show ValueNotifier;

/// Shell collaboration hooks for the persistent browser tab.
abstract final class BrowserChrome {
  /// Returns true when the browser consumed the Android back request.
  static bool Function()? backHandler;

  /// Called when the shell switches away from the browser tab.
  static void Function()? pauseMediaHandler;

  /// Browser fullscreen signal for shells that do not use MainController.
  static final ValueNotifier<bool> immersive = ValueNotifier<bool>(false);
}
