import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';

const double _ruleLabelFontSize = 13;
const double _ruleFloatingLabelFontSize = 11;

class HikerRuleSection extends StatelessWidget {
  const HikerRuleSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = true,
  });

  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        title: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 0, 4),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        children: [
          DecoratedBox(
            key: ValueKey('hiker-rule-section-$title'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: Style.mdRadius,
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.65),
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: 0.045),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(children: children),
            ),
          ),
        ],
      ),
    );
  }
}

class HikerRuleField extends StatefulWidget {
  const HikerRuleField({
    super.key,
    required this.label,
    required this.fieldName,
    required this.controller,
    this.minLines = 1,
    this.maxLines = 1,
    this.keyboardType,
    this.onCodeTap,
    this.onHashTap,
    this.actionIcon,
    this.actionTooltip,
    this.onActionTap,
    this.errorText,
    this.enabled = true,
    this.code = false,
  });

  final String label;
  final String fieldName;
  final TextEditingController controller;
  final int minLines;
  final int maxLines;
  final TextInputType? keyboardType;
  final VoidCallback? onCodeTap;
  final VoidCallback? onHashTap;
  final IconData? actionIcon;
  final String? actionTooltip;
  final VoidCallback? onActionTap;
  final String? errorText;
  final bool enabled;
  final bool code;

  @override
  State<HikerRuleField> createState() => _HikerRuleFieldState();
}

class _HikerRuleFieldState extends State<HikerRuleField> {
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode()..addListener(_handleVisualChange);
    widget.controller.addListener(_handleVisualChange);
  }

  @override
  void didUpdateWidget(covariant HikerRuleField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleVisualChange);
      widget.controller.addListener(_handleVisualChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleVisualChange);
    _focusNode
      ..removeListener(_handleVisualChange)
      ..dispose();
    super.dispose();
  }

  void _handleVisualChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelText = widget.label.contains('（')
        ? widget.label
        : '${widget.label}（${widget.fieldName}）';
    final floating = _focusNode.hasFocus || widget.controller.text.isNotEmpty;
    final field = TextField(
      key: ValueKey('hiker-rule-field-${widget.fieldName}'),
      controller: widget.controller,
      focusNode: _focusNode,
      enabled: widget.enabled,
      minLines: widget.code ? 1 : widget.minLines,
      maxLines: widget.code ? null : widget.maxLines,
      keyboardType: widget.code
          ? TextInputType.multiline
          : (widget.keyboardType ?? TextInputType.text),
      textInputAction: widget.code
          ? TextInputAction.newline
          : TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      style: TextStyle(
        fontSize: widget.code ? 14 : 16,
        height: widget.code ? 1.35 : null,
      ),
      decoration: InputDecoration(
        isDense: true,
        errorText: widget.errorText,
        labelText: widget.code ? null : labelText,
        floatingLabelBehavior: widget.code
            ? FloatingLabelBehavior.never
            : FloatingLabelBehavior.auto,
        labelStyle: TextStyle(
          fontSize: _ruleLabelFontSize,
          height: 1,
          color: widget.errorText == null
              ? colors.onSurfaceVariant
              : colors.error,
        ),
        floatingLabelStyle: TextStyle(
          fontSize: _ruleFloatingLabelFontSize,
          height: 1,
          fontWeight: FontWeight.w600,
          color: widget.errorText == null ? colors.primary : colors.error,
        ),
        alignLabelWithHint: widget.code,
        contentPadding: EdgeInsets.fromLTRB(
          0,
          widget.code ? 7 : 13,
          0,
          10,
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: widget.code
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: 40,
                            maxHeight: widget.errorText == null ? 44 : 64,
                          ),
                          child: field,
                        ),
                      ),
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOut,
                        left: 0,
                        right: 0,
                        top: floating ? -2 : 17,
                        child: IgnorePointer(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 140),
                            curve: Curves.easeOut,
                            style: TextStyle(
                              fontSize: floating
                                  ? _ruleFloatingLabelFontSize
                                  : _ruleLabelFontSize,
                              height: 1,
                              fontWeight: floating
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: widget.errorText == null
                                  ? (floating
                                        ? colors.primary
                                        : colors.onSurfaceVariant)
                                  : colors.error,
                            ),
                            child: Text(
                              labelText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : field,
          ),
          if (widget.onHashTap != null)
            IconButton(
              tooltip: '插入页面标记',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onHashTap,
              icon: const Icon(Icons.tag, size: 21),
            ),
          if (widget.onCodeTap != null)
            IconButton(
              tooltip: '全屏编辑代码',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onCodeTap,
              icon: const Icon(Icons.code, size: 20),
            ),
          if (widget.onActionTap != null && widget.actionIcon != null)
            IconButton(
              tooltip: widget.actionTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: widget.onActionTap,
              icon: Icon(widget.actionIcon, size: 21),
            ),
        ],
      ),
    );
  }
}

class HikerRuleDropdownField extends StatelessWidget {
  const HikerRuleDropdownField({
    super.key,
    required this.label,
    required this.fieldName,
    required this.value,
    required this.items,
    required this.onChanged,
    this.errorText,
  });

  final String label;
  final String fieldName;
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelText = label.contains('（') ? label : '$label（$fieldName）';
    final normalizedItems = [
      if (value.isNotEmpty && !items.any((item) => item.value == value))
        DropdownMenuItem(value: value, child: Text(value)),
      ...items,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 3),
      child: DropdownButtonFormField<String>(
        key: ValueKey('hiker-rule-field-$fieldName'),
        initialValue: value.isEmpty ? null : value,
        isExpanded: true,
        items: normalizedItems,
        onChanged: onChanged,
        decoration: InputDecoration(
          isDense: true,
          errorText: errorText,
          labelText: labelText,
          floatingLabelBehavior: FloatingLabelBehavior.auto,
          labelStyle: TextStyle(
            fontSize: _ruleLabelFontSize,
            height: 1,
            color: errorText == null ? colors.onSurfaceVariant : colors.error,
          ),
          floatingLabelStyle: TextStyle(
            fontSize: _ruleFloatingLabelFontSize,
            height: 1,
            fontWeight: FontWeight.w600,
            color: errorText == null ? colors.primary : colors.error,
          ),
          contentPadding: const EdgeInsets.fromLTRB(0, 13, 0, 10),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colors.outlineVariant),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colors.primary, width: 1.5),
          ),
        ),
      ),
    );
  }
}

class HikerRulePickerField extends StatelessWidget {
  const HikerRulePickerField({
    super.key,
    required this.label,
    required this.fieldName,
    required this.value,
    required this.onTap,
    this.errorText,
    this.placeholder = '请选择',
  });

  final String label;
  final String fieldName;
  final String value;
  final VoidCallback onTap;
  final String? errorText;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelText = label.contains('（') ? label : '$label（$fieldName）';
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 3),
      child: InkWell(
        key: ValueKey('hiker-rule-picker-$fieldName'),
        onTap: onTap,
        child: InputDecorator(
          isEmpty: value.isEmpty,
          decoration: InputDecoration(
            isDense: true,
            errorText: errorText,
            labelText: labelText,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(
              fontSize: _ruleLabelFontSize,
              height: 1,
              color: errorText == null ? colors.onSurfaceVariant : colors.error,
            ),
            floatingLabelStyle: TextStyle(
              fontSize: _ruleFloatingLabelFontSize,
              height: 1,
              fontWeight: FontWeight.w600,
              color: errorText == null ? colors.primary : colors.error,
            ),
            contentPadding: const EdgeInsets.fromLTRB(0, 13, 0, 10),
            suffixIcon: const Icon(Icons.expand_more_rounded, size: 22),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: colors.outlineVariant),
            ),
          ),
          child: Text(
            value.isEmpty ? placeholder : value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              color: value.isEmpty ? colors.onSurfaceVariant : colors.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class HikerRuleBottomBar extends StatelessWidget {
  const HikerRuleBottomBar({
    super.key,
    required this.onJump,
    required this.onPages,
    required this.onUpdate,
    required this.onTemplates,
    required this.onAssistant,
    required this.updateLabel,
  });

  final VoidCallback onJump;
  final VoidCallback onPages;
  final VoidCallback onUpdate;
  final VoidCallback onTemplates;
  final VoidCallback onAssistant;
  final String updateLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              _item(context, Icons.location_on_outlined, '跳转', onJump),
              _item(context, Icons.layers_outlined, '子页面', onPages),
              _item(context, Icons.save_outlined, updateLabel, onUpdate),
              _item(
                context,
                Icons.dashboard_customize_outlined,
                '模板',
                onTemplates,
              ),
              _item(context, Icons.terminal_outlined, '助手', onAssistant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 23),
            const SizedBox(height: 3),
            Text(label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
