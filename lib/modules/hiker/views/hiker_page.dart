import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_export_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_group_manager_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/utils/platform_utils.dart';

class HikerPage extends StatefulWidget {
  const HikerPage({
    super.key,
    this.runtimeFactory,
    this.qjsPluginStateProvider,
  });

  final HikerRuntimeService Function()? runtimeFactory;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;

  @override
  State<HikerPage> createState() => _HikerPageState();
}

class _HikerPageState extends State<HikerPage>
    with AutomaticKeepAliveClientMixin {
  late final HikerController controller;
  bool _storeAvailable = false;
  final searchController = TextEditingController();
  final Set<String> _selectedRules = <String>{};
  bool _selectionMode = false;
  bool _sortingMode = false;
  List<HikerRule>? _sortedRules;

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
  }

  @override
  void dispose() {
    searchController.dispose();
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
    return HikerInteractionTheme(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: _selectionMode || _sortingMode
              ? IconButton(
                  tooltip: _selectionMode ? '退出批量管理' : '完成排序',
                  onPressed: _selectionMode
                      ? _exitSelectionMode
                      : _exitSortingMode,
                  icon: Icon(_selectionMode ? Icons.close : Icons.check),
                )
              : null,
          title: Text(
            _selectionMode
                ? '已选 ${_selectedRules.length} 个'
                : _sortingMode
                ? '拖动排序'
                : '小程序',
          ),
          actions: [
            if (_sortingMode) ...[
              TextButton(
                onPressed: _exitSortingMode,
                child: const Text('完成'),
              ),
            ] else if (!_selectionMode) ...[
              IconButton(
                tooltip: '新增小程序',
                onPressed: _openEditor,
                icon: const Icon(Icons.add, size: 23),
              ),
              IconButton(
                tooltip: '从剪贴板导入',
                onPressed: _importClipboard,
                icon: const Icon(Icons.content_paste_go, size: 21),
              ),
              IconButton(
                tooltip: '导入文件',
                onPressed: _importFile,
                icon: const Icon(Icons.file_open_outlined, size: 21),
              ),
              IconButton(
                tooltip: '更多',
                onPressed: _showMore,
                icon: const Icon(Icons.more_vert, size: 21),
              ),
            ],
            const SizedBox(width: 6),
          ],
        ),
        body: Obx(() {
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
            return _EmptyState(
              onClipboard: _importClipboard,
              onFile: _importFile,
              onUrl: _importUrl,
            );
          }
          final visible = controller.filteredRules(searchController.text);
          final displayRules = _sortingMode
              ? (_sortedRules ?? visible)
              : visible;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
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
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              _buildFilters(colors),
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
                          return _RuleTile(
                            key: ValueKey('hiker-rule-${rule.title}'),
                            rule: rule,
                            favorite: controller.store.isFavorite(rule.title),
                            selected: false,
                            reorderIndex: index,
                            onTap: () {},
                            onLongPress: () => _showRuleActions(rule),
                          );
                        },
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          HikerPageInsets.scrollBottom(context),
                        ),
                        itemCount: displayRules.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final rule = displayRules[index];
                          return _RuleTile(
                            key: ValueKey('hiker-rule-${rule.title}'),
                            rule: rule,
                            favorite: controller.store.isFavorite(rule.title),
                            selected: _selectedRules.contains(rule.title),
                            selectionMode: _selectionMode,
                            onTap: () {
                              unawaited(_onRuleTap(rule));
                            },
                            onLongPress: () => _onRuleLongPress(rule),
                          );
                        },
                      ),
              ),
            ],
          );
        }),
      ),
    );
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
              child: ListView(
                key: const ValueKey('hiker-group-scroll'),
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.hardEdge,
                padding: EdgeInsets.zero,
                children: [
                  _filterChip(
                    label: '全部',
                    colors: colors,
                    selected: controller.selectedGroup.value == null,
                    onSelected: () => _applyFilter('all'),
                  ),
                  for (final group in groups)
                    _filterChip(
                      label: group,
                      colors: colors,
                      selected: controller.selectedGroup.value == group,
                      onSelected: () => _applyFilter('group:$group'),
                      onLongPress: _manageGroups,
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 3, right: 5),
            child: HikerExpandButton(
              label: '全部分类',
              onPressed: _showAllFilters,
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

  Future<void> _showAllFilters() async {
    final groups = controller.store.groups;
    final value = await showHikerChoiceGridDialog<String>(
      context: context,
      title: '全部小程序分类',
      entries: [
        HikerChoiceEntry(
          value: 'all',
          label: '全部',
          selected: controller.selectedGroup.value == null,
        ),
        for (final group in groups)
          HikerChoiceEntry(
            value: 'group:$group',
            label: group,
            selected: controller.selectedGroup.value == group,
          ),
      ],
    );
    if (!mounted || value == null) return;
    _applyFilter(value);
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
        borderRadius: BorderRadius.circular(12),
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
              onPressed: _selectedRules.isEmpty ? null : _moveSelectedToTop,
              child: const Text('置顶'),
            ),
            TextButton(
              onPressed: _selectedRules.isEmpty ? null : _moveSelectedToBottom,
              child: const Text('置底'),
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

  Future<void> _importClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      SmartDialog.showToast('剪贴板没有可识别的文本');
      return;
    }
    final entries = HikerCloudPasteService.extractEntries(text);
    if (entries.length > 1) {
      if (!mounted) return;
      final selected = await _showImportSelection<HikerCloudPasteEntry>(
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
      if (!mounted || selected == null) return;
      if (selected.isEmpty) {
        SmartDialog.showToast('请至少选择一个小程序');
        return;
      }
      await _importSelectedCloudEntries(selected);
      return;
    }
    final preview = await controller.importService.previewText(text);
    if (!mounted) return;
    if (preview.rules.length == 1) {
      final rule = preview.rules.single;
      final accepted = await showHikerConfirmDialog(
        context,
        title: '温馨提示',
        content: '检测到小程序：${rule.displayTitle}\n是否立即导入并编辑？',
        confirmText: '立即导入',
      );
      if (!mounted || !accepted) return;
      await _openEditorDraft(rule);
      return;
    }
    if (preview.error != null) {
      SmartDialog.showToast(preview.error!);
      return;
    }
    if (preview.rules.length > 1) {
      final selected = await _showImportSelection<HikerRule>(
        entries: [
          for (final rule in preview.rules)
            _ImportSelectionEntry(
              value: rule,
              title: rule.displayTitle,
              subtitle: _ruleImportSubtitle(rule),
              existing: controller.store.rule(rule.title) != null,
            ),
        ],
        heading: '检测到 ${preview.rules.length} 个小程序',
        description: '可选择一个进入编辑，或批量导入',
      );
      if (!mounted || selected == null) return;
      if (selected.isEmpty) {
        SmartDialog.showToast('请至少选择一个小程序');
        return;
      }
      await _importSelectedRules(selected);
      return;
    }
    final result = await controller.importText(text);
    if (!mounted) return;
    _showResult(result);
  }

  Future<void> _importSelectedCloudEntries(
    List<HikerCloudPasteEntry> entries,
  ) async {
    if (entries.length == 1) {
      final preview = await controller.importService.previewText(
        entries.single.token,
      );
      if (!mounted) return;
      if (preview.error != null) {
        SmartDialog.showToast(preview.error!);
        return;
      }
      if (preview.rules.length == 1) {
        await _openEditorDraft(preview.rules.single);
        return;
      }
    }
    final result = await controller.importCloudEntries(entries);
    if (!mounted) return;
    _showResult(result);
  }

  Future<void> _importSelectedRules(List<HikerRule> rules) async {
    if (rules.length == 1) {
      await _openEditorDraft(rules.single);
      return;
    }
    final result = await controller.importRules(rules);
    if (!mounted) return;
    _showResult(result);
  }

  Future<List<T>?> _showImportSelection<T>({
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

  String _ruleImportSubtitle(HikerRule rule) {
    final details = <String>[
      if (rule.author.trim().isNotEmpty) rule.author.trim(),
      if (rule.version > 0) 'v${rule.version}',
      if (rule.group.trim().isNotEmpty) rule.group.trim(),
    ];
    return details.join(' · ');
  }

  Future<void> _importFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.any,
    );
    final path = picked?.path;
    if (path == null || path.isEmpty) return;
    final result = await controller.importService.importFile(File(path));
    if (result.success) await controller.load();
    _showResult(result);
  }

  Future<void> _importUrl() async {
    final url = await showHikerInputDialog(
      context,
      title: '从链接导入',
      hint: 'https://example.com/rules.json',
      confirmText: '导入',
    );
    if (url == null || url.isEmpty) return;
    final result = await controller.importUrl(url);
    _showResult(result);
  }

  Future<void> _showMore() async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          ListTile(
            leading: const Icon(Icons.folder_copy_outlined),
            title: const Text('分组管理'),
            subtitle: const Text('调整分组顺序、重命名或删除分组'),
            onTap: () => Navigator.pop(context, 'groups'),
          ),
          ListTile(
            leading: const Icon(Icons.checklist),
            title: const Text('批量管理当前列表'),
            subtitle: const Text('置顶、置底、移动分组、清理缓存或删除'),
            onTap: () => Navigator.pop(context, 'batch'),
          ),
          ListTile(
            leading: const Icon(Icons.reorder),
            title: const Text('调整当前列表顺序'),
            subtitle: const Text('建议先选择分组，再拖动调整组内顺序'),
            onTap: () => Navigator.pop(context, 'sort'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('从链接导入'),
            onTap: () => Navigator.pop(context, 'url'),
          ),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('开发者手册'),
            onTap: () => Navigator.pop(context, 'manual'),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('刷新规则库'),
            onTap: () => Navigator.pop(context, 'refresh'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'groups') {
      await _manageGroups();
      return;
    }
    if (action == 'batch') {
      _enterSelectionMode();
      return;
    }
    if (action == 'sort') {
      _enterSortingMode();
      return;
    }
    if (action == 'url') await _importUrl();
    if (action == 'manual') {
      await Get.toNamed(AppPages.hikerDeveloperManual);
    }
    if (action == 'refresh') await controller.load();
  }

  Future<void> _copyToken(HikerRule rule) async {
    await Clipboard.setData(
      ClipboardData(
        text: HikerExportService(controller.store).exportToken(rule),
      ),
    );
    SmartDialog.showToast('分享口令已复制');
  }

  Future<void> _copyCloudToken(HikerRule rule) async {
    if (!mounted) return;
    final provider = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final item in HikerCloudPasteService.providers)
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: Text(item.name),
              subtitle: item.name == HikerCloudPasteService.defaultProviderName
                  ? const Text('默认，推荐')
                  : null,
              onTap: () => Navigator.pop(context, item.name),
            ),
        ],
      ),
    );
    if (!mounted || provider == null) return;
    SmartDialog.showLoading(msg: '正在上传到 $provider');
    var message = '';
    try {
      final token = HikerExportService(controller.store).exportToken(rule);
      final cloudToken = await HikerCloudPasteService().sharePaste(
        token,
        provider: provider,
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

  Future<void> _exportPackage(HikerRule rule) async {
    final bytes = HikerExportService(controller.store).exportPackage(rule);
    final name = '${HikerPaths.safeSegment(rule.title)}.hk小程序.zip';
    final uri = await FilePicker.saveFile(
      fileName: name,
      bytes: PlatformUtils.isDesktop ? Uint8List(0) : bytes,
    );
    if (uri == null) return;
    if (PlatformUtils.isDesktop) {
      await File(uri.toFilePath()).writeAsBytes(bytes, flush: true);
    }
    SmartDialog.showToast('小程序包已导出');
  }

  void _showResult(HikerImportResult result) {
    if (!result.success) {
      SmartDialog.showToast(result.error ?? '导入失败');
      return;
    }
    final warnings = result.warnings.isEmpty
        ? ''
        : '，${result.warnings.length} 条警告';
    SmartDialog.showToast(
      '已导入 ${result.imported} 个，覆盖 ${result.overwritten} 个'
      '，跳过 ${result.skipped} 个$warnings',
    );
  }

  Future<void> _showRuleActions(HikerRule rule) async {
    final favorite = controller.store.isFavorite(rule.title);
    final action = await showHikerDraggableBottomSheet<String>(
      context: context,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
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
            leading: Icon(
              favorite ? Icons.star : Icons.star_border,
            ),
            title: Text(favorite ? '取消收藏' : '收藏'),
            onTap: () => Navigator.pop(
              context,
              favorite ? 'unfavorite' : 'favorite',
            ),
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
      case 'favorite':
      case 'unfavorite':
        await controller.toggleFavorite(rule.title);
        setState(() {});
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

  Future<void> _manageGroups() async {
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

  void _exitSortingMode() {
    setState(() {
      _sortingMode = false;
      _sortedRules = null;
    });
  }

  void _reorderRules(
    List<HikerRule> rules,
    int oldIndex,
    int newIndex,
  ) {
    final next = [...rules];
    final value = next.removeAt(oldIndex);
    next.insert(newIndex, value);
    setState(() => _sortedRules = next);
    unawaited(controller.reorderVisible(next.map((rule) => rule.title)));
  }

  Future<void> _moveSelectedToTop() async {
    await controller.moveManyToTop(_selectedRules);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast('已移到分组顶部');
  }

  Future<void> _moveSelectedToBottom() async {
    await controller.moveManyToBottom(_selectedRules);
    if (!mounted) return;
    _exitSelectionMode();
    SmartDialog.showToast('已移到分组底部');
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
    await showHikerAdaptiveBottomSheet<void>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Text(
            rule.displayTitle,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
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
    setState(() {});
  }

  Future<void> _openEditorDraft(HikerRule rule) async {
    final result = await Get.toNamed(
      AppPages.hikerRuleEdit,
      arguments: {'draft': HikerRuleDraft.fromRule(rule)},
    );
    final saved = result is HikerRule ? result : null;
    if (!mounted || saved == null) return;
    await controller.load();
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

class _RuleTile extends StatelessWidget {
  const _RuleTile({
    super.key,
    required this.rule,
    required this.favorite,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.selectionMode = false,
    this.reorderIndex,
  });

  final HikerRule rule;
  final bool favorite;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selectionMode;
  final int? reorderIndex;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.65)
          : colors.surfaceContainerHighest.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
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
              _RuleIcon(icon: rule.icon),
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
              if (favorite)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(Icons.star, size: 17, color: Colors.amber),
                ),
              if (reorderIndex != null)
                ReorderableDragStartListener(
                  index: reorderIndex!,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 10),
                    child: Icon(Icons.drag_handle),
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

class _RuleIcon extends StatelessWidget {
  const _RuleIcon({required this.icon});

  final String icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (icon.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          icon,
          width: 42,
          height: 42,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(colors),
        ),
      );
    }
    if (icon.startsWith('#')) {
      final color = _parseColor(icon) ?? colors.primary;
      return Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.extension, color: color, size: 23),
      );
    }
    return _fallback(colors);
  }

  Widget _fallback(ColorScheme colors) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(Icons.extension, color: colors.primary, size: 23),
    );
  }

  static Color? _parseColor(String value) {
    final hex = value.replaceFirst('#', '');
    if (hex.length != 8) return null;
    return Color(int.tryParse(hex, radix: 16) ?? 0);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.onClipboard,
    required this.onFile,
    required this.onUrl,
  });

  final VoidCallback onClipboard;
  final VoidCallback onFile;
  final VoidCallback onUrl;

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
              '支持剪贴板口令、规则文件、链接和 .hk小程序.zip',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onClipboard,
              icon: const Icon(Icons.content_paste_go),
              label: const Text('从剪贴板导入'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                TextButton(onPressed: onFile, child: const Text('选择文件')),
                TextButton(onPressed: onUrl, child: const Text('输入链接')),
              ],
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
