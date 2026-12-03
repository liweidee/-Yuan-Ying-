import 'package:flutter/material.dart'
    show ButtonStyle, EdgeInsets, Size, SizedBox, WidgetStatePropertyAll;

/// Browser UI density values kept local to avoid coupling to another app shell.
abstract final class Ds {
  static const double fsBadge = 10;
  static const double fsCaption = 11;
  static const double fsBody = 12;
  static const double fsTitle = 13;
  static const double fsHead = 15;
  static const double fsDialog = 17;

  static const double sp1 = 2;
  static const double sp2 = 4;
  static const double sp3 = 6;
  static const double sp4 = 8;
  static const double sp5 = 12;
  static const double sp6 = 16;

  static const double r1 = 4;
  static const double r2 = 6;
  static const double r3 = 8;
  static const double r4 = 12;
  static const double rCapsule = 999;

  static const double ic1 = 14;
  static const double ic2 = 16;
  static const double ic3 = 18;
  static const double ic4 = 20;

  static ButtonStyle compactButton({
    WidgetStatePropertyAll<EdgeInsets>? padding,
  }) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 32)),
    padding:
        padding ??
        const WidgetStatePropertyAll<EdgeInsets>(
          EdgeInsets.symmetric(horizontal: sp5),
        ),
  );

  static const gapH2 = SizedBox(width: sp1);
  static const gapH4 = SizedBox(width: sp2);
  static const gapH6 = SizedBox(width: sp3);
  static const gapH8 = SizedBox(width: sp4);
  static const gapV2 = SizedBox(height: sp1);
  static const gapV4 = SizedBox(height: sp2);
  static const gapV6 = SizedBox(height: sp3);
  static const gapV8 = SizedBox(height: sp4);
}
