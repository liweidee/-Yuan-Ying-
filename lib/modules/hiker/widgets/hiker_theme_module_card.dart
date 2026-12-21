import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_preview.dart';

class HikerThemeModuleCard extends StatelessWidget {
  const HikerThemeModuleCard({
    super.key,
    required this.index,
    required this.module,
    required this.onEdit,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onMove,
    required this.onDelete,
    this.onChildTap,
    this.onAddChild,
    this.onManageChildren,
  });

  final int index;
  final HikerHomeModule module;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onMove;
  final VoidCallback onDelete;
  final ValueChanged<int>? onChildTap;
  final VoidCallback? onAddChild;
  final VoidCallback? onManageChildren;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = _moduleTone(context, module);
    final group = HikerHomeTheme.isGroup(module);
    final border = colors.outlineVariant.withValues(alpha: 0.55);

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: Style.mdRadius,
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 7, 4, 7),
            child: Row(
              children: [
                ReorderableDelayedDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: '长按拖动排序',
                    child: SizedBox(
                      width: 29,
                      height: 42,
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: 19,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 37,
                  height: 37,
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: Style.mdRadius,
                  ),
                  child: Icon(
                    hikerThemeModuleIcon(module),
                    size: 19,
                    color: foreground,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: Style.mdRadius,
                    onTap: onEdit,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            module.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: module.status
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                              decoration: module.status
                                  ? null
                                  : TextDecoration.lineThrough,
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            hikerThemeModuleSummary(module),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 10.5,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                SizedBox(
                  width: 43,
                  height: 32,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Switch.adaptive(
                      value: module.status,
                      onChanged: onToggle,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '元素操作',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                    size: 20,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case 'edit':
                        onEdit();
                      case 'up':
                        onMoveUp?.call();
                      case 'down':
                        onMoveDown?.call();
                      case 'move':
                        onMove();
                      case 'toggle':
                        onToggle(!module.status);
                      case 'delete':
                        onDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    _menuItem('edit', Icons.edit_outlined, '修改'),
                    _menuItem(
                      'up',
                      Icons.arrow_upward_rounded,
                      '上移',
                      enabled: onMoveUp != null,
                    ),
                    _menuItem(
                      'down',
                      Icons.arrow_downward_rounded,
                      '下移',
                      enabled: onMoveDown != null,
                    ),
                    _menuItem('move', Icons.drive_file_move_outline, '移动到…'),
                    _menuItem(
                      'toggle',
                      module.status
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      module.status ? '关闭' : '开启',
                    ),
                    _menuItem('delete', Icons.delete_outline, '删除'),
                  ],
                ),
              ],
            ),
          ),
          if (group && (module.children.isNotEmpty || onAddChild != null))
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.34),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (onAddChild != null || onManageChildren != null)
                        Row(
                          children: [
                            if (onAddChild != null)
                              Tooltip(
                                message: '在组内添加元素',
                                child: _PlainChip(
                                  icon: Icons.add_rounded,
                                  label: '添加',
                                  onTap: onAddChild!,
                                ),
                              ),
                            if (onAddChild != null &&
                                module.children.isNotEmpty &&
                                onManageChildren != null)
                              const SizedBox(width: 6),
                            if (module.children.isNotEmpty &&
                                onManageChildren != null)
                              Tooltip(
                                message: '管理组内元素',
                                child: _PlainChip(
                                  icon: Icons.tune_rounded,
                                  label: '管理',
                                  onTap: onManageChildren!,
                                ),
                              ),
                          ],
                        ),
                      if (module.children.isNotEmpty &&
                          (onAddChild != null || onManageChildren != null))
                        const SizedBox(height: 8),
                      if (module.children.isNotEmpty)
                        SizedBox(
                          height: 30,
                          child: ListView.separated(
                            key: ValueKey('hiker-theme-group-scroll-$index'),
                            scrollDirection: Axis.horizontal,
                            physics: const ClampingScrollPhysics(),
                            itemCount: module.children.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (context, childIndex) {
                              return _ChildChip(
                                key: ValueKey(
                                  'hiker-theme-group-child-$index-$childIndex',
                                ),
                                module: module.children[childIndex],
                                onTap: onChildTap == null
                                    ? null
                                    : () => onChildTap!(childIndex),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool enabled = true,
  }) {
    return PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Text(label),
        ],
      ),
    );
  }

  static (Color, Color) _moduleTone(
    BuildContext context,
    HikerHomeModule module,
  ) {
    final colors = Theme.of(context).colorScheme;
    if (module.pattern == 3) {
      return (colors.tertiaryContainer, colors.onTertiaryContainer);
    }
    if (module.pattern == 1) {
      return (colors.secondaryContainer, colors.onSecondaryContainer);
    }
    if (module.pattern == 2) {
      return (colors.surfaceContainerHighest, colors.onSurfaceVariant);
    }
    final category = hikerThemeModuleCategory(module);
    if (category == '搜索') {
      return (colors.secondaryContainer, colors.onSecondaryContainer);
    }
    if (category == '海报') {
      return (colors.primaryContainer, colors.onPrimaryContainer);
    }
    return (colors.surfaceContainerHighest, colors.onSurfaceVariant);
  }
}

class _ChildChip extends StatelessWidget {
  const _ChildChip({super.key, required this.module, required this.onTap});

  final HikerHomeModule module;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hikerThemeModuleIcon(module),
                size: 13,
                color: module.status ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 78),
                child: Text(
                  module.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: module.status
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                    fontSize: 10.5,
                    height: 1.2,
                    decoration: module.status
                        ? null
                        : TextDecoration.lineThrough,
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

class _PlainChip extends StatelessWidget {
  const _PlainChip({this.icon, required this.label, required this.onTap});

  final IconData? icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.55),
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: colors.onPrimaryContainer),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                style: TextStyle(
                  color: colors.onPrimaryContainer,
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String hikerThemeModuleCategory(HikerHomeModule module) {
  final type = module.type.toLowerCase();
  if (module.pattern == 3) return '书签组';
  if (module.pattern == 2) return '动态代码';
  if (module.pattern == 1) return '快捷语法';
  if (type.contains('search') || module.url.trim() == 'hiker://search') {
    return '搜索';
  }
  if (type.contains('card_pic') ||
      type.contains('pic_') ||
      type.contains('img')) {
    return '海报';
  }
  return '书签';
}

String hikerThemeModuleSummary(HikerHomeModule module) {
  final category = hikerThemeModuleCategory(module);
  if (module.pattern == 3) {
    return '$category · ${module.children.length} 项';
  }
  if (module.pattern == 2) {
    final code = module.code.replaceAll('\n', ' ').trim();
    return code.isEmpty ? category : '$category · $code';
  }
  if (module.pattern == 1) {
    final syntax = module.url.replaceAll('\n', ' ').trim();
    return syntax.isEmpty ? category : '$category · $syntax';
  }
  final detail = module.type.trim().isNotEmpty
      ? module.type.trim()
      : module.url.trim();
  return detail.isEmpty ? category : '$category · $detail';
}
