import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_trash_entry.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_trash_service.dart';

class ManualSourceTrashPage extends StatefulWidget {
  const ManualSourceTrashPage({super.key});

  @override
  State<ManualSourceTrashPage> createState() => _ManualSourceTrashPageState();
}

class _ManualSourceTrashPageState extends State<ManualSourceTrashPage> {
  late final ManualSourceController _ctrl;
  late final ManualSourceType? _typeFilter;

  @override
  void initState() {
    super.initState();
    _ctrl = Get.find<ManualSourceController>();
    final arguments = Get.arguments;
    _typeFilter = arguments is ManualSourceType ? arguments : null;
    _ctrl.loadTrash(type: _typeFilter);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Obx(() {
      final entries = _ctrl.trashEntries;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _typeFilter == ManualSourceType.py ? 'PY 源回收站' : '手动源回收站',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          actions: [
            if (entries.isNotEmpty)
              IconButton(
                tooltip: '清空回收站',
                onPressed: _confirmEmpty,
                icon: Icon(
                  Icons.delete_sweep_outlined,
                  color: colorScheme.error,
                ),
              ),
          ],
        ),
        body: _ctrl.trashLoading.value && entries.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : entries.isEmpty
            ? _buildEmpty(colorScheme)
            : _buildList(colorScheme, entries),
      );
    });
  }

  Widget _buildEmpty(ColorScheme colorScheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.delete_outline,
              size: 64,
              color: colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              _typeFilter == ManualSourceType.py ? 'PY 源回收站是空的' : '回收站是空的',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _typeFilter == ManualSourceType.py
                  ? '删除的 PY 源会出现在这里，可恢复或彻底删除。'
                  : '删除的手动源会出现在这里，可恢复或彻底删除。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(
    ColorScheme colorScheme,
    List<ManualSourceTrashEntry> entries,
  ) {
    return ListView.separated(
      padding: const EdgeInsets.all(Style.safeSpace),
      itemCount: entries.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: Style.cardSpace),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: Style.mdRadius,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '手动源与本地文件会保留 ${ManualSourceTrashService.retention.inDays} 天，'
                    '超期后自动清理。彻底删除不可恢复。',
                    style: TextStyle(fontSize: 11, color: colorScheme.outline),
                  ),
                ),
              ],
            ),
          );
        }
        return _buildEntryCard(colorScheme, entries[index - 1]);
      },
    );
  }

  Widget _buildEntryCard(
    ColorScheme colorScheme,
    ManualSourceTrashEntry entry,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: Style.mdRadius,
        border: Border.all(
          color: colorScheme.outline.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.2),
              borderRadius: Style.mdRadius,
            ),
            child: Icon(_iconFor(entry.type), color: colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_formatDeletedAt(entry.deletedAt)} 删除'
                  ' · ${entry.online ? '在线源' : '本地源'}'
                  '${entry.fileCount > 0 ? ' · ${entry.fileCount} 个文件' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.outline,
                  ),
                ),
                if (entry.path.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: colorScheme.outline,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => _ctrl.restoreTrashEntry(entry),
            child: const Text('恢复'),
          ),
          IconButton(
            tooltip: '彻底删除',
            onPressed: () => _confirmPurge(entry),
            icon: Icon(Icons.delete_forever, color: colorScheme.error),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmPurge(ManualSourceTrashEntry entry) async {
    final confirmed = await _confirm(
      title: '彻底删除',
      content: entry.hasLocalFiles
          ? '彻底删除「${entry.name}」？回收站中的 ${entry.fileCount} 个本地文件'
                '也会被永久删除，无法恢复。'
          : '彻底删除「${entry.name}」？该操作无法恢复。',
      confirmText: '彻底删除',
    );
    if (confirmed) await _ctrl.purgeTrashEntry(entry);
  }

  Future<void> _confirmEmpty() async {
    final count = _ctrl.trashEntries.length;
    final confirmed = await _confirm(
      title: '清空回收站',
      content: '清空回收站中的 $count 个手动源？本地文件也会被永久删除，无法恢复。',
      confirmText: '清空',
    );
    if (confirmed) await _ctrl.emptyTrash();
  }

  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmText,
  }) async {
    final colorScheme = Theme.of(context).colorScheme;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            child: Text(confirmText),
          ),
        ],
      ),
    );
    return result == true;
  }

  String _formatDeletedAt(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }

  IconData _iconFor(ManualSourceType type) {
    switch (type) {
      case ManualSourceType.py:
        return Icons.code;
      case ManualSourceType.dr2:
      case ManualSourceType.dr3:
        return Icons.javascript;
      case ManualSourceType.js:
        return Icons.extension;
      case ManualSourceType.html:
        return Icons.language;
      case ManualSourceType.xbpq:
      case ManualSourceType.xyq:
        return Icons.code;
      case ManualSourceType.t4:
        return Icons.cloud;
    }
  }
}
