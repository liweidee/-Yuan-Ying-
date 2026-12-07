import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_export_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/platform_utils.dart';

class HikerPage extends StatefulWidget {
  const HikerPage({super.key, this.runtimeFactory});

  final HikerRuntimeService Function()? runtimeFactory;

  @override
  State<HikerPage> createState() => _HikerPageState();
}

class _HikerPageState extends State<HikerPage>
    with AutomaticKeepAliveClientMixin {
  late final HikerController controller;
  bool _storeAvailable = false;
  final searchController = TextEditingController();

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
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('小程序'),
        actions: [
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
          const SizedBox(width: 6),
        ],
      ),
      body: Obx(() {
        if (controller.loading.value && controller.rules.isEmpty) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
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
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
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
            _buildFilters(colors),
            Expanded(
              child: visible.isEmpty
                  ? const Center(child: Text('没有匹配的小程序'))
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        0,
                        12,
                        MainBottomBarInsets.contentPadding(context),
                      ),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final rule = visible[index];
                        return _RuleTile(
                          rule: rule,
                          favorite: controller.store.isFavorite(rule.title),
                          selected:
                              controller.selectedTitle.value == rule.title,
                          onTap: () async {
                            await controller.select(rule.title);
                            if (!mounted) return;
                            await Get.toNamed(
                              AppPages.hikerContent,
                              arguments: {
                                'rule': rule,
                                'runtime': widget.runtimeFactory?.call(),
                              },
                            );
                          },
                          onLongPress: () => _showRuleActions(rule),
                        );
                      },
                    ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildFilters(ColorScheme colors) {
    final groups = controller.store.groups.take(8).toList();
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          _filterChip(
            label: '全部',
            selected:
                controller.selectedGroup.value == null &&
                controller.selectedType.value == null,
            onSelected: () {
              controller
                ..setGroup(null)
                ..setType(null);
            },
          ),
          for (final group in groups)
            _filterChip(
              label: group,
              selected: controller.selectedGroup.value == group,
              onSelected: () {
                controller.setGroup(
                  controller.selectedGroup.value == group ? null : group,
                );
              },
            ),
          for (final type in const ['视频', '音乐', '小说', '漫画', '工具'])
            _filterChip(
              label: type,
              selected: controller.selectedType.value == type,
              onSelected: () {
                controller.setType(
                  controller.selectedType.value == type ? null : type,
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(label, maxLines: 1),
        selected: selected,
        onSelected: (_) => onSelected(),
        visualDensity: VisualDensity.compact,
        showCheckmark: false,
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
      final selected = await showModalBottomSheet<List<HikerCloudPasteEntry>>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => _CloudImportSheet(entries: entries),
      );
      if (!mounted || selected == null) return;
      if (selected.isEmpty) {
        SmartDialog.showToast('请至少选择一个小程序');
        return;
      }
      final result = await controller.importCloudEntries(selected);
      if (!mounted) return;
      _showResult(result);
      return;
    }
    final result = await controller.importText(text);
    if (!mounted) return;
    _showResult(result);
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
    final urlController = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('从链接导入'),
        content: ClearableTextField(
          controller: urlController,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://example.com/rules.json',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, urlController.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    urlController.dispose();
    if (url == null || url.isEmpty) return;
    final result = await controller.importUrl(url);
    _showResult(result);
  }

  Future<void> _showMore() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('从链接导入'),
              onTap: () => Navigator.pop(context, 'url'),
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('刷新规则库'),
              onTap: () => Navigator.pop(context, 'refresh'),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('复制当前小程序口令'),
              onTap: () => Navigator.pop(context, 'token'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('上传并复制云口令（NetCut）'),
              onTap: () => Navigator.pop(context, 'cloud_token'),
            ),
            ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: const Text('导出当前小程序包'),
              onTap: () => Navigator.pop(context, 'package'),
            ),
          ],
        ),
      ),
    );
    if (action == 'url') await _importUrl();
    if (action == 'refresh') await controller.load();
    if (action == 'token') await _copyCurrentToken();
    if (action == 'cloud_token') await _copyCurrentCloudToken();
    if (action == 'package') await _exportCurrentPackage();
  }

  HikerRule? get _selectedRule {
    final title = controller.selectedTitle.value;
    if (title == null) return null;
    return controller.rules.firstWhereOrNull((rule) => rule.title == title);
  }

  Future<void> _copyCurrentToken() async {
    final rule = _selectedRule;
    if (rule == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: HikerExportService(controller.store).exportToken(rule),
      ),
    );
    SmartDialog.showToast('分享口令已复制');
  }

  Future<void> _copyCurrentCloudToken() async {
    final rule = _selectedRule;
    if (rule == null) return;
    if (!mounted) return;
    final provider = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in HikerCloudPasteService.providers)
              ListTile(
                leading: const Icon(Icons.cloud_upload_outlined),
                title: Text(item.name),
                subtitle: item.name == '云剪贴板2' ? const Text('默认，推荐') : null,
                onTap: () => Navigator.pop(context, item.name),
              ),
          ],
        ),
      ),
    );
    if (!mounted || provider == null) return;
    final token = HikerExportService(controller.store).exportToken(rule);
    final cloudToken = await HikerCloudPasteService().sharePaste(
      token,
      provider: provider,
    );
    if (cloudToken.startsWith('error:')) {
      SmartDialog.showToast(cloudToken.substring('error:'.length));
      return;
    }
    await Clipboard.setData(ClipboardData(text: cloudToken));
    SmartDialog.showToast('云口令已复制（$provider）');
  }

  Future<void> _exportCurrentPackage() async {
    final rule = _selectedRule;
    if (rule == null) return;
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
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              leading: const Icon(Icons.archive_outlined),
              title: const Text('导出小程序包'),
              onTap: () => Navigator.pop(context, 'package'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('上传 NetCut 云口令'),
              onTap: () => Navigator.pop(context, 'cloud'),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                '删除',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'favorite':
      case 'unfavorite':
        await controller.toggleFavorite(rule.title);
        setState(() {});
      case 'rename':
        await _renameRule(rule);
      case 'group':
        await _moveRuleToGroup(rule);
      case 'package':
        await controller.select(rule.title);
        await _exportCurrentPackage();
      case 'cloud':
        await controller.select(rule.title);
        await _copyCurrentCloudToken();
      case 'delete':
        await _deleteRule(rule);
    }
  }

  Future<void> _renameRule(HikerRule rule) async {
    final editor = TextEditingController(text: rule.title);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名小程序'),
        content: ClearableTextField(
          controller: editor,
          autofocus: true,
          decoration: const InputDecoration(hintText: '新的小程序名称'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editor.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    editor.dispose();
    final title = next?.trim() ?? '';
    if (!mounted || title.isEmpty || title == rule.title) return;
    final success = await controller.rename(rule.title, title);
    if (!mounted) return;
    SmartDialog.showToast(success ? '已重命名' : '名称已存在或无效');
  }

  Future<void> _moveRuleToGroup(HikerRule rule) async {
    final editor = TextEditingController(text: rule.group);
    final group = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移动到分组'),
        content: ClearableTextField(
          controller: editor,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入分组名称，留空表示默认'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editor.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    editor.dispose();
    if (!mounted || group == null) return;
    await controller.moveToGroup(rule.title, group);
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

class _CloudImportSheet extends StatefulWidget {
  const _CloudImportSheet({required this.entries});

  final List<HikerCloudPasteEntry> entries;

  @override
  State<_CloudImportSheet> createState() => _CloudImportSheetState();
}

class _CloudImportSheetState extends State<_CloudImportSheet> {
  late final Set<int> selected = {
    for (var index = 0; index < widget.entries.length; index++) index,
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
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
                          '检测到 ${widget.entries.length} 个导入口令',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '选择要导入的小程序，可一次全部导入',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      selected
                        ..clear()
                        ..addAll(
                          Iterable<int>.generate(widget.entries.length),
                        );
                    }),
                    child: const Text('全选'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.entries.length,
                itemBuilder: (context, index) {
                  final entry = widget.entries[index];
                  return CheckboxListTile(
                    value: selected.contains(index),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        selected.add(index);
                      } else {
                        selected.remove(index);
                      }
                    }),
                    title: Text(
                      entry.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      entry.token,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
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
                      onPressed: () => Navigator.pop(
                        context,
                        [
                          for (
                            var index = 0;
                            index < widget.entries.length;
                            index++
                          )
                            if (selected.contains(index)) widget.entries[index],
                        ],
                      ),
                      child: Text('导入已选（${selected.length}）'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  const _RuleTile({
    required this.rule,
    required this.favorite,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final HikerRule rule;
  final bool favorite;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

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
              if (selected)
                Icon(Icons.check_circle, size: 18, color: colors.primary),
              if (favorite)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(Icons.star, size: 17, color: Colors.amber),
                ),
            ],
          ),
        ),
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
