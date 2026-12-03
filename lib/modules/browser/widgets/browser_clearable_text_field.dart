import 'package:flutter/material.dart';

/// Compact text field with an inline clear action used by browser search and
/// page-find surfaces.
class ClearableTextField extends StatefulWidget {
  const ClearableTextField({
    super.key,
    this.controller,
    this.onChanged,
    this.onClear,
    this.onSubmitted,
    this.decoration,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.style,
    this.focusNode,
    this.maxLines = 1,
    this.minLines,
  });

  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final ValueChanged<String>? onSubmitted;
  final InputDecoration? decoration;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextStyle? style;
  final FocusNode? focusNode;
  final int maxLines;
  final int? minLines;

  @override
  State<ClearableTextField> createState() => _ClearableTextFieldState();
}

class _ClearableTextFieldState extends State<ClearableTextField> {
  late final TextEditingController _own = TextEditingController();
  bool _hasText = false;

  TextEditingController get _direction => widget.controller ?? _own;

  @override
  void initState() {
    super.initState();
    _direction.addListener(_onChanged);
    _hasText = _direction.text.isNotEmpty;
  }

  @override
  void dispose() {
    _direction.removeListener(_onChanged);
    if (widget.controller == null) _own.dispose();
    super.dispose();
  }

  void _onChanged() {
    final hasText = _direction.text.isNotEmpty;
    if (_hasText != hasText && mounted) setState(() => _hasText = hasText);
  }

  void _clear() {
    _direction.clear();
    widget.onChanged?.call('');
    widget.onClear?.call();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.decoration ?? const InputDecoration();
    return TextField(
      controller: _direction,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      style: widget.style,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: base.copyWith(
        suffixIcon: _hasText
            ? IconButton(
                onPressed: _clear,
                icon: const Icon(Icons.cancel_rounded, size: 16),
                tooltip: '清除',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              )
            : null,
      ),
    );
  }
}
