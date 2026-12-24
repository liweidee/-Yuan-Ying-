import 'package:flutter/material.dart';

/// Provides a stable accessibility node for an icon-only control.
///
/// Material's [Tooltip] creates a temporary [OverlayPortal]. Flutter 3.44.1
/// can send that portal's semantic node to the Windows accessibility bridge
/// without its parent, producing repeated `Failed to update ui::AXTree` errors
/// while a mouse hovers over playback controls. This wrapper keeps the name and
/// tap action on the control's existing semantic position without creating an
/// overlay entry or changing on screen layout.
class StableControlSemantics extends StatelessWidget {
  const StableControlSemantics({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.excludeChildSemantics = true,
  });

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool excludeChildSemantics;

  @override
  Widget build(BuildContext context) {
    final content = excludeChildSemantics
        ? ExcludeSemantics(child: child)
        : child;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      child: content,
    );
  }
}
