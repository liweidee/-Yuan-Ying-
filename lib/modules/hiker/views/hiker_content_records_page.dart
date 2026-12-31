import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_icon.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_style_tokens.dart';

enum HikerContentRecordsMode { collection, history }

class HikerContentRecordsPage extends StatefulWidget {
  const HikerContentRecordsPage({
    super.key,
    required this.mode,
    this.ruleTitle,
    this.group,
    this.store,
    this.runtimeFactory,
  });

  final HikerContentRecordsMode mode;
  final String? ruleTitle;
  final String? group;
  final HikerContentActivityStore? store;
  final HikerRuntimeService Function()? runtimeFactory;

  @override
  State<HikerContentRecordsPage> createState() =>
      _HikerContentRecordsPageState();
}

class _HikerContentRecordsPageState extends State<HikerContentRecordsPage> {
  final searchController = TextEditingController();
  final selectedKeys = <String>{};
  bool selectionMode = false;

  HikerContentActivityStore get store =>
      widget.store ?? Get.find<HikerContentActivityStore>();

  bool get isCollection => widget.mode == HikerContentRecordsMode.collection;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return HikerInteractionTheme(
      child: Scaffold(
        appBar: AppBar(
          leading: selectionMode
              ? IconButton(
                  tooltip: '退出选择',
                  onPressed: _exitSelection,
                  icon: const Icon(Icons.close),
                )
              : null,
          title: Text(
            selectionMode
                ? '已选 ${selectedKeys.length} 项'
                : isCollection
                ? '内容收藏'
                : '内容历史',
          ),
          actions: [
            if (selectionMode)
              IconButton(
                tooltip: '删除所选',
                onPressed: selectedKeys.isEmpty ? null : _deleteSelected,
                icon: const Icon(Icons.delete_outline),
              )
            else ...[
              IconButton(
                tooltip: '批量选择',
                onPressed: _enterSelection,
                icon: const Icon(Icons.checklist),
              ),
              IconButton(
                tooltip: isCollection ? '清空收藏' : '清空历史',
                onPressed: _clearAll,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ],
        ),
        body: ValueListenableBuilder<int>(
          valueListenable: store.revision,
          builder: (context, _, _) {
            final records = isCollection
                ? store.queryCollections(
                    ruleTitle: widget.ruleTitle,
                    group: widget.group,
                    query: searchController.text,
                  )
                : store.queryHistory(
                    ruleTitle: widget.ruleTitle,
                    group: widget.group,
                    query: searchController.text,
                  );
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: ClearableTextField(
                    controller: searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: isCollection ? '搜索收藏内容或小程序' : '搜索历史内容或小程序',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      filled: true,
                      fillColor: colors.surfaceContainerHighest.withValues(
                        alpha: 0.42,
                      ),
                      isDense: true,
                      border: const OutlineInputBorder(
                        borderRadius: Style.mdRadius,
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if ((widget.ruleTitle ?? '').trim().isNotEmpty ||
                    (widget.group ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Chip(
                        avatar: const Icon(Icons.filter_alt_outlined, size: 16),
                        label: Text(
                          [
                            if ((widget.ruleTitle ?? '').trim().isNotEmpty)
                              widget.ruleTitle!.trim(),
                            if ((widget.group ?? '').trim().isNotEmpty)
                              widget.group!.trim(),
                          ].join(' · '),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: records.isEmpty
                      ? Center(
                          child: Text(
                            searchController.text.trim().isEmpty
                                ? (isCollection ? '还没有收藏内容' : '还没有内容历史')
                                : '没有匹配的记录',
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            12,
                            0,
                            12,
                            MainBottomBarInsets.standaloneContentPadding(
                              context,
                            ),
                          ),
                          itemCount: records.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final record = records[index];
                            final selected = selectedKeys.contains(
                              record.storageKey,
                            );
                            return _RecordTile(
                              record: record,
                              ruleIcon:
                                  (Get.isRegistered<HikerRuleStore>()
                                      ? Get.find<HikerRuleStore>()
                                            .rule(record.ruleTitle)
                                            ?.icon
                                      : null) ??
                                  record.ruleIcon,
                              selected: selected,
                              selectionMode: selectionMode,
                              onTap: () {
                                if (selectionMode) {
                                  _toggle(record);
                                } else {
                                  _open(record);
                                }
                              },
                              onLongPress: () {
                                if (!selectionMode) _enterSelection();
                                _toggle(record);
                              },
                              onRemove: () => _remove(record),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _enterSelection() {
    setState(() => selectionMode = true);
  }

  void _exitSelection() {
    setState(() {
      selectionMode = false;
      selectedKeys.clear();
    });
  }

  void _toggle(HikerContentRecord record) {
    setState(() {
      if (!selectedKeys.add(record.storageKey)) {
        selectedKeys.remove(record.storageKey);
      }
    });
  }

  Future<void> _open(HikerContentRecord record) async {
    final snapshot = record.ruleSnapshot.isNotEmpty
        ? HikerRule.tryParse(record.ruleSnapshot)
        : null;
    final current = Get.find<HikerRuleStore>().rule(record.ruleTitle);
    final rule = current ?? snapshot;
    if (rule == null) {
      SmartDialog.showToast('所属小程序已删除，且没有可恢复的规则快照');
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HikerContentPage(
          rule: rule,
          runtime: widget.runtimeFactory?.call(),
          initialContentRecord: record,
        ),
      ),
    );
  }

  Future<void> _remove(HikerContentRecord record) async {
    if (isCollection) {
      await store.removeCollection(record.storageKey);
    } else {
      await store.removeHistory(record.storageKey);
    }
    selectedKeys.remove(record.storageKey);
  }

  Future<void> _deleteSelected() async {
    final keys = Set<String>.of(selectedKeys);
    for (final key in keys) {
      if (isCollection) {
        await store.removeCollection(key);
      } else {
        await store.removeHistory(key);
      }
    }
    if (mounted) _exitSelection();
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: Text(isCollection ? '清空内容收藏' : '清空内容历史'),
        content: Text(
          isCollection ? '只清空小程序内容收藏，不影响规则级收藏。' : '只清空小程序内容历史，不影响规则和内容收藏。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (isCollection) {
      await store.clearCollections(ruleTitle: widget.ruleTitle);
    } else {
      await store.clearHistory(ruleTitle: widget.ruleTitle);
    }
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.record,
    required this.ruleIcon,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onRemove,
  });

  final HikerContentRecord record;
  final String ruleIcon;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final time = record.lastViewedAt ?? record.updatedAt;
    final timeText = _formatRecordTime(time);
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.5)
          : colors.surfaceContainerLow,
      borderRadius: Style.mdRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            selectionMode ? 4 : 10,
            10,
            6,
            10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectionMode)
                Checkbox(
                  value: selected,
                  onChanged: (_) => onTap(),
                ),
              _RecordCover(record: record, ruleIcon: ruleIcon),
              const SizedBox(width: 10),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 110),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    hikerPlainText(record.displayTitle),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize:
                                          HikerStyleTokens.textOneFontSize,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                              ),
                              if (!selectionMode)
                                SizedBox(
                                  width: 30,
                                  height: 30,
                                  child: IconButton(
                                    tooltip: '移除记录',
                                    onPressed: onRemove,
                                    padding: EdgeInsets.zero,
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Row(
                            children: [
                              HikerRuleIcon(icon: ruleIcon, size: 18),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  record.displayRuleTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (record.displayGroup.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                _RecordTag(
                                  label: record.displayGroup,
                                  color: colors.secondaryContainer,
                                  foreground: colors.onSecondaryContainer,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          SizedBox(
                            width: double.infinity,
                            child: Material(
                              color: Colors.transparent,
                              child: Row(
                                children: [
                                  if (record.url.trim().isNotEmpty)
                                    Expanded(
                                      child: InkWell(
                                        key: ValueKey(
                                          'hiker-record-copy-url-${record.storageKey}',
                                        ),
                                        borderRadius: Style.mdRadius,
                                        onTap: () => _copyLink(context, record),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 2,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.link_rounded,
                                                size: 13,
                                                color: colors.onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: SingleChildScrollView(
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  child: Text(
                                                    record.url.replaceAll(
                                                      '&amp;',
                                                      '&',
                                                    ),
                                                    key: ValueKey(
                                                      'hiker-record-url-${record.storageKey}',
                                                    ),
                                                    maxLines: 1,
                                                    style: TextStyle(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                      fontSize: 11.5,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                Icons.copy_rounded,
                                                size: 12,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Row(
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 13,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              timeText,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyLink(
    BuildContext context,
    HikerContentRecord record,
  ) async {
    await Clipboard.setData(ClipboardData(text: record.url));
    if (!context.mounted) return;
    SmartDialog.showToast('已复制完整链接');
  }

  String _formatRecordTime(DateTime time) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(time.year, time.month, time.day);
    final timeOfDay =
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
    final dayDifference = today.difference(date).inDays;
    if (dayDifference == 0) return '今天 $timeOfDay';
    if (dayDifference == 1) return '昨天 $timeOfDay';
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')} $timeOfDay';
  }
}

class _RecordCover extends StatelessWidget {
  const _RecordCover({required this.record, required this.ruleIcon});

  final HikerContentRecord record;
  final String ruleIcon;

  @override
  Widget build(BuildContext context) {
    var coverValue = record.displayCoverUrl;
    final coverUri = Uri.tryParse(coverValue);
    if (coverUri != null &&
        !coverUri.hasScheme &&
        coverValue.isNotEmpty &&
        record.ruleBaseUrl.trim().isNotEmpty) {
      final base = Uri.tryParse(record.ruleBaseUrl.trim());
      if (base != null && base.hasScheme) {
        coverValue = base.resolve(coverValue).toString();
      }
    }
    final spec = HikerImageSpec.parse(
      coverValue,
      fallbackReferer: record.ruleBaseUrl,
    );
    var url = spec.url.trim();
    if (url.startsWith('//')) url = 'https:$url';
    final hasRemoteImage =
        url.startsWith('http://') || url.startsWith('https://');
    return SizedBox(
      key: ValueKey('hiker-record-cover-${record.storageKey}'),
      width: 80,
      height: 110,
      child: ClipRRect(
        borderRadius: Style.mdRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: HikerStyleTokens.imagePlaceholderFor(context),
              child: Center(
                child: hasRemoteImage
                    ? const SizedBox.shrink()
                    : Icon(
                        Icons.broken_image_outlined,
                        size: 30,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                      ),
              ),
            ),
            if (hasRemoteImage)
              HikerNetworkImage(
                url: url,
                headers: spec.headers,
                width: 80,
                height: 110,
                fit: BoxFit.cover,
              ),
            Positioned(
              left: 6,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Text(
                    record.kind.hikerType,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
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

class _RecordTag extends StatelessWidget {
  const _RecordTag({
    required this.label,
    required this.color,
    required this.foreground,
  });

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 84),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
