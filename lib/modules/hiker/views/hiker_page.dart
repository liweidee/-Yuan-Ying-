import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_import_request.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_script_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_export_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_group_manager_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_horizontal_reveal.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_icon.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_share_dialog.dart';
import 'package:yuanying/utils/platform_utils.dart';

enum HikerManagerInitialMode { list, groups, batch, sort }

class HikerManagerPanelResult {
  const HikerManagerPanelResult._({
    this.rule,
    this.saved,
    this.openSettings = false,
  });

  const HikerManagerPanelResult.rule(HikerRule value) : this._(rule: value);

  const HikerManagerPanelResult.saved(HikerRule value) : this._(saved: value);

  const HikerManagerPanelResult.settings() : this._(openSettings: true);

  final HikerRule? rule;
  final HikerRule? saved;
  final bool openSettings;
}

Future<HikerManagerPanelResult?> showHikerManagerPanel(
  BuildContext context, {
  HikerManagerInitialMode initialMode = HikerManagerInitialMode.list,
  HikerRuntimeService Function()? runtimeFactory,
  HikerQjsPluginStateProvider? qjsPluginStateProvider,
}) {
  return showHikerDraggableBottomSheet<HikerManagerPanelResult>(
    context: context,
    initialSize: BottomSheetLayout.draggableInitialFactor,
    minSize: BottomSheetLayout.draggableMinFactor,
    maxSize: BottomSheetLayout.maxHeightFactor,
    // 标题在标准 AppBar 内渲染文本距顶约 14dp；仅将标题自身上移 2dp，
    // 不改 AppBar 与列表高度，手柄底部到标题顶部的距离即为全局 12dp。
    handleContentGap: 0,
    borderRadius: Style.mdRadius,
    builder: (sheetContext, scrollController) => MediaQuery.removePadding(
      context: sheetContext,
      removeTop: true,
      child: HikerPage(
        embedded: true,
        initialMode: initialMode,
        sheetScrollController: scrollController,
        runtimeFactory: runtimeFactory,
        qjsPluginStateProvider: qjsPluginStateProvider,
        onOpenRule: (rule) => Navigator.of(
          sheetContext,
        ).pop(HikerManagerPanelResult.rule(rule)),
        onSaved: (rule) => Navigator.of(
          sheetContext,
        ).pop(HikerManagerPanelResult.saved(rule)),
      ),
    ),
  );
}

/// 旧版导入交互：剪贴板/链接/文件各自独立，合集才打开选择底部弹窗。
Future<void> runHikerImportRequest(
  BuildContext context,
  HikerController controller,
  HikerImportRequest request, {
  ValueChanged<HikerImportHandoff>? onHandoff,
}) async {
  switch (request.source) {
    case HikerImportSource.clipboard:
      var text = request.text.trim();
      if (text.isEmpty) {
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        text = data?.text?.trim() ?? '';
      }
      if (HikerImportScriptService.parse(text) != null) {
        final outcome = await HikerImportScriptService(
          controller.store,
        ).execute(text);
        if (outcome.error != null) {
          SmartDialog.showToast(outcome.error!);
          return;
        }
        if (outcome.handoff case final handoff?) onHandoff?.call(handoff);
        return;
      }
      if (text.isEmpty) {
        SmartDialog.showToast('剪贴板没有可识别的文本');
        return;
      }
      final entries = HikerCloudPasteService.extractEntries(text);
      if (entries.length > 1) {
        if (!context.mounted) return;
        final selected = await _showHikerImportSelection<HikerCloudPasteEntry>(
          context: context,
          entries: [
            for (final entry in entries)
              _ImportSelectionEntry(
                value: entry,
                title: entry.displayTitle,
                subtitle: entry.token,
              ),
          ],
          heading: '检测到 ${entries.length} 个导入口令',
          description: '可选择一个进入编辑，或批量导入',
        );
        if (!context.mounted || selected == null) return;
        if (selected.isEmpty) {
          SmartDialog.showToast('请至少选择一个小程序');
          return;
        }
        if (selected.length == 1) {
          final preview = await controller.importService.previewText(
            selected.single.token,
          );
          if (preview.error != null) {
            SmartDialog.showToast(preview.error!);
            return;
          }
          if (preview.rules.length == 1) {
            await openHikerImportDraft(controller, preview.rules.single);
            return;
          }
        }
        final result = await controller.importCloudEntries(selected);
        _showHikerImportResult(result);
        return;
      }
      final preview = await controller.importService.previewText(text);
      if (preview.rules.length == 1) {
        final rule = preview.rules.single;
        if (!context.mounted) return;
        final accepted = await _confirmHikerSingleImport(context, rule);
        if (!accepted) return;
        await openHikerImportDraft(controller, rule);
        return;
      }
      if (preview.error != null) {
        SmartDialog.showToast(preview.error!);
        return;
      }
      if (preview.rules.length > 1) {
        if (!context.mounted) return;
        final selected = await _showHikerImportSelection<HikerRule>(
          context: context,
          entries: [
            for (final rule in preview.rules)
              _ImportSelectionEntry(
                value: rule,
                title: rule.displayTitle,
                subtitle: _hikerRuleImportSubtitle(rule),
                existing: controller.store.rule(rule.title) != null,
              ),
          ],
          heading: '检测到 ${preview.rules.length} 个小程序',
          description: '可选择一个进入编辑，或批量导入',
        );
        if (!context.mounted || selected == null) return;
        if (selected.isEmpty) {
          SmartDialog.showToast('请至少选择一个小程序');
          return;
        }
        if (selected.length == 1) {
          await openHikerImportDraft(controller, selected.single);
          return;
        }
        final result = await controller.importRules(selected);
        _showHikerImportResult(result);
        return;
      }
      final result = await controller.importText(text);
      _showHikerImportResult(result);
    case HikerImportSource.file:
      var filePath = request.filePath.trim();
      if (filePath.isEmpty) {
        final picked = await FilePicker.pickFile(type: FileType.any);
        filePath = picked?.path?.trim() ?? '';
      }
      if (filePath.isEmpty) return;
      final result = await controller.importService.importFile(File(filePath));
      if (result.success) await controller.load();
      _showHikerImportResult(result);
    case HikerImportSource.link:
      if (!context.mounted) return;
      final url = await showHikerInputDialog(
        context,
        title: '从链接导入',
        hint: 'https://example.com/rules.json',
        confirmText: '导入',
      );
      if (url == null || url.isEmpty) return;
      final result = await controller.importUrl(url);
      _showHikerImportResult(result);
  }
}

Future<bool> _confirmHikerSingleImport(
  BuildContext context,
  HikerRule rule,
) {
  return showHikerConfirmDialog(
    context,
    title: '温馨提示',
    content: '检测到小程序：${rule.displayTitle}\n是否立即导入并编辑？',
    confirmText: '立即导入',
  );
}

Future<void> openHikerImportDraft(
  HikerController controller,
  HikerRule rule,
) async {
  final result = await Get.toNamed(
    AppPages.hikerRuleEdit,
    arguments: {
      'draft': HikerRuleDraft.fromRule(rule),
      'resultKind': 'imported',
    },
  );
  if (result is HikerRule) await controller.load();
}

String _hikerRuleImportSubtitle(HikerRule rule) => [
  if (rule.author.trim().isNotEmpty) rule.author.trim(),
  if (rule.version > 0) 'v${rule.version}',
  if (rule.group.trim().isNotEmpty) rule.group.trim(),
].join(' · ');

Future<List<T>?> _showHikerImportSelection<T>({
  required BuildContext context,
  required List<_ImportSelectionEntry<T>> entries,
  required String heading,
  required String description,
}) {
  return showHikerDraggableBottomSheet<List<T>>(
    context: context,
    builder: (context, scrollController) => _ImportSelectionSheet<T>(
      entries: entries,
      heading: heading,
      description: description,
      scrollController: scrollController,
    ),
  );
}

void _showHikerImportResult(HikerImportResult result) {
  if (!result.success) {
    showHikerToast(result.error ?? '导入失败');
    return;
  }
  final warnings = result.warnings.isEmpty
      ? ''
      : '，${result.warnings.length} 条警告';
  showHikerToast(
    '已导入 ${result.imported} 个，覆盖 ${result.overwritten} 个'
    '，跳过 ${result.skipped} 个$warnings',
  );
}

class HikerPage extends StatefulWidget {
  const HikerPage({
    super.key,
    this.runtimeFactory,
    this.qjsPluginStateProvider,
    this.embedded = false,
    this.sheetScrollController,
    this.onOpenRule,
    this.onSaved,
    this.initialMode = HikerManagerInitialMode.list,
  });

  final HikerRuntimeService Function()? runtimeFactory;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;
  final bool embedded;
  final ScrollController? sheetScrollController;
  final ValueChanged<HikerRule>? onOpenRule;
  final ValueChanged<HikerRule>? onSaved;
  final HikerManagerInitialMode initialMode;

  @override
  State<HikerPage> createState() => _HikerPageState();
}

class _HikerPageState extends State<HikerPage>
    with AutomaticKeepAliveClientMixin {
  static const String _allGroupChipKey = '__all__';

  late final HikerController controller;
  bool _storeAvailable = false;
  final searchController = TextEditingController();
  final ScrollController _groupScrollController = ScrollController();
  final Map<String, GlobalKey> _groupChipKeys = <String, GlobalKey>{};
  final Set<String> _selectedRules = <String>{};
  bool _selectionMode = false;
  bool _sortingMode = false;
  bool _groupsMode = false;
  HikerRule? _actionRule;
  List<HikerRule>? _sortedRules;
  bool _initialModeApplied = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<HikerRuleStore>()) {
      controller = Get.isRegistered<HikerController>()
          ? Get.find<HikerController>()
          : Get.put(HikerController(Get.find<HikerRuleStore>()));
      _storeAvailable = true;
    }
    if (widget.initialMode != HikerManagerInitialMode.list) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyInitialMode());
    }
    if (_storeAvailable) {
      _scheduleGroupReveal(controller.selectedGroup.value);
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    _groupScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    if (!_storeAvailable) {
      return const Scaffold(
        body: Center(child: Text('小程序规则库初始化失败，请重启后重试')),
      );
    }
    final hasSubMode =
        _selectionMode || _sortingMode || _groupsMode || _actionRule != null;
    final canUseMainActions = !hasSubMode;
    return HikerInteractionTheme(
      child: PopScope(
        canPop: !hasSubMode,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && mounted) _exitSubMode();
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leadingWidth: _sortingMode ? 68 : null,
            leading: _sortingMode
                ? TextButton(
                    key: const ValueKey('hiker-sorting-cancel'),
                    onPressed: _cancelSortingMode,
                    child: const Text('取消'),
                  )
                : hasSubMode
                ? IconButton(
                    tooltip: _selectionMode ? '退出批量管理' : '返回',
                    onPressed: _exitSubMode,
                    icon: Icon(
                      _selectionMode ? Icons.close : Icons.arrow_back_rounded,
                    ),
                  )
                : null,
            title: Transform.translate(
              offset: Offset(0, widget.embedded ? -2 : 0),
              child: Text(_currentTitle()),
            ),
            actions: [
              if (_sortingMode) ...[
                TextButton(
                  key: const ValueKey('hiker-sorting-done'),
                  onPressed: _commitSortingMode,
                  child: const Text('完成'),
                ),
              ] else if (canUseMainActions) ...[
                if (widget.embedded)
                  IconButton(
                    tooltip: '小程序设置',
                    onPressed: _openMiniProgramSettingsFromPanel,
                    icon: const Icon(Icons.settings_outlined, size: 20),
                  ),
              ],
              const SizedBox(width: 6),
            ],
          ),
          body: Obx(() {
            if (_groupsMode) {
              return HikerGroupManagerSheet(
                store: controller.store,
                scrollController: widget.sheetScrollController,
                embedded: true,
                onDone: () => unawaited(_finishGroupsMode()),
              );
            }
            if (_actionRule case final rule?) {
              return _buildRuleActionView(rule, colors);
            }
            if (controller.loading.value && controller.rules.isEmpty) {
              return const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              );
            }
            if (controller.error.value.isNotEmpty) {
              return _ErrorState(
                message: controller.error.value,
                onRetry: controller.load,
              );
            }
            if (controller.rules.isEmpty) {
              return const _EmptyState();
            }
            final visible = controller.filteredRules(searchController.text);
            final displayRules = _sortingMode
                ? (_sortedRules ?? visible)
                : visible;
            return Column(
              children: [
                if (!_selectionMode && !_sortingMode)
                  _buildManagementTools(colors),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    _selectionMode || _sortingMode ? 4 : 0,
                    12,
                    8,
                  ),
                  child: AbsorbPointer(
                    absorbing: _sortingMode,
                    child: ClearableTextField(
                      controller: searchController,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '搜索小程序、作者或分组',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        filled: true,
                        fillColor: colors.surfaceContainerHighest.withValues(
                          alpha: 0.45,
                        ),
                        isDense: true,
                        border: const OutlineInputBorder(
                          borderRadius: Style.mdRadius,
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                _buildFilters(colors),
                if (_sortingMode && _isAllGroupScope)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Container(
                      key: const ValueKey('hiker-all-groups-sort-hint'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.36),
                        borderRadius: Style.mdRadius,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '全部分类仅调整各分组内部顺序；分组顺序请到「分组管理」调整',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11.5,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_selectionMode) _buildSelectionBar(colors, visible),
                Expanded(
                  child: displayRules.isEmpty
                      ? const Center(child: Text('没有匹配的小程序'))
                      : _sortingMode
                      ? ReorderableListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            12,
                            0,
                            12,
                            HikerPageInsets.scrollBottom(context),
                          ),
                          itemCount: displayRules.length,
                          buildDefaultDragHandles: false,
                          onReorderItem: (oldIndex, newIndex) {
                            _reorderRules(displayRules, oldIndex, newIndex);
                          },
                          itemBuilder: (context, index) {
                            final rule = displayRules[index];
                            final showGroupHeader =
                                _isAllGroupScope &&
                                (index == 0 ||
                                    displayRules[index - 1].group !=
                                        rule.group);
                            return Column(
                              key: ValueKey('hiker-rule-${rule.title}'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showGroupHeader)
                                  _buildSortGroupHeader(rule.group, colors),
                                _RuleTile(
                                  rule: rule,
                                  selected: false,
                                  reorderIndex: index,
                                  onTap: () {},
                                  onLongPress: () {},
                                ),
                              ],
                            );
                          },
                        )
                      : ListView.separated(
                          controller: widget.sheetScrollController,
                          primary: widget.sheetScrollController == null,
                          padding: EdgeInsets.fromLTRB(
                            12,
                            0,
                            12,
                            _selectionMode
                                ? 12
                                : HikerPageInsets.scrollBottom(context),
                          ),
                          itemCount: displayRules.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final rule = displayRules[index];
                            return _RuleTile(
                              key: ValueKey('hiker-rule-${rule.title}'),
                              rule: rule,
                              selected: _selectedRules.contains(rule.title),
                              selectionMode: _selectionMode,
                              onTap: () {
                                unawaited(_onRuleTap(rule));
                              },
                              onLongPress: () => _onRuleLongPress(rule),
                              onMore: _selectionMode
                                  ? null
                                  : () => _showRuleActions(rule),
                            );
                          },
                        ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  bool get _isAllGroupScope => controller.selectedGroup.value == null;

  String _currentTitle() {
    if (_selectionMode) return '已选 ${_selectedRules.length} 个';
    if (_sortingMode) {
      return _isAllGroupScope ? '调整组内顺序' : '拖动排序';
    }
    if (_groupsMode) return '分组管理';
    if (_actionRule case final rule?) return rule.displayTitle;
    return '小程序';
  }

  void _exitSubMode() {
    if (_selectionMode) {
      _exitSelectionMode();
      return;
    }
    if (_sortingMode) {
      _cancelSortingMode();
      return;
    }
    if (_groupsMode) {
      unawaited(_finishGroupsMode());
      return;
    }
    if (_actionRule != null) {
      setState(() => _actionRule = null);
    }
  }

  void _openMiniProgramSettingsFromPanel() {
    if (!widget.embedded) return;
    Navigator.of(context).pop(const HikerManagerPanelResult.settings());
  }

  Future<void> _applyInitialMode() async {
    if (_initialModeApplied || !mounted) return;
    _initialModeApplied = true;
    final mode = widget.initialMode;
    if (mode == HikerManagerInitialMode.groups) {
      _enterGroupsMode();
      return;
    }
    if (controller.rules.isEmpty) {
      await controller.load();
      if (!mounted) return;
    }
    if (mode == HikerManagerInitialMode.batch) _enterSelectionMode();
    if (mode == HikerManagerInitialMode.sort) _enterSortingMode();
  }

  Widget _buildManagementTools(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: _ManagementToolButton(
              key: const ValueKey('hiker-manager-tool-groups'),
              icon: Icons.folder_copy_outlined,
              label: '分组管理',
              onTap: _enterGroupsMode,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: _ManagementToolButton(
              key: const ValueKey('hiker-manager-tool-batch'),
              icon: Icons.checklist_rounded,
              label: '批量管理',
              onTap: _enterSelectionMode,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: _ManagementToolButton(
              key: const ValueKey('hiker-manager-tool-sort'),
              icon: Icons.reorder_rounded,
              label: '调整顺序',
              onTap: _enterSortingMode,
            ),
          ),
        ],
      ),
    );
  }

  GlobalKey _groupChipKey(String key) => _groupChipKeys.putIfAbsent(
    key,
    () => GlobalKey(debugLabel: 'hiker-group-chip-$key'),
  );

  void _scheduleGroupReveal(String? group) {
    final key = group ?? _allGroupChipKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _groupChipKey(key).currentContext;
      if (targetContext == null) return;
      unawaited(
        revealHikerHorizontalTarget(targetContext: targetContext),
      );
    });
  }

  Widget _buildFilters(ColorScheme colors) {
    final groups = controller.store.groups;
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: SingleChildScrollView(
                key: const ValueKey('hiker-group-scroll'),
                controller: _groupScrollController,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.hardEdge,
                padding: EdgeInsets.zero,
                child: Row(
                  children: [
                    KeyedSubtree(
                      key: _groupChipKey(_allGroupChipKey),
                      child: _filterChip(
                        label: '全部',
                        colors: colors,
                        selected: controller.selectedGroup.value == null,
                        onSelected: () => _applyFilter('all'),
                      ),
                    ),
                    for (final group in groups)
                      KeyedSubtree(
                        key: _groupChipKey(group),
                        child: _filterChip(
                          label: group,
                          colors: colors,
                          selected: controller.selectedGroup.value == group,
                          onSelected: () => _applyFilter('group:$group'),
                          onLongPress: _enterGroupsMode,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 3, right: 5),
            child: HikerExpandButton(
              label: '全部分组',
              onPressed: _showAllGroups,
            ),
          ),
        ],
      ),
    );
  }

  void _applyFilter(String value) {
    if (_sortingMode) {
      SmartDialog.showToast('请先完成当前排序');
      return;
    }
    if (value == 'all') {
      controller.setGroup(null);
      return;
    }
    if (value.startsWith('group:')) {
      final group = value.substring('group:'.length);
      if (controller.selectedGroup.value == group) {
        return;
      }
      controller.setGroup(group);
    }
  }

  Future<void> _showAllGroups() async {
    if (_sortingMode) {
      SmartDialog.showToast('请先完成当前排序');
      return;
    }
    final choice = await showHikerGroupChoiceDialog(
      context: context,
      groups: controller.store.groups,
      selectedGroup: controller.selectedGroup.value,
    );
    if (!mounted || choice == null) return;
    _applyFilter(choice.isAll ? 'all' : 'group:${choice.group}');
    _scheduleGroupReveal(controller.selectedGroup.value);
  }

  Widget _buildSortGroupHeader(String group, ColorScheme colors) {
    final label = group.trim().isEmpty ? '未分组' : group.trim();
    return Padding(
      key: ValueKey('hiker-sort-group-header-$label'),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 7),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.46),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '仅组内排序',
              style: TextStyle(
                color: colors.primary,
                fontSize: 10.5,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar(ColorScheme colors, List<HikerRule> visible) {
    final allSelected =
        visible.isNotEmpty &&
        visible.every((rule) => _selectedRules.contains(rule.title));
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.45),
        borderRadius: Style.mdRadius,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text(
              '已选 ${_selectedRules.length}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () {
                setState(() {
                  if (allSelected) {
                    for (final rule in visible) {
                      _selectedRules.remove(rule.title);
                    }
                  } else {
                    _selectedRules.addAll(visible.map((rule) => rule.title));
                  }
                });
              },
              child: Text(allSelected ? '取消全选' : '全选当前'),
            ),
            TextButton(
              key: const ValueKey('hiker-batch-top'),
              onPressed: _selectedRules.isEmpty ? null : _moveSelectedToTop,
              child: Text(_isAllGroupScope ? '组内置顶' : '置顶'),
            ),
            TextButton(
              key: const ValueKey('hiker-batch-bottom'),
              onPressed: _selectedRules.isEmpty ? null : _moveSelectedToBottom,
              child: Text(_isAllGroupScope ? '组内置底' : '置底'),
            ),
            TextButton(
              onPressed: _selectedRules.isEmpty ? null : _moveSelectedToGroup,
              child: const Text('移动分组'),
            ),
            TextButton(
              onPressed: _selectedRules.isEmpty ? null : _clearSelectedData,
              child: const Text('清理缓存'),
            ),
            TextButton(
              onPressed: _selectedRules.isEmpty ? null : _deleteSelectedRules,
              style: TextButton.styleFrom(foregroundColor: colors.error),
              child: const Text('删除'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required ColorScheme colors,
    required bool selected,
    required VoidCallback onSelected,
    VoidCallback? onLongPress,
  }) {
    final chip = FilterChip(
      label: Text(label, maxLines: 1),
      selected: selected,
      onSelected: (_) => onSelected(),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
      backgroundColor: colors.surfaceContainerHighest.withValues(alpha: 0.35),
      selectedColor: colors.primaryContainer.withValues(alpha: 0.68),
      labelStyle: TextStyle(
        color: selected ? colors.primary : colors.onSurface,
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : null,
      ),
      side: BorderSide(
        color: selected
            ? colors.primary.withValues(alpha: 0.72)
            : colors.outlineVariant.withValues(alpha: 0.55),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: onLongPress == null
          ? chip
          : GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: onLongPress,
              child: chip,
            ),
    );
  }

  Future<void> _showShareOptions(HikerRule rule) async {
    final action = await showHikerShareDialog(context: context, rule: rule);
    if (!mounted || action == null) return;
    switch (action) {
      case 'token':
        await _copyPlainToken(rule);
      case 'file1':
        await _exportTokenFile(rule, HikerShareTokenFile.text);
      case 'file2':
        await _exportTokenFile(rule, HikerShareTokenFile.hiker);
      case 'package1':
        await _exportPackage(rule);
      case 'package2':
        await _exportPackage(rule, extension: 'hkzip');
      case 'cloud6':
        await _uploadCloudToken(rule, '云剪贴板6');
      case 'cloud2':
        await _uploadCloudToken(rule, '云剪贴板2');
      case 'cloud5':
        await _uploadCloudToken(rule, '云剪贴板5');
    }
  }

  Future<void> _copyToken(HikerRule rule) async {
    await Clipboard.setData(
      ClipboardData(
        text: HikerExportService(controller.store).exportToken(rule),
      ),
    );
    SmartDialog.showToast('分享口令已复制');
  }

  Future<void> _copyPlainToken(HikerRule rule) async {
    await Clipboard.setData(
      ClipboardData(
        text: HikerExportService(controller.store).exportPlainToken(rule),
      ),
    );
    SmartDialog.showToast('明文口令已复制');
  }

  Future<void> _exportTokenFile(
    HikerRule rule,
    HikerShareTokenFile file,
  ) async {
    final exporter = HikerExportService(controller.store);
    final token = exporter.exportToken(rule);
    final name = exporter.shareTokenFileName(rule, file);
    await _saveExportFile(
      name: name,
      bytes: Uint8List.fromList(utf8.encode(token)),
      successMessage: '分享文件已导出',
    );
  }

  Future<void> _copyCloudToken(HikerRule rule) async {
    if (!mounted) return;
    final provider = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('选择云剪贴板'),
        children: [
          for (final item in HikerCloudPasteService.providers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, item.name),
              child: Row(
                children: [
                  const Icon(Icons.cloud_upload_outlined, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name),
                        if (item.name ==
                            HikerCloudPasteService.defaultProviderName)
                          Text(
                            '默认，推荐',
                            style: TextStyle(
                              color: Theme.of(
                                dialogContext,
                              ).colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (!mounted || provider == null) return;
    await _uploadCloudToken(rule, provider);
  }

  Future<void> _uploadCloudToken(HikerRule rule, String provider) async {
    if (!mounted) return;
    SmartDialog.showLoading(msg: '正在上传到 $provider');
    var message = '';
    try {
      final token = HikerExportService(controller.store).exportToken(rule);
      final cloudToken = await HikerCloudPasteService().sharePaste(
        token,
        provider: provider,
        title: rule.displayTitle,
      );
      if (cloudToken.startsWith('error:')) {
        message = cloudToken.substring('error:'.length);
      } else if (cloudToken.trim().isEmpty) {
        message = '云剪贴板没有返回口令';
      } else {
        await Clipboard.setData(ClipboardData(text: cloudToken));
        final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
        message = clipboard?.text == cloudToken
            ? '云口令已复制（$provider）'
            : '云口令已生成，但写入系统剪贴板失败';
      }
    } on Object catch (error) {
      message = '云口令上传失败：$error';
    } finally {
      SmartDialog.dismiss(status: SmartStatus.loading);
    }
    if (message.isNotEmpty && mounted) SmartDialog.showToast(message);
  }

  Future<void> _exportPackage(
    HikerRule rule, {
    String extension = 'zip',
  }) async {
    final bytes = HikerExportService(controller.store).exportPackage(rule);
    final name = '${HikerPaths.safeSegment(rule.title)}.hk小程序.$extension';
    await _saveExportFile(
      name: name,
      bytes: bytes,
      successMessage: '小程序包已导出',
    );
  }

  Future<void> _saveExportFile({
    required String name,
    required Uint8List bytes,
    required String successMessage,
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: name,
      bytes: PlatformUtils.isDesktop ? Uint8List(0) : bytes,
    );
    if (uri == null) return;
    if (PlatformUtils.isDesktop) {
      await File(uri.toFilePath()).writeAsBytes(bytes, flush: true);
    }
    if (mounted) SmartDialog.showToast(successMessage);
  }

  Future<void> _showRuleActions(HikerRule rule) async {
    if (!mounted) return;
    setState(() {
      _actionRule = rule;
      _groupsMode = false;
      _selectionMode = false;
      _sortingMode = false;
      _sortedRules = null;
    });
  }

  Widget _buildRuleActionView(HikerRule rule, ColorScheme colors) {
    final info = [
      if (rule.author.trim().isNotEmpty) rule.author.trim(),
      if (rule.version > 0) 'v${rule.version}',
      if (rule.group.trim().isNotEmpty) rule.group.trim(),
    ].join(' · ');
    final orderScope = rule.group.trim().isEmpty
        ? '未分组'
        : _isAllGroupScope
        ? '所属分组'
        : '分组';
    return ListView(
      key: const ValueKey('hiker-rule-actions-view'),
      controller: widget.sheetScrollController,
      primary: widget.sheetScrollController == null,
      padding: EdgeInsets.fromLTRB(
        12,
        4,
        12,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: Style.mdRadius,
          ),
          child: Row(
            children: [
              HikerRuleIcon(icon: rule.icon, size: 42),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (info.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        info,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildRuleActionGroup(
          '基本操作',
          [
            const _RuleActionEntry('edit', Icons.edit_note, '编辑规则'),
            const _RuleActionEntry(
              'rename',
              Icons.drive_file_rename_outline,
              '重命名',
            ),
            const _RuleActionEntry('group', Icons.folder_outlined, '移动到分组'),
            _RuleActionEntry(
              'top',
              Icons.vertical_align_top,
              '移到$orderScope顶部',
            ),
            _RuleActionEntry(
              'bottom',
              Icons.vertical_align_bottom,
              '移到$orderScope底部',
            ),
          ],
          rule,
          colors,
        ),
        _buildRuleActionGroup(
          '分享与迁移',
          const [
            _RuleActionEntry('token', Icons.ios_share, '分享此小程序：复制口令'),
            _RuleActionEntry('share', Icons.share_outlined, '更多分享方式'),
          ],
          rule,
          colors,
        ),
        _buildRuleActionGroup(
          '信息与维护',
          const [
            _RuleActionEntry('info', Icons.info_outline, '规则信息'),
            _RuleActionEntry(
              'cache',
              Icons.cleaning_services_outlined,
              '清理运行数据缓存',
            ),
          ],
          rule,
          colors,
        ),
        _buildRuleActionGroup(
          '危险操作',
          const [
            _RuleActionEntry(
              'delete',
              Icons.delete_outline,
              '删除规则及依赖文件',
              destructive: true,
            ),
          ],
          rule,
          colors,
        ),
      ],
    );
  }

  Widget _buildRuleActionGroup(
    String title,
    List<_RuleActionEntry> entries,
    HikerRule rule,
    ColorScheme colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
            child: Text(
              title,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Material(
            color: colors.surfaceContainerLow,
            borderRadius: Style.mdRadius,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final entry in entries)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      entry.icon,
                      size: 20,
                      color: entry.destructive
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                    title: Text(
                      entry.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: entry.destructive
                            ? colors.error
                            : colors.onSurface,
                      ),
                    ),
                    onTap: () =>
                        unawaited(_handleRuleAction(rule, entry.action)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleRuleAction(HikerRule rule, String action) async {
    switch (action) {
      case 'edit':
        await _openEditor(rule);
        if (mounted) setState(() => _actionRule = null);
      case 'rename':
        await _renameRule(rule);
        if (mounted) setState(() => _actionRule = null);
      case 'group':
        await _moveRuleToGroup(rule);
        if (mounted) {
          setState(() {
            _actionRule = controller.store.rule(rule.title);
          });
        }
      case 'top':
        await controller.moveManyToTop([rule.title]);
        if (mounted) SmartDialog.showToast(_movedRuleEdgeMessage(rule, '顶部'));
      case 'bottom':
        await controller.moveManyToBottom([rule.title]);
        if (mounted) SmartDialog.showToast(_movedRuleEdgeMessage(rule, '底部'));
      case 'share':
        await _showShareOptions(rule);
      case 'token':
        await _copyToken(rule);
      case 'package':
        await _exportPackage(rule);
      case 'cloud':
        await _copyCloudToken(rule);
      case 'info':
        await _showRuleInfo(rule);
      case 'cache':
        await _clearRuleData([rule.title]);
      case 'delete':
        await _deleteRule(rule);
        if (mounted) setState(() => _actionRule = null);
    }
  }

  String _movedRuleEdgeMessage(HikerRule rule, String edge) {
    final group = rule.group.trim();
    return group.isEmpty ? '已移到未分组$edge' : '已移到「$group」$edge';
  }

  // ignore: unused_element
  Future<void> _legacyRuleActions(HikerRule rule) async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              rule.displayTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('编辑规则'),
            onTap: () => Navigator.pop(context, 'edit'),
          ),
          ListTile(
            leading: const Icon(Icons.vertical_align_top),
            title: const Text('移到分组顶部'),
            onTap: () => Navigator.pop(context, 'top'),
          ),
          ListTile(
            leading: const Icon(Icons.vertical_align_bottom),
            title: const Text('移到分组底部'),
            onTap: () => Navigator.pop(context, 'bottom'),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: const Text('重命名'),
            onTap: () => Navigator.pop(context, 'rename'),
          ),
          ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: const Text('移动到分组'),
            onTap: () => Navigator.pop(context, 'group'),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('分享此小程序：复制口令'),
            onTap: () => Navigator.pop(context, 'token'),
          ),
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: const Text('导出小程序包'),
            onTap: () => Navigator.pop(context, 'package'),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_upload_outlined),
            title: const Text('上传云口令'),
            onTap: () => Navigator.pop(context, 'cloud'),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('规则信息'),
            onTap: () => Navigator.pop(context, 'info'),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('清理运行数据缓存'),
            onTap: () => Navigator.pop(context, 'cache'),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              '删除规则及依赖文件',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () => Navigator.pop(context, 'delete'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await _openEditor(rule);
      case 'rename':
        await _renameRule(rule);
      case 'group':
        await _moveRuleToGroup(rule);
      case 'top':
        await controller.moveManyToTop([rule.title]);
      case 'bottom':
        await controller.moveManyToBottom([rule.title]);
      case 'token':
        await _copyToken(rule);
      case 'package':
        await _exportPackage(rule);
      case 'cloud':
        await _copyCloudToken(rule);
      case 'info':
        await _showRuleInfo(rule);
      case 'cache':
        await _clearRuleData([rule.title]);
      case 'delete':
        await _deleteRule(rule);
    }
  }

  void _enterGroupsMode() {
    setState(() {
      _groupsMode = true;
      _actionRule = null;
      _selectionMode = false;
      _sortingMode = false;
      _selectedRules.clear();
      _sortedRules = null;
      searchController.clear();
    });
  }

  Future<void> _finishGroupsMode() async {
    await controller.load();
    if (!mounted) return;
    final selected = controller.selectedGroup.value;
    if (selected != null && !controller.store.groups.contains(selected)) {
      controller.setGroup(null);
    }
    setState(() => _groupsMode = false);
    _scheduleGroupReveal(controller.selectedGroup.value);
  }

  // ignore: unused_element
  Future<void> _legacyManageGroups() async {
    final changed = await showHikerGroupManager(context, controller.store);
    if (changed != true || !mounted) return;
    await controller.load();
    if (!mounted) return;
    final selected = controller.selectedGroup.value;
    if (selected != null && !controller.store.groups.contains(selected)) {
      controller.setGroup(null);
    }
    setState(() {});
  }

  Future<void> _onRuleTap(HikerRule rule) async {
    if (_selectionMode) {
      _toggleRuleSelection(rule.title);
      return;
    }
    final ready = await ensureHikerQjsRuntimeReady(
      context,
      stateProvider: widget.qjsPluginStateProvider,
    );
    if (!mounted || !ready) return;
    await controller.store.markRuleUsed(rule.title);
    if (!mounted) return;
    final onOpenRule = widget.onOpenRule;
    if (onOpenRule != null) {
      onOpenRule(rule);
      return;
    }
    await Get.toNamed(
      AppPages.hikerContent,
      arguments: {
        'rule': rule,
        'runtime': widget.runtimeFactory?.call(),
      },
    );
  }

  void _onRuleLongPress(HikerRule rule) {
    if (_selectionMode) {
      _toggleRuleSelection(rule.title);
      return;
    }
    unawaited(_showRuleActions(rule));
  }

  void _toggleRuleSelection(String title) {
    setState(() {
      if (!_selectedRules.add(title)) {
        _selectedRules.remove(title);
      }
    });
  }

  void _enterSelectionMode() {
    final visible = controller.filteredRules(searchController.text);
    if (visible.isEmpty) {
      SmartDialog.showToast('当前列表没有可管理的小程序');
      return;
    }
    setState(() {
      _selectionMode = true;
      _sortingMode = false;
      _sortedRules = null;
      _selectedRules.clear();
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedRules.clear();
    });
  }

  void _enterSortingMode() {
    if (searchController.text.trim().isNotEmpty) {
      SmartDialog.showToast('请先清空搜索，再调整顺序');
      return;
    }
    final visible = controller.filteredRules('');
    if (visible.length < 2) {
      SmartDialog.showToast('当前列表不足两个小程序');
      return;
    }
    setState(() {
      _sortingMode = true;
      _selectionMode = false;
      _selectedRules.clear();
      _sortedRules = List<HikerRule>.of(visible);
    });
  }

  void _cancelSortingMode() {
    setState(() {
      _sortingMode = false;
      _sortedRules = null;
    });
  }

  Future<void> _commitSortingMode() async {
    final ordered = _sortedRules;
    final allGroups = _isAllGroupScope;
    if (ordered != null) {
      await controller.reorderVisible(ordered.map((rule) => rule.title));
    }
    if (!mounted) return;
    setState(() {
      _sortingMode = false;
      _sortedRules = null;
    });
    SmartDialog.showToast(allGroups ? '组内顺序已保存' : '顺序已保存');
  }

  void _reorderRules(
    List<HikerRule> rules,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < 0 || oldIndex >= rules.length) return;
    var targetIndex = newIndex.clamp(0, rules.length - 1);
    if (_isAllGroupScope) {
      final sourceGroup = rules[oldIndex].group;
      var groupStart = oldIndex;
      var groupEnd = oldIndex;
      while (groupStart > 0 && rules[groupStart - 1].group == sourceGroup) {
        groupStart--;
      }
      while (groupEnd + 1 < rules.length &&
          rules[groupEnd + 1].group == sourceGroup) {
        groupEnd++;
      }
      if (targetIndex < groupStart || targetIndex > groupEnd) {
        targetIndex = targetIndex.clamp(groupStart, groupEnd);
        SmartDialog.showToast('全部分类下仅调整所属分组内的顺序');
      }
    }
    if (targetIndex == oldIndex) return;
    final next = [...rules];
    final value = next.removeAt(oldIndex);
    next.insert(targetIndex, value);
    setState(() => _sortedRules = next);
  }

  Future<void> _moveSelectedToTop() async {
    final allGroups = _isAllGroupScope;
    await controller.moveManyToTop(_selectedRules);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast(allGroups ? '已移到各自分组顶部' : '已移到分组顶部');
  }

  Future<void> _moveSelectedToBottom() async {
    final allGroups = _isAllGroupScope;
    await controller.moveManyToBottom(_selectedRules);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast(allGroups ? '已移到各自分组底部' : '已移到分组底部');
  }

  Future<void> _moveSelectedToGroup() async {
    final group = await showHikerInputDialog(
      context,
      title: '移动 ${_selectedRules.length} 个小程序',
      hint: '输入分组名称，留空表示未分组',
      confirmText: '移动',
    );
    if (!mounted || group == null) return;
    final targetGroup = HikerRuleStore.normalizeGroupName(group);
    if (group.trim().isNotEmpty && targetGroup.isEmpty) {
      SmartDialog.showToast('“全部”是默认分组，不能作为自定义分组名');
      return;
    }
    final titles = [..._selectedRules];
    await controller.moveManyToGroupAndFollow(titles, targetGroup);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast(
      targetGroup.isEmpty ? '已移到未分组' : '已移动到「$targetGroup」',
    );
  }

  Future<void> _clearSelectedData() async {
    final titles = [..._selectedRules];
    final confirmed = await _confirmDestructive(
      title: '清理运行缓存',
      content:
          '将清理 ${titles.length} 个小程序的本地数据和历史记录，'
          '不会删除规则、依赖文件或源小程序包。',
      confirmText: '清理',
    );
    if (!confirmed) return;
    await _clearRuleData(titles);
    if (mounted) _exitSelectionMode();
  }

  Future<void> _deleteSelectedRules() async {
    final titles = [..._selectedRules];
    final confirmed = await _confirmDestructive(
      title: '批量删除小程序',
      content: '确认删除 ${titles.length} 个规则及其依赖文件？此操作不可撤销。',
      confirmText: '删除',
    );
    if (!confirmed) return;
    await controller.deleteMany(titles);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast('已删除 ${titles.length} 个小程序');
  }

  Future<void> _clearRuleData(Iterable<String> titles) async {
    await controller.clearData(titles);
    if (mounted) SmartDialog.showToast('运行缓存已清理');
  }

  Future<void> _showRuleInfo(HikerRule rule) async {
    final libsSize = _directorySize(controller.store.paths.libsFor(rule.title));
    final dataSize = _directorySize(controller.store.paths.dataFor(rule.title));
    final data2Size = _directorySize(
      controller.store.paths.data2For(rule.title),
    );
    final packageSize = _directorySize(
      controller.store.paths.rulePackageFor(rule.title),
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: Text(rule.displayTitle),
        content: SizedBox(
          width: 460,
          child: ListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              _RuleInfoRow(label: '名称', value: rule.title),
              _RuleInfoRow(
                label: '作者',
                value: rule.author.isEmpty ? '未填写' : rule.author,
              ),
              _RuleInfoRow(
                label: '分组',
                value: rule.group.isEmpty ? '未分组' : rule.group,
              ),
              _RuleInfoRow(
                label: '类型',
                value: rule.type.isEmpty ? '未填写' : rule.type,
              ),
              _RuleInfoRow(label: '版本', value: '${rule.version}'),
              _RuleInfoRow(label: '子页面', value: '${rule.pageList.length}'),
              _RuleInfoRow(label: '入口', value: rule.url),
              const Divider(height: 24),
              _RuleInfoRow(label: '依赖文件', value: _formatBytes(libsSize)),
              _RuleInfoRow(label: 'data', value: _formatBytes(dataSize)),
              _RuleInfoRow(label: 'data2', value: _formatBytes(data2Size)),
              _RuleInfoRow(label: '规则包目录', value: _formatBytes(packageSize)),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDestructive({
    required String title,
    required String content,
    required String confirmText,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            constraints: Style.dialogMaxWidthConstraints,
            title: Text(title),
            content: Text(content),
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
        ) ??
        false;
  }

  static int _directorySize(Directory directory) {
    if (!directory.existsSync()) return 0;
    var total = 0;
    try {
      for (final entity in directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } on FileSystemException {
            // Keep the size summary even when one file disappears mid-scan.
          }
        }
      }
    } on FileSystemException {
      return total;
    }
    return total;
  }

  static String _formatBytes(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)}'
        ' ${units[unit]}';
  }

  Future<void> _openEditor([HikerRule? rule]) async {
    final result = await Get.toNamed(
      AppPages.hikerRuleEdit,
      arguments: {'rule': rule},
    );
    final saved = result is HikerRule ? result : null;
    if (!mounted || saved == null) return;
    await controller.load();
    if (widget.onSaved != null) {
      widget.onSaved!(saved);
      return;
    }
    setState(() {});
  }

  // ignore: unused_element
  Future<void> _openEditorDraft(HikerRule rule) async {
    final result = await Get.toNamed(
      AppPages.hikerRuleEdit,
      arguments: {'draft': HikerRuleDraft.fromRule(rule)},
    );
    final saved = result is HikerRule ? result : null;
    if (!mounted || saved == null) return;
    await controller.load();
    if (widget.onSaved != null) {
      widget.onSaved!(saved);
      return;
    }
    setState(() {});
  }

  Future<void> _renameRule(HikerRule rule) async {
    final next = await showHikerInputDialog(
      context,
      title: '重命名小程序',
      initialValue: rule.title,
      hint: '新的小程序名称',
      confirmText: '保存',
    );
    final title = next?.trim() ?? '';
    if (!mounted || title.isEmpty || title == rule.title) return;
    final success = await controller.rename(rule.title, title);
    if (!mounted) return;
    SmartDialog.showToast(success ? '已重命名' : '名称已存在或无效');
  }

  Future<void> _moveRuleToGroup(HikerRule rule) async {
    final group = await showHikerInputDialog(
      context,
      title: '移动到分组',
      initialValue: rule.group,
      hint: '输入分组名称，留空表示默认',
      confirmText: '保存',
    );
    if (!mounted || group == null) return;
    final targetGroup = HikerRuleStore.normalizeGroupName(group);
    if (group.trim().isNotEmpty && targetGroup.isEmpty) {
      SmartDialog.showToast('“全部”是默认分组，不能作为自定义分组名');
      return;
    }
    await controller.moveToGroupAndFollow(rule.title, targetGroup);
    if (!mounted) return;
  }

  Future<void> _deleteRule(HikerRule rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('删除小程序'),
        content: Text('确认删除「${rule.displayTitle}」及其依赖文件？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await controller.delete(rule.title);
    if (mounted) SmartDialog.showToast('已删除');
  }
}

// ignore: unused_element
class _ImportSelectionEntry<T> {
  const _ImportSelectionEntry({
    required this.value,
    required this.title,
    required this.subtitle,
    this.existing = false,
  });

  final T value;
  final String title;
  final String subtitle;
  final bool existing;
}

// ignore: unused_element
class _ImportSelectionSheet<T> extends StatefulWidget {
  const _ImportSelectionSheet({
    required this.entries,
    required this.heading,
    required this.description,
    required this.scrollController,
  });

  final List<_ImportSelectionEntry<T>> entries;
  final String heading;
  final String description;
  final ScrollController scrollController;

  @override
  State<_ImportSelectionSheet<T>> createState() =>
      _ImportSelectionSheetState<T>();
}

class _ImportSelectionSheetState<T> extends State<_ImportSelectionSheet<T>> {
  late final Set<int> selected = {
    for (var index = 0; index < widget.entries.length; index++) index,
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('hiker-import-selection-sheet'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.heading,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      widget.description,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey('hiker-import-selection-toggle-all'),
                onPressed: () => setState(() {
                  if (selected.length == widget.entries.length) {
                    selected.clear();
                  } else {
                    selected
                      ..clear()
                      ..addAll(
                        Iterable<int>.generate(widget.entries.length),
                      );
                  }
                }),
                child: Text(
                  selected.length == widget.entries.length ? '取消全选' : '全选',
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView.builder(
            controller: widget.scrollController,
            shrinkWrap: true,
            itemCount: widget.entries.length,
            itemBuilder: (context, index) {
              final entry = widget.entries[index];
              return CheckboxListTile(
                key: ValueKey('hiker-import-selection-item-$index'),
                value: selected.contains(index),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    selected.add(index);
                  } else {
                    selected.remove(index);
                  }
                }),
                title: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  entry.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                secondary: entry.existing
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: Text(
                            '已存在',
                            style: TextStyle(
                              color: colors.onSecondaryContainer,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : null,
                dense: true,
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: const ValueKey('hiker-import-selection-primary'),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          [
                            for (
                              var index = 0;
                              index < widget.entries.length;
                              index++
                            )
                              if (selected.contains(index))
                                widget.entries[index].value,
                          ],
                        ),
                  child: Text(
                    selected.isEmpty
                        ? '请选择'
                        : selected.length == 1
                        ? '导入并编辑'
                        : '导入所选（${selected.length}）',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ManagementToolButton extends StatelessWidget {
  const _ManagementToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.38),
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: SizedBox(
          height: 34,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: colors.primary),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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

class _RuleActionEntry {
  const _RuleActionEntry(
    this.action,
    this.icon,
    this.label, {
    this.destructive = false,
  });

  final String action;
  final IconData icon;
  final String label;
  final bool destructive;
}

class _RuleTile extends StatelessWidget {
  const _RuleTile({
    super.key,
    required this.rule,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.selectionMode = false,
    this.reorderIndex,
    this.onMore,
  });

  final HikerRule rule;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selectionMode;
  final int? reorderIndex;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.65)
          : colors.surfaceContainerHighest.withValues(alpha: 0.3),
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              if (selectionMode) ...[
                Checkbox(
                  value: selected,
                  onChanged: (_) => onTap(),
                ),
                const SizedBox(width: 4),
              ],
              HikerRuleIcon(icon: rule.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (rule.author.isNotEmpty) rule.author,
                        if (rule.group.isNotEmpty) rule.group,
                        if (rule.version > 0) 'v${rule.version}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (reorderIndex != null)
                ReorderableDragStartListener(
                  index: reorderIndex!,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 10),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              if (onMore != null && reorderIndex == null)
                IconButton(
                  tooltip: '小程序操作',
                  onPressed: onMore,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleInfoRow extends StatelessWidget {
  const _RuleInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.dashboard_customize_outlined,
              size: 56,
              color: colors.primary,
            ),
            const SizedBox(height: 16),
            const Text(
              '还没有小程序',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '请从工作台顶部导入或新增小程序',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('小程序规则库加载失败'),
          const SizedBox(height: 8),
          Text(
            message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
