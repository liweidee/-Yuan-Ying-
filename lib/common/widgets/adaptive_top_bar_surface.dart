import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Shared top-bar chrome for WebView hosts.
///
/// The bar itself owns the status-bar inset and its background. This avoids
/// using a page-level SafeArea, which otherwise leaves a differently colored
/// strip above the toolbar on iOS when wallpaper mode is enabled.
class AdaptiveTopBarSurface extends StatelessWidget {
  const AdaptiveTopBarSurface({
    super.key,
    required this.wallpaperActive,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(8, 4, 4, 6),
  });

  final bool wallpaperActive;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mediaTop = MediaQuery.viewPaddingOf(context).top;
    final rawTop = MediaQueryData.fromView(View.of(context)).viewPadding.top;
    final topInset = math.max(mediaTop, rawTop);
    final resolvedPadding = padding.copyWith(
      top: wallpaperActive ? topInset + padding.top : padding.top,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = cs.outline.withValues(alpha: 0.08);

    if (wallpaperActive) {
      return RepaintBoundary(
        child: ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              width: double.infinity,
              padding: resolvedPadding,
              decoration: BoxDecoration(
                color: cs.surface.withValues(alpha: isDark ? 0.75 : 0.65),
                border: Border(
                  bottom: BorderSide(color: borderColor, width: 0.5),
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          bottom: BorderSide(color: borderColor, width: 0.5),
        ),
      ),
      child: Padding(padding: resolvedPadding, child: child),
    );
  }
}
