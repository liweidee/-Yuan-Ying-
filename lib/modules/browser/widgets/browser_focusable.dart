import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Minimal focus/keyboard wrapper for browser cards and rows.
///
/// Touch behavior stays on the child's InkWell. Remote/keyboard Enter and
/// Select activate the same action and expose a visible outline.
class DsFocusable extends StatefulWidget {
  const DsFocusable({
    super.key,
    required this.child,
    this.onActivate,
    this.autofocus = false,
    this.borderRadius = 8,
    this.showBadge = false,
    this.focusNode,
  });

  final Widget child;
  final VoidCallback? onActivate;
  final bool autofocus;
  final double borderRadius;
  final bool showBadge;
  final FocusNode? focusNode;

  @override
  State<DsFocusable> createState() => _DsFocusableState();
}

class _DsFocusableState extends State<DsFocusable> {
  late final FocusNode _ownNode = FocusNode(debugLabel: 'browser.focus');
  FocusNode get _node => widget.focusNode ?? _ownNode;
  bool _focused = false;

  @override
  void dispose() {
    if (identical(_node, _ownNode)) _ownNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA) {
      widget.onActivate?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: widget.onActivate == null ? null : _onKey,
      onFocusChange: (value) {
        if (mounted) setState(() => _focused = value);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: _focused ? primary : Colors.transparent,
            width: _focused ? 2 : 0,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}
