import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/browser/services/browser_webview_support.dart';

void main() {
  test('Windows 不使用未实现的 FindInteractionController 工厂', () {
    expect(
      supportsPlatformFindInteraction(TargetPlatform.windows),
      isFalse,
    );
  });

  test('Android/iOS/macOS 使用 FindInteractionController', () {
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    ]) {
      expect(supportsPlatformFindInteraction(platform), isTrue);
    }
  });

  test('Web 不使用原生平台查找控制器', () {
    expect(
      supportsPlatformFindInteraction(TargetPlatform.android, isWeb: true),
      isFalse,
    );
  });
}
