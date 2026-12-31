import 'dart:async';

import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_horizontal_reveal.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_icon.dart';

enum HikerHomeSearchMode { single, aggregate }

class HikerHomeSearchRequest {
  const HikerHomeSearchRequest({
    required this.keyword,
    required this.mode,
    required this.rules,
  });

  final String keyword;
  final HikerHomeSearchMode mode;
  final List<HikerRule> rules;
}

/// 首页搜索专用弹窗：默认 65%，可拖动到 40%–85%，保持底部操作区安全可见。
Future<HikerHomeSearchRequest?> showHikerHomeSearchSheet({
  required BuildContext context,
  required List<HikerRule> rules,
  String initialKeyword = '',
  bool autofocus = true,
}) {
  return showHikerDraggableBottomSheet<HikerHomeSearchRequest>(
    context: context,
    initialSize: BottomSheetLayout.draggableInitialFactor,
    minSize: BottomSheetLayout.draggableMinFactor,
    maxSize: BottomSheetLayout.maxHeightFactor,
    // 标题在 44dp 行内垂直居中，渲染文本距内容区顶部约 9.5dp；补 2.5dp
    // 后，手柄底部到标题顶部的实际距离与首页全部分类弹窗的 12dp 一致。
    handleContentGap: 2.5,
    borderRadius: Style.mdRadius,
    builder: (context, scrollController) => HikerHomeSearchSheet(
      rules: rules,
      initialKeyword: initialKeyword,
      autofocus: autofocus,
      scrollController: scrollController,
    ),
  );
}

class HikerHomeSearchSheet extends StatefulWidget {
  const HikerHomeSearchSheet({
    super.key,
    required this.rules,
    this.initialKeyword = '',
    this.autofocus = true,
    this.scrollController,
  });

  final List<HikerRule> rules;
  final String initialKeyword;
  final bool autofocus;
  final ScrollController? scrollController;

  @override
  State<HikerHomeSearchSheet> createState() => _HikerHomeSearchSheetState();
}

class _SearchGroup {
  const _SearchGroup({
    required this.key,
    required this.label,
    required this.rules,
  });

  final String key;
  final String label;
  final List<HikerRule> rules;
}

const String _allGroupTabKey = '\u0000all-search-groups';

class _HikerHomeSearchSheetState extends State<HikerHomeSearchSheet> {
  late final TextEditingController _keyword;
  final ScrollController _groupScrollController = ScrollController();
  final Map<String, GlobalKey> _groupTabKeys = <String, GlobalKey>{};
  final Set<String> _selected = <String>{};
  HikerHomeSearchMode _mode = HikerHomeSearchMode.single;
  String? _selectedGroup;

  List<HikerRule> get _searchable =>
      widget.rules.where((rule) => rule.searchFind.trim().isNotEmpty).toList();

  List<HikerRule> get _selectedRules => _searchable
      .where((rule) => _selected.contains(rule.title))
      .toList(growable: false);

  List<_SearchGroup> _buildGroups(List<HikerRule> searchable) {
    final grouped = <String, List<HikerRule>>{};
    for (final rule in searchable) {
      grouped.putIfAbsent(rule.group.trim(), () => <HikerRule>[]).add(rule);
    }
    return [
      for (final entry in grouped.entries)
        _SearchGroup(
          key: entry.key,
          label: entry.key.isEmpty ? '未分组' : entry.key,
          rules: List<HikerRule>.unmodifiable(entry.value),
        ),
    ];
  }

  List<HikerRule> _rulesInGroup(List<HikerRule> searchable, String? group) {
    if (group == null) return searchable;
    return searchable
        .where((rule) => rule.group.trim() == group)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _keyword = TextEditingController(text: widget.initialKeyword);
    _keyword.selection = TextSelection.collapsed(offset: _keyword.text.length);
    final first = _searchable.firstOrNull;
    if (first != null) _selected.add(first.title);
  }

  @override
  void dispose() {
    _keyword.dispose();
    _groupScrollController.dispose();
    super.dispose();
  }

  GlobalKey _groupTabKey(String key) => _groupTabKeys.putIfAbsent(
    key,
    () => GlobalKey(debugLabel: 'hiker-home-search-group-$key'),
  );

  void _scheduleGroupReveal(String? group) {
    final key = group ?? _allGroupTabKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _groupTabKey(key).currentContext;
      if (targetContext == null) return;
      unawaited(revealHikerHorizontalTarget(targetContext: targetContext));
    });
  }

  void _selectGroup(String? group) {
    if (_selectedGroup != group) {
      setState(() {
        _selectedGroup = group;
        if (_mode == HikerHomeSearchMode.single) {
          final candidates = _rulesInGroup(_searchable, group);
          _selected
            ..clear()
            ..addAll(
              candidates.isEmpty
                  ? const <String>[]
                  : <String>[candidates.first.title],
            );
        }
      });
    }
    _scheduleGroupReveal(group);
  }

  Future<void> _showAllGroups() async {
    final groups = _buildGroups(_searchable);
    final choice = await showHikerGroupChoiceDialog(
      context: context,
      groups: groups.map((group) => group.key).toList(growable: false),
      selectedGroup: _selectedGroup,
    );
    if (!mounted || choice == null) return;
    _selectGroup(choice.group);
  }

  void _toggleMode() {
    setState(() {
      _mode = _mode == HikerHomeSearchMode.single
          ? HikerHomeSearchMode.aggregate
          : HikerHomeSearchMode.single;
      _selected.clear();
      if (_mode == HikerHomeSearchMode.aggregate) {
        _selected.addAll(_searchable.map((rule) => rule.title));
      } else {
        final candidates = _rulesInGroup(_searchable, _selectedGroup);
        if (candidates.isNotEmpty) _selected.add(candidates.first.title);
      }
    });
  }

  void _toggle(HikerRule rule) {
    if (rule.searchFind.trim().isEmpty) return;
    setState(() {
      if (_mode == HikerHomeSearchMode.single) {
        _selected
          ..clear()
          ..add(rule.title);
      } else if (!_selected.add(rule.title)) {
        _selected.remove(rule.title);
      }
    });
  }

  void _selectVisible() {
    final visible = _rulesInGroup(_searchable, _selectedGroup);
    setState(() {
      _selected.addAll(visible.map((rule) => rule.title));
    });
  }

  void _clearSelection() {
    setState(_selected.clear);
  }

  void _submit() {
    final keyword = _keyword.text.trim();
    final selected = _selectedRules;
    if (keyword.isEmpty) {
      showHikerToast('请输入搜索关键词');
      return;
    }
    if (selected.isEmpty) {
      showHikerToast('请至少选择一个小程序');
      return;
    }
    Navigator.pop(
      context,
      HikerHomeSearchRequest(keyword: keyword, mode: _mode, rules: selected),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final searchable = _searchable;
    final groups = _buildGroups(searchable);
    final visible = _rulesInGroup(searchable, _selectedGroup);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 390;
        final selectedRules = _selectedRules;
        final fieldHeight = compact ? 38.0 : 44.0;
        final groupRowHeight = compact ? 42.0 : 46.0;
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 14, 6),
                child: Row(
                  children: [
                    const Text(
                      '搜索小程序',
                      style: hikerSheetTitleStyle,
                    ),
                    const SizedBox(width: 9),
                    _SearchCountPill(count: searchable.length),
                    const Spacer(),
                    HikerSheetCloseButton(
                      key: const ValueKey('hiker-home-search-close'),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height: fieldHeight,
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          key: const ValueKey('hiker-home-search-input-frame'),
                          height: fieldHeight,
                          child: Center(
                            child: ClearableTextField(
                              key: const ValueKey(
                                'hiker-home-search-keyword',
                              ),
                              controller: _keyword,
                              autofocus: widget.autofocus,
                              textAlignVertical: TextAlignVertical.center,
                              textInputAction: TextInputAction.search,
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => _submit(),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                hintText: '搜索影视、短剧、小说或工具',
                                hintStyle: TextStyle(
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: 0.8,
                                  ),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: colors.primary,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 38,
                                  minHeight: 38,
                                ),
                                filled: true,
                                fillColor: colors.surface,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: Style.mdRadius,
                                  borderSide: BorderSide(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: Style.mdRadius,
                                  borderSide: BorderSide(
                                    color: colors.primary,
                                    width: 1.5,
                                  ),
                                ),
                                border: const OutlineInputBorder(
                                  borderRadius: Style.mdRadius,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        key: const ValueKey('hiker-home-search-submit'),
                        width: compact ? 64 : 74,
                        height: fieldHeight,
                        child: Semantics(
                          button: true,
                          enabled: true,
                          label: _mode == HikerHomeSearchMode.single
                              ? '搜索'
                              : '聚合',
                          child: Material(
                            key: const ValueKey(
                              'hiker-home-search-submit-surface',
                            ),
                            color: colors.primary,
                            borderRadius: Style.mdRadius,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _submit,
                              child: SizedBox.expand(
                                child: Center(
                                  child: Text(
                                    _mode == HikerHomeSearchMode.single
                                        ? '搜索'
                                        : '聚合',
                                    style: TextStyle(
                                      color: colors.onPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: compact ? 6 : 9),
                child: SizedBox(
                  height: groupRowHeight,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: _SearchModeToggleButton(
                          compact: compact,
                          mode: _mode,
                          onTap: _toggleMode,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('hiker-home-search-group-scroll'),
                          controller: _groupScrollController,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.hardEdge,
                          child: Row(
                            children: [
                              KeyedSubtree(
                                key: _groupTabKey(_allGroupTabKey),
                                child: _SearchGroupTab(
                                  compact: compact,
                                  tabKey: 'all',
                                  label: '全部',
                                  selected: _selectedGroup == null,
                                  onTap: () => _selectGroup(null),
                                ),
                              ),
                              for (final group in groups)
                                KeyedSubtree(
                                  key: _groupTabKey(group.key),
                                  child: _SearchGroupTab(
                                    compact: compact,
                                    tabKey: group.key.isEmpty
                                        ? 'ungrouped'
                                        : group.key,
                                    label: group.label,
                                    selected: _selectedGroup == group.key,
                                    onTap: () => _selectGroup(group.key),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 3, right: 5),
                        child: KeyedSubtree(
                          key: const ValueKey('hiker-home-search-all-groups'),
                          child: HikerExpandButton(
                            label: '全部分组',
                            onPressed: _showAllGroups,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_mode == HikerHomeSearchMode.aggregate)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, compact ? 4 : 6, 12, 0),
                  child: Row(
                    children: [
                      Text(
                        '已选 ${selectedRules.length}',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      _SheetTextAction(
                        label: '全选',
                        onTap: visible.isEmpty ? null : _selectVisible,
                      ),
                      const SizedBox(width: 12),
                      _SheetTextAction(
                        label: '清空',
                        onTap: selectedRules.isEmpty ? null : _clearSelection,
                      ),
                    ],
                  ),
                ),
              if (_mode == HikerHomeSearchMode.aggregate &&
                  selectedRules.isNotEmpty)
                _SelectedSourcesBar(rules: selectedRules),
              Expanded(
                child: searchable.isEmpty
                    ? Center(
                        child: Text(
                          widget.rules.isEmpty ? '规则库中还没有小程序' : '当前没有支持搜索的小程序',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : visible.isEmpty
                    ? const Center(child: Text('当前分组没有可搜索的小程序'))
                    : GridView.builder(
                        controller: widget.scrollController,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          compact ? 5 : 8,
                          16,
                          10,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisExtent: compact ? 46 : 52,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final rule = visible[index];
                          return _SourceCard(
                            rule: rule,
                            selected: _selected.contains(rule.title),
                            aggregate: _mode == HikerHomeSearchMode.aggregate,
                            compact: compact,
                            onTap: () => _toggle(rule),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SearchCountPill extends StatelessWidget {
  const _SearchCountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$count 个可用',
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SearchModeToggleButton extends StatelessWidget {
  const _SearchModeToggleButton({
    required this.mode,
    required this.compact,
    required this.onTap,
  });

  final HikerHomeSearchMode mode;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final aggregate = mode == HikerHomeSearchMode.aggregate;
    final label = aggregate ? '聚合' : '单个';
    return Tooltip(
      message: aggregate ? '切换为单个搜索' : '切换为聚合搜索',
      child: Material(
        color: colors.primaryContainer.withValues(alpha: 0.72),
        borderRadius: Style.mdRadius,
        child: InkWell(
          key: const ValueKey('hiker-home-search-mode-toggle'),
          borderRadius: Style.mdRadius,
          onTap: onTap,
          child: SizedBox(
            height: compact ? 36 : 40,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    aggregate ? Icons.hub_outlined : Icons.search_rounded,
                    size: 16,
                    color: colors.onPrimaryContainer,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontSize: compact ? 12 : 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: colors.onPrimaryContainer.withValues(alpha: 0.72),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchGroupTab extends StatelessWidget {
  const _SearchGroupTab({
    required this.compact,
    required this.tabKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool compact;
  final String tabKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? colors.onPrimary : colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: selected
            ? colors.primary
            : colors.surfaceContainerHighest.withValues(alpha: 0.58),
        borderRadius: Style.mdRadius,
        child: InkWell(
          key: ValueKey('hiker-home-search-group-$tabKey'),
          borderRadius: Style.mdRadius,
          onTap: onTap,
          child: SizedBox(
            height: compact ? 36 : 38,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: compact ? 12.5 : 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetTextAction extends StatelessWidget {
  const _SheetTextAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            color: onTap == null
                ? colors.onSurfaceVariant.withValues(alpha: 0.45)
                : colors.primary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SelectedSourcesBar extends StatelessWidget {
  const _SelectedSourcesBar({required this.rules});

  final List<HikerRule> rules;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 38,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.42),
        borderRadius: Style.mdRadius,
      ),
      child: Row(
        children: [
          Text(
            '已选',
            style: TextStyle(
              color: colors.onPrimaryContainer,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: rules.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final rule = rules[index];
                return Center(
                  child: Container(
                    key: ValueKey(
                      'hiker-home-search-selected-${rule.title}',
                    ),
                    constraints: const BoxConstraints(maxWidth: 112),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: Style.mdRadius,
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: 0.75),
                      ),
                    ),
                    child: Text(
                      rule.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.rule,
    required this.selected,
    required this.aggregate,
    required this.compact,
    required this.onTap,
  });

  final HikerRule rule;
  final bool selected;
  final bool aggregate;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final selectedFill = Color.alphaBlend(
      colors.primary.withValues(alpha: dark ? 0.2 : 0.08),
      colors.surface,
    );
    final borderColor = selected
        ? colors.primary
        : colors.outlineVariant.withValues(alpha: 0.75);
    final meta = [
      if (rule.group.trim().isNotEmpty) rule.group.trim(),
      if (rule.author.trim().isNotEmpty) rule.author.trim(),
    ].join(' · ');
    return Material(
      color: selected ? selectedFill : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: Style.mdRadius,
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('hiker-home-search-rule-${rule.title}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              HikerRuleIcon(icon: rule.icon, size: compact ? 30 : 34),
              SizedBox(width: compact ? 7 : 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: compact ? 12.5 : 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      meta.isEmpty ? '支持搜索' : meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: compact ? 9.5 : 10,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              _SelectionBadge(
                selected: selected,
                aggregate: aggregate,
                compact: compact,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectionBadge extends StatelessWidget {
  const _SelectionBadge({
    required this.selected,
    required this.aggregate,
    required this.compact,
  });

  final bool selected;
  final bool aggregate;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: compact ? 18 : 20,
      height: compact ? 18 : 20,
      decoration: BoxDecoration(
        color: selected ? colors.primary : colors.surface,
        borderRadius: BorderRadius.circular(aggregate ? 5 : 99),
        border: Border.all(
          color: selected ? colors.primary : colors.outline,
          width: 1.4,
        ),
      ),
      child: selected
          ? Icon(
              Icons.check_rounded,
              size: 13,
              color: colors.onPrimary,
            )
          : null,
    );
  }
}
