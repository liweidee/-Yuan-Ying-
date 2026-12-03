/// WebView 平台能力判定。
///
/// `FindInteractionController` 的官方实现仅覆盖 Android、iOS 和 macOS。
/// Windows 0.6.0 提供旧版 WebView 控制器查找通道，但没有实现平台工厂；
/// 在 Windows 上构造新控制器会直接抛 `UnimplementedError`。
library;

import 'package:flutter/foundation.dart';

bool supportsPlatformFindInteraction(
  TargetPlatform platform, {
  bool isWeb = false,
}) {
  if (isWeb) return false;
  return switch (platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => true,
    TargetPlatform.fuchsia ||
    TargetPlatform.linux ||
    TargetPlatform.windows => false,
  };
}
