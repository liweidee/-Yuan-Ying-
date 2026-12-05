import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/modules/floating_log/widgets/floating_log_auto_follow_list.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';
import 'package:yuanying/services/runtime_log/runtime_log_entry.dart';

class RuntimeLogPanel extends StatelessWidget {
  const RuntimeLogPanel({
    super.key,
    required this.controller,
    required this.entries,
  });

  final FloatingLogWindowController controller;
  final List<RuntimeLogEntry> entries;

  Color _levelColor(BuildContext context, RuntimeLogLevel level) {
    final scheme = Theme.of(context).colorScheme;
    return switch (level) {
      RuntimeLogLevel.verbose || RuntimeLogLevel.debug => scheme.outline,
      RuntimeLogLevel.info => scheme.primary,
      RuntimeLogLevel.warn => scheme.tertiary,
      RuntimeLogLevel.error => scheme.error,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final all = RuntimeLogBuffer.instance.snapshot();
        final sources = all.map((entry) => entry.source).toSet().toList()
          ..sort();
        return Column(
          children: [
            _FilterBar(controller: controller, sources: sources),
            Expanded(
              child: FloatingLogAutoFollowList(
                itemCount: entries.length,
                following: controller.following,
                onFollowingChanged: controller.setFollowing,
                empty: const Center(
                  child: Text(
                    '暂无实时日志',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                itemBuilder: (context, index) => _RuntimeRow(
                  entry: entries[index],
                  fontSize:
                      FloatingLogWindowController.fontSizes[controller.fontIdx],
                  expanded: controller.expandedRuntimeRows.contains(
                    entries[index].seq,
                  ),
                  multiLine: controller.mode == FloatingLogMode.simple,
                  levelColor: _levelColor(context, entries[index].level),
                  onToggle: () =>
                      controller.toggleRuntimeExpanded(entries[index].seq),
                  onCopy: () => _copy(context, entries[index]),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _copy(BuildContext context, RuntimeLogEntry entry) {
    unawaited(Clipboard.setData(ClipboardData(text: entry.oneLine())));
    controller.showStatus('已复制日志');
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.controller, required this.sources});

  final FloatingLogWindowController controller;
  final List<String> sources;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        children: [
          for (final level in RuntimeLogLevel.values)
            _chip(
              context,
              label: level.label,
              selected: controller.levelMask & level.mask != 0,
              onTap: () => controller.toggleLevel(level),
              selectedColor: level == RuntimeLogLevel.warn
                  ? scheme.tertiary
                  : level == RuntimeLogLevel.error
                  ? scheme.error
                  : scheme.primary,
              selectedForeground: level == RuntimeLogLevel.warn
                  ? scheme.onTertiary
                  : level == RuntimeLogLevel.error
                  ? scheme.onError
                  : scheme.onPrimary,
            ),
          const SizedBox(width: 6),
          _chip(
            context,
            label: '全部来源',
            selected: controller.runtimeSource == null,
            onTap: () => controller.setRuntimeSource(null),
            selectedColor: scheme.primary,
            selectedForeground: scheme.onPrimary,
          ),
          for (final source in sources)
            _chip(
              context,
              label: source,
              selected: controller.runtimeSource == source,
              onTap: () => controller.setRuntimeSource(
                controller.runtimeSource == source ? null : source,
              ),
              selectedColor: scheme.primary,
              selectedForeground: scheme.onPrimary,
            ),
          if (controller.traceFilter != null)
            _chip(
              context,
              label: '跟踪中 ×',
              selected: true,
              onTap: () => controller.setTraceFilter(null),
              selectedColor: scheme.secondary,
              selectedForeground: scheme.onSecondary,
            ),
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required Color selectedColor,
    required Color selectedForeground,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 24),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? selectedColor : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? selectedColor : scheme.outlineVariant,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: selected ? selectedForeground : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _RuntimeRow extends StatelessWidget {
  const _RuntimeRow({
    required this.entry,
    required this.fontSize,
    required this.expanded,
    required this.multiLine,
    required this.levelColor,
    required this.onToggle,
    required this.onCopy,
  });

  final RuntimeLogEntry entry;
  final double fontSize;
  final bool expanded;
  final bool multiLine;
  final Color levelColor;
  final VoidCallback onToggle;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = Row(
      children: [
        Text(
          RuntimeLogEntry.formatTimestamp(entry.timestamp),
          style: TextStyle(
            fontSize: fontSize - 1,
            color: scheme.outline,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 5),
        Text(
          entry.level.label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: levelColor,
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            entry.source,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fontSize - 1, color: scheme.outline),
          ),
        ),
        if (entry.traceId != null) ...[
          const SizedBox(width: 4),
          Text(
            entry.traceId!,
            style: TextStyle(fontSize: fontSize - 2, color: scheme.tertiary),
          ),
        ],
      ],
    );
    return GestureDetector(
      key: ValueKey('runtime.log.${entry.seq}'),
      onTap: onToggle,
      onLongPress: onCopy,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              width:
                  entry.level == RuntimeLogLevel.warn ||
                      entry.level == RuntimeLogLevel.error
                  ? 3
                  : 0,
              color: levelColor,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (multiLine) ...[
              meta,
              const SizedBox(height: 2),
              Text(
                entry.message,
                maxLines: expanded ? null : 4,
                overflow: expanded ? TextOverflow.clip : TextOverflow.ellipsis,
                style: TextStyle(fontSize: fontSize, color: scheme.onSurface),
              ),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    RuntimeLogEntry.formatTimestamp(entry.timestamp),
                    style: TextStyle(
                      fontSize: fontSize - 1,
                      color: scheme.outline,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    entry.level.label,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700,
                      color: levelColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                  SizedBox(
                    width: 64,
                    child: Text(
                      entry.source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize - 1,
                        color: scheme.outline,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      entry.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (entry.detail != null)
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 15,
                      color: scheme.outline,
                    ),
                ],
              ),
            if (expanded)
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 220),
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    [
                      RuntimeLogEntry.clipForUi(entry.message, used: 0),
                      if (entry.detail != null)
                        RuntimeLogEntry.clipForUi(
                          entry.detail!,
                          used: entry.message.length,
                        ),
                    ].join('\n'),
                    style: TextStyle(
                      fontSize: fontSize - 1,
                      fontFamily: 'monospace',
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
