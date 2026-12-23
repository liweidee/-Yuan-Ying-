import 'dart:ui';
import 'package:flutter/widgets.dart' show EdgeInsets;

/// 全局悬浮播放胶囊的位置计算。
///
/// 位置只依赖系统安全区和覆盖层尺寸，不读取任何页面导航栏。
class PlayerOverlayGeometry {
  const PlayerOverlayGeometry({
    required this.viewport,
    required this.safePadding,
    required this.overlaySize,
  });

  final Size viewport;
  final EdgeInsets safePadding;
  final Size overlaySize;

  static const double edgeInset = 8;
  static const double defaultRightInset = 12;
  static const double defaultVerticalRatio = 0.58;
  static const double edgeSnapDistance = 32;

  double get minX => safePadding.left + edgeInset;

  double get maxX =>
      (viewport.width - safePadding.right - edgeInset - overlaySize.width)
          .clamp(minX, double.infinity)
          .toDouble();

  double get minY => safePadding.top + edgeInset;

  double get maxY =>
      (viewport.height - safePadding.bottom - edgeInset - overlaySize.height)
          .clamp(minY, double.infinity)
          .toDouble();

  Offset get defaultOffset {
    final safeHeight = viewport.height - safePadding.top - safePadding.bottom;
    final centerY = safePadding.top + safeHeight * defaultVerticalRatio;
    final defaultX =
        viewport.width -
        safePadding.right -
        defaultRightInset -
        overlaySize.width;
    return clamp(Offset(defaultX, centerY - overlaySize.height / 2));
  }

  Offset clamp(Offset offset) {
    return Offset(
      offset.dx.clamp(minX, maxX).toDouble(),
      offset.dy.clamp(minY, maxY).toDouble(),
    );
  }

  Offset snapHorizontally(Offset offset) {
    final value = clamp(offset);
    if (value.dx - minX <= edgeSnapDistance) {
      return Offset(minX, value.dy);
    }
    if (maxX - value.dx <= edgeSnapDistance) {
      return Offset(maxX, value.dy);
    }
    return value;
  }

  Offset fromNormalized(double x, double y) {
    final normalizedX = x.clamp(0.0, 1.0).toDouble();
    final normalizedY = y.clamp(0.0, 1.0).toDouble();
    return Offset(
      minX + (maxX - minX) * normalizedX,
      minY + (maxY - minY) * normalizedY,
    );
  }

  /// 形态切换时以同一中心点定位新形态，避免控件跳到旧角落。
  Offset centeredAt(Offset center) {
    return clamp(
      center - Offset(overlaySize.width / 2, overlaySize.height / 2),
    );
  }

  Offset normalize(Offset offset) {
    final value = clamp(offset);
    final width = maxX - minX;
    final height = maxY - minY;
    return Offset(
      width == 0 ? 1 : (value.dx - minX) / width,
      height == 0 ? 0 : (value.dy - minY) / height,
    );
  }
}
