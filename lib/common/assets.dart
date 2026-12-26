abstract final class Assets {
  static const String loading = 'assets/images/loading.png';
  static const String avatarPlaceHolder = 'assets/images/noface.jpeg';

  static const String buffering = 'assets/images/loading.webp';
  static const String play = 'assets/images/play.png';
  static const String error = 'assets/images/error.svg';

  static const String logo = 'assets/images/logo/logo.png';
  static const String logoLight = 'assets/images/logo/logo_light.png';
  static const String logoDark = 'assets/images/logo/logo_dark.png';

  /// `assets/images/bg/` 中实际随应用打包的内置背景数量。
  static const int bgCount = 15;

  static String bg(int index) {
    final safeIndex = index.clamp(1, bgCount);
    return 'assets/images/bg/${safeIndex.toString().padLeft(2, '0')}.webp';
  }
}
