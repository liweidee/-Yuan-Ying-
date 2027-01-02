import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';

class HikerHomeThemeModeTabs extends StatelessWidget {
  const HikerHomeThemeModeTabs({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final bool settings;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 46,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: Style.mdRadius,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _ThemeModeTab(
              label: '页面内容',
              icon: Icons.view_agenda_outlined,
              selected: !settings,
              onTap: () => onChanged(false),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: _ThemeModeTab(
              label: '主题设置',
              icon: Icons.tune_rounded,
              selected: settings,
              onTap: () => onChanged(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeModeTab extends StatelessWidget {
  const _ThemeModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: 0.72)
            : Colors.transparent,
        borderRadius: Style.mdRadius,
        elevation: 0,
        child: InkWell(
          borderRadius: Style.mdRadius,
          onTap: onTap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HikerThemeEditorBottomBar extends StatelessWidget {
  const HikerThemeEditorBottomBar({super.key, required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('hiker-theme-editor-bottom-bar'),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: FilledButton.tonalIcon(
              key: const ValueKey('hiker-theme-add-element'),
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('添加页面元素'),
            ),
          ),
        ),
      ),
    );
  }
}

class HikerHomeThemeSettingsCard extends StatelessWidget {
  const HikerHomeThemeSettingsCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: Style.mdRadius,
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 11, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: Style.mdRadius,
                    ),
                    child: Icon(
                      icon,
                      size: 17,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class HikerHomeThemeEmptyModules extends StatelessWidget {
  const HikerHomeThemeEmptyModules({super.key, required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: Style.mdRadius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: Column(
            children: [
              Icon(
                Icons.add_box_outlined,
                size: 34,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 9),
              const Text(
                '还没有页面元素',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '点击下方「添加页面元素」开始编排',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HikerHomeThemeNameDialog extends StatefulWidget {
  const HikerHomeThemeNameDialog({
    super.key,
    required this.initialValue,
    required this.validator,
  });

  final String initialValue;
  final String? Function(String value) validator;

  @override
  State<HikerHomeThemeNameDialog> createState() =>
      _HikerHomeThemeNameDialogState();
}

class _HikerHomeThemeNameDialogState extends State<HikerHomeThemeNameDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      title: const Text('重命名主题'),
      content: TextField(
        key: const ValueKey('hiker-theme-editor-name-input'),
        controller: _controller,
        autofocus: true,
        maxLength: 25,
        decoration: InputDecoration(
          labelText: '主题名称',
          hintText: '25 个字符以内',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final value = _controller.text.trim();
            final error = widget.validator(value);
            if (error != null) {
              setState(() => _error = error);
              return;
            }
            Navigator.pop(context, value);
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}
