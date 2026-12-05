import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/utils/live_desktop_layout.dart';

void main() {
  test('默认比例在合法范围内', () {
    expect(
      LiveDesktopLayout.clampRatio(
        LiveDesktopLayout.defaultPlayerRatio,
        const Size(1200, 800),
      ),
      LiveDesktopLayout.defaultPlayerRatio,
    );
  });

  test('窄播放区下比例不超过 16:9 可用高度', () {
    const size = Size(580, 600);
    final maxRatio = LiveDesktopLayout.maxRatioFor(size);

    expect(maxRatio, closeTo(0.54375, 0.00001));
    expect(
      LiveDesktopLayout.clampRatio(0.75, size),
      closeTo(maxRatio, 0.00001),
    );
  });

  test('极矮窗口不会产生超过宽度约束的视频高度', () {
    const size = Size(500, 800);

    expect(
      LiveDesktopLayout.clampRatio(0.5, size),
      closeTo(500 * 9 / 16 / 800, 0.00001),
    );
  });

  test('最小视频比例不小于 35%', () {
    expect(
      LiveDesktopLayout.clampRatio(0.1, const Size(1600, 900)),
      LiveDesktopLayout.minPlayerRatio,
    );
  });

  test('最大视频比例不超过 78%', () {
    expect(
      LiveDesktopLayout.clampRatio(0.95, const Size(1920, 1080)),
      LiveDesktopLayout.maxPlayerRatio,
    );
  });

  test('非法尺寸或比例回退到安全值', () {
    expect(
      LiveDesktopLayout.maxRatioFor(const Size(double.infinity, 600)),
      LiveDesktopLayout.defaultPlayerRatio,
    );
    expect(
      LiveDesktopLayout.clampRatio(double.nan, const Size(1200, 800)),
      LiveDesktopLayout.defaultPlayerRatio,
    );
  });
}
