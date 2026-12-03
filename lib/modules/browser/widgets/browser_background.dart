import 'package:flutter/material.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

/// Browser chrome colors that follow the project's wallpaper/glass setting.
abstract final class BrowserBackground {
  static Color barColor(ColorScheme scheme) {
    if (!SettingPref.bgActive) return scheme.surface;
    final dark = scheme.brightness == Brightness.dark;
    return scheme.surface.withValues(alpha: dark ? 0.72 : 0.64);
  }

  static Color pageColor(ColorScheme scheme) {
    return SettingPref.bgActive ? Colors.transparent : scheme.surface;
  }
}
