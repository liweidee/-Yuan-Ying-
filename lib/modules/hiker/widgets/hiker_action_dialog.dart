import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';

Future<String?> showHikerInputDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String hint = '',
  String confirmText = '确定',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => HikerInteractionTheme(
      child: _HikerInputDialog(
        title: title,
        initialValue: initialValue,
        hint: hint,
        confirmText: confirmText,
      ),
    ),
  );
}

Future<String?> showHikerSelectDialog(
  BuildContext context, {
  required String title,
  required List<String> options,
  int initialIndex = 0,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => HikerInteractionTheme(
      child: _HikerSelectDialog(
        title: title,
        options: options,
        initialIndex: initialIndex,
      ),
    ),
  );
}

Future<bool> showHikerConfirmDialog(
  BuildContext context, {
  required String title,
  required String content,
  String confirmText = '确定',
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => HikerInteractionTheme(
          child: AlertDialog(
            constraints: Style.dialogMaxWidthConstraints,
            title: HikerStyledText(
              title.isEmpty ? '提示' : title,
              allowCssStyles: true,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            content: content.trim().isEmpty
                ? null
                : SingleChildScrollView(
                    child: HikerStyledText(content, allowCssStyles: true),
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(confirmText),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

class _HikerInputDialog extends StatefulWidget {
  const _HikerInputDialog({
    required this.title,
    required this.initialValue,
    required this.hint,
    required this.confirmText,
  });

  final String title;
  final String initialValue;
  final String hint;
  final String confirmText;

  @override
  State<_HikerInputDialog> createState() => _HikerInputDialogState();
}

class _HikerInputDialogState extends State<_HikerInputDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: HikerStyledText(
        widget.title,
        allowCssStyles: true,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      content: ClearableTextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.hint.isEmpty ? '请输入' : widget.hint,
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}

class _HikerSelectDialog extends StatefulWidget {
  const _HikerSelectDialog({
    required this.title,
    required this.options,
    required this.initialIndex,
  });

  final String title;
  final List<String> options;
  final int initialIndex;

  @override
  State<_HikerSelectDialog> createState() => _HikerSelectDialogState();
}

class _HikerSelectDialogState extends State<_HikerSelectDialog> {
  late int selectedIndex = widget.initialIndex
      .clamp(
        0,
        widget.options.isEmpty ? 0 : widget.options.length - 1,
      )
      .toInt();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: HikerStyledText(
        widget.title,
        allowCssStyles: true,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: SingleChildScrollView(
          child: RadioGroup<int>(
            groupValue: selectedIndex,
            onChanged: (value) {
              if (value != null) {
                setState(() => selectedIndex = value);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < widget.options.length; index++)
                  RadioListTile<int>(
                    value: index,
                    dense: true,
                    title: HikerStyledText(
                      widget.options[index],
                      allowCssStyles: true,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: widget.options.isEmpty
              ? null
              : () => Navigator.pop(context, widget.options[selectedIndex]),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
