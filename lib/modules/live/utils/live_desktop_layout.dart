import 'dart:math' as math;
import 'dart:ui';

abstract final class LiveDesktopLayout {
  static const double defaultPlayerRatio = 0.62;
  static const double minPlayerRatio = 0.35;
  static const double maxPlayerRatio = 0.78;

  static double maxRatioFor(Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.height <= 0 ||
        size.width <= 0) {
      return defaultPlayerRatio;
    }
    final aspectLimit = size.width * 9 / 16 / size.height;
    return math.min(maxPlayerRatio, aspectLimit);
  }

  static double clampRatio(double ratio, Size size) {
    final maxRatio = maxRatioFor(size);
    final minRatio = math.min(minPlayerRatio, maxRatio);
    final safeRatio = ratio.isFinite ? ratio : defaultPlayerRatio;
    return safeRatio.clamp(minRatio, maxRatio).toDouble();
  }
}
