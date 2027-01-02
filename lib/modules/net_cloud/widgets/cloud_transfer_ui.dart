import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:yuanying/modules/net_cloud/upstream/ui/common.dart';

class CloudTransferFilterEntry {
  const CloudTransferFilterEntry(this.label, this.count);

  final String label;
  final int count;
}

class CloudTransferStep {
  const CloudTransferStep(this.label);

  final String label;
}

/// 网盘传输页统一的模式、状态和操作控制栏。
///
/// 下载、上传和跨盘只在这里绘制一套视觉，内部状态仍由各页面自行持有。
class CloudTransferControlBar extends StatelessWidget {
  const CloudTransferControlBar({
    super.key,
    required this.filters,
    required this.selectedFilter,
    required this.onFilterSelected,
    required this.keyPrefix,
    this.mode,
    this.onModeChanged,
    this.trailing,
  });

  final int? mode;
  final ValueChanged<int>? onModeChanged;
  final List<CloudTransferFilterEntry> filters;
  final int selectedFilter;
  final ValueChanged<int>? onFilterSelected;
  final String keyPrefix;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 860;
      final hasMode = mode != null && onModeChanged != null;
      final Widget body;
      if (compact) {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasMode)
              _CloudTransferModeTabs(
                mode: mode!,
                onChanged: onModeChanged!,
                keyPrefix: keyPrefix,
                expanded: true,
              ),
            if (hasMode && filters.isNotEmpty) const SizedBox(height: 10),
            if (filters.isNotEmpty)
              _CloudTransferFilterTabs(
                filters: filters,
                selected: selectedFilter,
                onSelected: onFilterSelected,
                keyPrefix: keyPrefix,
                expanded: true,
              ),
            if (trailing != null && (hasMode || filters.isNotEmpty))
              const SizedBox(height: 8),
            if (trailing != null)
              Align(alignment: Alignment.centerRight, child: trailing),
          ],
        );
      } else {
        body = Row(
          children: [
            if (hasMode)
              _CloudTransferModeTabs(
                mode: mode!,
                onChanged: onModeChanged!,
                keyPrefix: keyPrefix,
              ),
            if (hasMode && filters.isNotEmpty) const SizedBox(width: 12),
            if (hasMode && filters.isNotEmpty)
              Container(
                width: 1,
                height: 34,
                color: border(context).withValues(alpha: .78),
              ),
            if (hasMode && filters.isNotEmpty) const SizedBox(width: 8),
            if (filters.isNotEmpty)
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _CloudTransferFilterTabs(
                    filters: filters,
                    selected: selectedFilter,
                    onSelected: onFilterSelected,
                    keyPrefix: keyPrefix,
                  ),
                ),
              ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              trailing!,
            ],
          ],
        );
      }
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: backgroundSurface(context, color: colors.surface),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: border(context).withValues(alpha: .86),
            ),
          ),
          child: body,
        ),
      );
    },
  );
}

class _CloudTransferModeTabs extends StatelessWidget {
  const _CloudTransferModeTabs({
    required this.mode,
    required this.onChanged,
    required this.keyPrefix,
    this.expanded = false,
  });

  final int mode;
  final ValueChanged<int> onChanged;
  final String keyPrefix;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      _tab(
        context,
        value: 0,
        label: '下载',
        icon: CupertinoIcons.arrow_down,
      ),
      _tab(
        context,
        value: 1,
        label: '上传 / 跨盘',
        icon: CupertinoIcons.arrow_up,
      ),
    ];
    return Container(
      height: 48,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: fill(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: expanded
            ? [
                for (final tab in tabs)
                  Expanded(child: SizedBox(height: 42, child: tab)),
              ]
            : [
                for (final tab in tabs)
                  SizedBox(width: 148, height: 42, child: tab),
              ],
      ),
    );
  }

  Widget _tab(
    BuildContext context, {
    required int value,
    required String label,
    required IconData icon,
  }) {
    final selected = mode == value;
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: ValueKey('$keyPrefix-mode-surface-$value'),
      color: selected
          ? colors.primaryContainer.withValues(alpha: .78)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: selected
              ? colors.primary.withValues(alpha: .32)
              : Colors.transparent,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('$keyPrefix-mode-$value'),
        onTap: () => onChanged(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloudTransferFilterTabs extends StatelessWidget {
  const _CloudTransferFilterTabs({
    required this.filters,
    required this.selected,
    required this.onSelected,
    required this.keyPrefix,
    this.expanded = false,
  });

  final List<CloudTransferFilterEntry> filters;
  final int selected;
  final ValueChanged<int>? onSelected;
  final String keyPrefix;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tabs = <Widget>[];
    for (var index = 0; index < filters.length; index++) {
      final entry = filters[index];
      final active = selected == index;
      final tab = Material(
        color: active
            ? colors.primaryContainer.withValues(alpha: .58)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('$keyPrefix-$index'),
          onTap: onSelected == null ? null : () => onSelected!(index),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: expanded ? 4 : 11),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Text(
                  entry.label,
                  style: TextStyle(
                    fontSize: expanded ? 11 : 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? colors.primary : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    '${entry.count}',
                    style: TextStyle(
                      height: 1,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: active ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      tabs.add(
        expanded
            ? Expanded(child: SizedBox(height: 38, child: tab))
            : SizedBox(height: 38, child: tab),
      );
    }
    return Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      children: tabs,
    );
  }
}

class CloudTransferFileTile extends StatelessWidget {
  const CloudTransferFileTile({
    super.key,
    required this.name,
    this.directory = false,
  });

  final String name;
  final bool directory;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final kind = fileKind(name, directory: directory);
    final color = switch (kind) {
      FileKind.folder => const Color(0xffd58a16),
      FileKind.audio => const Color(0xffd65d93),
      FileKind.image => const Color(0xff8c55d9),
      FileKind.archive => const Color(0xffb98242),
      FileKind.pdf => const Color(0xffe25b56),
      FileKind.video => colors.primary,
      FileKind.text || FileKind.android || FileKind.other => const Color(
        0xff4385db,
      ),
    };
    return Container(
      width: 50,
      height: 50,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: FileGlyph(name, directory: directory, size: 27),
    );
  }
}

class CloudTransferEmptyState extends StatelessWidget {
  const CloudTransferEmptyState({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.steps = const [],
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<CloudTransferStep> steps;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: .74),
                borderRadius: BorderRadius.circular(25),
              ),
              child: Icon(icon, size: 36, color: colors.onPrimaryContainer),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
            if (steps.isNotEmpty) ...[
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 620) {
                    return Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var index = 0; index < steps.length; index++)
                          _stepChip(context, index, steps[index].label),
                      ],
                    );
                  }
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: backgroundSurface(
                        context,
                        color: colors.surface,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: border(context).withValues(alpha: .86),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var index = 0; index < steps.length; index++) ...[
                          if (index > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                '→',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: .55,
                                  ),
                                ),
                              ),
                            ),
                          _stepChip(context, index, steps[index].label),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stepChip(BuildContext context, int index, String label) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 25,
          height: 25,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.primaryContainer.withValues(alpha: .64),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '${index + 1}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: colors.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
