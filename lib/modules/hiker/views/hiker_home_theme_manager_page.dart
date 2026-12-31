import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_theme_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_edit_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_preview.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_theme_share_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_theme_module_card.dart';
import 'package:yuanying/utils/platform_utils.dart';

class HikerHomeThemeManagerResult {
  const HikerHomeThemeManagerResult({
    required this.theme,
    required this.apply,
  });

  final HikerHomeTheme theme;
  final bool apply;
}

class HikerHomeThemeManagerPage extends StatefulWidget {
  const HikerHomeThemeManagerPage({
    super.key,
    required this.store,
    required this.activeThemeId,
  });

  final HikerWorkspaceStore store;
  final String activeThemeId;

  @override
  State<HikerHomeThemeManagerPage> createState() =>
      _HikerHomeThemeManagerPageState();
}

class _HikerHomeThemeManagerPageState extends State<HikerHomeThemeManagerPage> {
  List<HikerHomeTheme> get themes => widget.store.allThemes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return HikerInteractionTheme(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('首页主题'),
          actions: [
            IconButton(
              tooltip: '从剪贴板导入',
              onPressed: _importFromClipboard,
              icon: const Icon(Icons.content_paste_go_outlined),
            ),
            IconButton(
              tooltip: '从文件导入',
              onPressed: _importFromFile,
              icon: const Icon(Icons.file_open_outlined),
            ),
            IconButton(
              tooltip: '新建主题',
              onPressed: _createTheme,
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: ValueListenableBuilder<int>(
          valueListenable: widget.store.revision,
          builder: (context, _, _) {
            final list = themes;
            final active = list
                .where((theme) => theme.id == widget.activeThemeId)
                .firstOrNull;
            final library = active == null
                ? list
                : list.where((theme) => theme.id != active.id).toList();
            return ListView(
              key: const PageStorageKey('hiker-home-theme-manager'),
              padding: EdgeInsets.fromLTRB(
                12,
                6,
                12,
                MainBottomBarInsets.standaloneContentPadding(context),
              ),
              children: [
                if (active != null)
                  _CurrentThemeCard(
                    theme: active,
                    onPreview: () => _preview(active),
                    onEdit: () => _edit(active),
                    menuItems: _themeMenuItems(active, true),
                    onAction: (action) => _handleAction(action, active),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 15, 4, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '主题库',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        '${library.length} 个',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (library.isEmpty)
                  _LibraryEmptyState(colors: colors)
                else
                  for (var index = 0; index < library.length; index++) ...[
                    if (index > 0) const SizedBox(height: 8),
                    _ThemeLibraryTile(
                      theme: library[index],
                      onPreview: () => _preview(library[index]),
                      menuItems: _themeMenuItems(library[index], false),
                      onAction: (action) =>
                          _handleAction(action, library[index]),
                    ),
                  ],
                const SizedBox(height: 16),
                Center(
                  child: TextButton.icon(
                    onPressed: _restoreDefault,
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: const Text('重置当前主题的页面和设置'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<PopupMenuItem<String>> _themeMenuItems(
    HikerHomeTheme theme,
    bool active,
  ) {
    return [
      _themeMenuItem('preview', Icons.visibility_outlined, '预览'),
      if (!active) _themeMenuItem('apply', Icons.check_circle_outline, '应用'),
      _themeMenuItem('edit', Icons.edit_outlined, '编辑'),
      _themeMenuItem('rename', Icons.drive_file_rename_outline, '重命名'),
      _themeMenuItem('share', Icons.ios_share_rounded, '分享 / 导出'),
      if (!active && !theme.builtIn)
        _themeMenuItem('delete', Icons.delete_outline, '删除'),
    ];
  }

  PopupMenuItem<String> _themeMenuItem(
    String value,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Text(label),
        ],
      ),
    );
  }

  Future<void> _handleAction(String action, HikerHomeTheme theme) async {
    switch (action) {
      case 'preview':
        _preview(theme);
      case 'apply':
        _apply(theme);
      case 'edit':
        await _edit(theme);
      case 'rename':
        await _rename(theme);
      case 'share':
        await _showExport(theme);
      case 'delete':
        await _delete(theme);
    }
  }

  void _preview(HikerHomeTheme theme) {
    Navigator.pop(
      context,
      HikerHomeThemeManagerResult(theme: theme, apply: false),
    );
  }

  void _apply(HikerHomeTheme theme) {
    Navigator.pop(
      context,
      HikerHomeThemeManagerResult(theme: theme, apply: true),
    );
  }

  Future<void> _createTheme() async {
    final name = await _askName(
      '新建主题',
      '新主题',
      occupiedNames: themes.map((theme) => theme.name).toSet(),
    );
    if (name == null || !mounted) return;
    final now = DateTime.now();
    await widget.store.upsertTheme(
      HikerHomeTheme.empty(
        id: 'theme_${now.microsecondsSinceEpoch}',
        name: name,
        orderIndex: widget.store.nextThemeOrder(),
      ),
    );
  }

  Future<void> _rename(HikerHomeTheme theme) async {
    final name = await _askName(
      '重命名主题',
      theme.name,
      occupiedNames: themes
          .where((item) => item.id != theme.id)
          .map((item) => item.name)
          .toSet(),
    );
    if (name == null || !mounted || name == theme.name) return;
    await widget.store.upsertTheme(
      theme.copyWith(name: name, updatedAt: DateTime.now()),
    );
  }

  Future<void> _edit(HikerHomeTheme theme) async {
    final edited = await Get.to<HikerHomeTheme>(
      () => HikerHomeThemeEditPage(
        theme: theme,
        occupiedNames: themes
            .where((item) => item.id != theme.id)
            .map((item) => item.name)
            .toSet(),
      ),
    );
    if (edited == null || !mounted) return;
    await widget.store.upsertTheme(edited);
    if (edited.id == widget.activeThemeId) {
      _apply(edited);
    }
  }

  Future<void> _delete(HikerHomeTheme theme) async {
    if (theme.id == widget.activeThemeId || theme.builtIn) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('删除主题'),
        content: Text('确定删除「${theme.name}」？不会影响小程序规则、收藏和历史。'),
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
    if (confirmed == true) {
      await widget.store.deleteTheme(theme.id);
    }
  }

  Future<void> _restoreDefault() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('重置当前主题'),
        content: const Text(
          '只重置当前主题的页面元素和设置，其它主题、小程序规则和用户数据不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.store.restoreDefaultTheme();
    _apply(widget.store.activeTheme);
  }

  Future<void> _showExport(HikerHomeTheme theme) async {
    await showHikerThemeShareSheet(
      context: context,
      theme: theme,
      onCopy: _copyThemeShareTarget,
      onExportFile: _exportThemeShareFile,
      onUploadCloud: _uploadThemeCloudTarget,
    );
  }

  Future<void> _copyThemeShareTarget(HikerThemeShareTarget target) async {
    await Clipboard.setData(ClipboardData(text: target.token));
    if (mounted) {
      _toast(target.isTheme ? '主题口令已复制' : '模块口令已复制');
    }
  }

  Future<void> _exportThemeShareFile(HikerThemeShareTarget target) async {
    final bytes = Uint8List.fromList(utf8.encode(target.token));
    final uri = await FilePicker.saveFile(
      fileName: target.fileName,
      bytes: PlatformUtils.isDesktop ? Uint8List(0) : bytes,
    );
    if (uri == null) return;
    if (PlatformUtils.isDesktop) {
      await File(uri.toFilePath()).writeAsBytes(bytes, flush: true);
    }
    if (mounted) {
      _toast(target.isTheme ? '主题已导出为 .hiker 文件' : '模块已导出为 .hiker 文件');
    }
  }

  Future<void> _uploadThemeCloudTarget(
    HikerThemeShareTarget target,
    HikerCloudPasteProvider provider,
  ) async {
    showHikerLoading('正在上传到 ${provider.name}');
    var message = '';
    try {
      final cloudUrl = await HikerCloudPasteService().sharePaste(
        target.token,
        provider: provider.name,
      );
      if (cloudUrl.startsWith('error:')) {
        message = cloudUrl.substring('error:'.length);
      } else if (cloudUrl.trim().isEmpty) {
        message = '${provider.name}没有返回口令';
      } else {
        final copied = target.cloudClipboardText(cloudUrl);
        await Clipboard.setData(ClipboardData(text: copied));
        final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
        message = clipboard?.text == copied
            ? '云口令已复制（${provider.name}）'
            : '云口令已生成，但写入系统剪贴板失败';
      }
    } on Object catch (error) {
      message = '云口令上传失败：$error';
    } finally {
      await hideHikerLoading();
    }
    if (message.isNotEmpty && mounted) _toast(message);
  }

  Future<void> _importFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('剪贴板没有主题内容');
      return;
    }
    await _importText(text);
  }

  Future<void> _importFromFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const <String>['json', 'js', 'txt', 'hiker'],
    );
    final path = picked?.path;
    if (path == null) return;
    final text = await File(path).readAsString();
    await _importText(text);
  }

  Future<void> _importText(String text) async {
    try {
      var input = text.trim();
      if (HikerHomeThemeCodec.containsCloudPaste(input)) {
        final marker = input.indexOf('￥sharePaste￥');
        final cloud = input.substring(marker + '￥sharePaste￥'.length).trim();
        final expanded = await HikerCloudPasteService().parsePaste(cloud);
        if (expanded.startsWith('error:')) {
          throw HikerHomeThemeImportException(
            expanded.substring('error:'.length),
          );
        }
        input = expanded;
      }
      if (HikerHomeThemeCodec.isSingleShare(input)) {
        final module = HikerHomeThemeCodec.decodeSingleModule(input);
        await _importSingle(module);
        return;
      }
      final imported = HikerHomeThemeCodec.decode(input);
      if (imported.length == 1 &&
          input.contains(HikerHomeThemeCodec.themeMarker)) {
        await _confirmThemeImport(imported.single);
        return;
      }
      for (final theme in imported) {
        final name = _uniqueThemeName(theme.name);
        await widget.store.upsertTheme(
          theme.copyWith(
            id: 'theme_${DateTime.now().microsecondsSinceEpoch}',
            name: name,
            builtIn: false,
            orderIndex: widget.store.nextThemeOrder(),
            updatedAt: DateTime.now(),
          ),
        );
      }
      if (mounted) _toast('已导入 ${imported.length} 个主题');
    } on HikerHomeThemeImportException catch (error) {
      _toast(error.message);
    } catch (error) {
      _toast('主题导入失败：$error');
    }
  }

  Future<void> _confirmThemeImport(HikerHomeTheme imported) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('导入首页主题'),
        content: Text(
          '主题：${imported.name}\n'
          '元素：${imported.modules.length} 个\n'
          '分享时间：${imported.toHikerShareData()['Date']}',
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        actions: [
          SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('hiker-theme-import-cancel'),
                        onPressed: () => Navigator.pop(context, 'cancel'),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('hiker-theme-import-preview'),
                        onPressed: () => Navigator.pop(context, 'preview'),
                        child: const Text('主题预览'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('hiker-theme-import-save'),
                        onPressed: () => Navigator.pop(context, 'save'),
                        child: const Text('保存配置'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('hiker-theme-import-apply'),
                        onPressed: () => Navigator.pop(context, 'apply'),
                        child: const Text('保存并应用'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!mounted || mode == null || mode == 'cancel') return;
    if (mode == 'preview') {
      _preview(imported);
      return;
    }
    final name = await _askName(
      '保存主题',
      imported.name,
      occupiedNames: themes.map((theme) => theme.name).toSet(),
      allowExisting: true,
    );
    if (name == null || !mounted) return;
    final existing = themes.where((theme) => theme.name == name).firstOrNull;
    if (existing != null) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          constraints: Style.dialogMaxWidthConstraints,
          shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
          title: const Text('覆盖已有主题？'),
          content: Text('主题「$name」已存在，是否用导入内容覆盖？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('覆盖'),
            ),
          ],
        ),
      );
      if (overwrite != true || !mounted) return;
    }
    final now = DateTime.now();
    final saved = imported.copyWith(
      id: existing?.id ?? 'theme_${now.microsecondsSinceEpoch}',
      name: name,
      builtIn: existing?.builtIn ?? false,
      orderIndex: existing?.orderIndex ?? widget.store.nextThemeOrder(),
      updatedAt: now,
    );
    await widget.store.upsertTheme(saved);
    if (!mounted) return;
    if (mode == 'apply') {
      _apply(saved);
    } else {
      _toast('主题已保存');
    }
  }

  Future<void> _importSingle(HikerHomeModule module) async {
    final target = await showHikerAdaptiveBottomSheet<HikerHomeTheme>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('导入单项元素：选择目标主题')),
          for (final theme in themes)
            ListTile(
              leading: Icon(
                theme.id == widget.activeThemeId
                    ? Icons.check_circle
                    : Icons.circle_outlined,
              ),
              title: Text(theme.name),
              subtitle: Text('${theme.modules.length} 个元素'),
              onTap: () => Navigator.pop(context, theme),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final positions = await showHikerAdaptiveBottomSheet<int>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('选择插入位置')),
          for (var index = 0; index <= target.modules.length; index++)
            ListTile(
              title: Text(
                index == 0 ? '最前面' : '「${target.modules[index - 1].name}」之后',
              ),
              onTap: () => Navigator.pop(context, index),
            ),
        ],
      ),
    );
    if (positions == null || !mounted) return;
    final name = await _askElementName(module.name, target.modules);
    if (name == null || !mounted) return;
    final inserted = module.copyWith(name: name);
    final modules = List<HikerHomeModule>.of(target.modules)
      ..insert(positions, inserted);
    final updated = target.copyWith(
      modules: List<HikerHomeModule>.unmodifiable(modules),
      updatedAt: DateTime.now(),
    );
    await widget.store.upsertTheme(updated);
    if (!mounted) return;
    if (target.id == widget.activeThemeId) {
      _apply(updated);
    } else {
      _toast('已导入到「${target.name}」');
    }
  }

  Future<String?> _askElementName(
    String initial,
    List<HikerHomeModule> modules,
  ) {
    return showDialog<String>(
      context: context,
      builder: (context) => _ThemeTextDialog(
        title: '元素 ID 名称',
        initial: initial,
        hint: '中文、英文、数字、下划线',
        fieldKey: const ValueKey('hiker-theme-import-element-name'),
        validator: (name) =>
            HikerHomeTheme.validateModuleName(name, roots: modules),
      ),
    );
  }

  String _uniqueThemeName(String desired) {
    final occupied = themes.map((theme) => theme.name).toSet();
    if (!occupied.contains(desired)) return desired;
    var index = 2;
    while (occupied.contains('$desired $index')) {
      index++;
    }
    return '$desired $index';
  }

  Future<String?> _askName(
    String title,
    String initial, {
    Set<String> occupiedNames = const <String>{},
    bool allowExisting = false,
  }) {
    return showDialog<String>(
      context: context,
      builder: (context) => _ThemeTextDialog(
        title: title,
        initial: initial,
        hint: '25 个字符以内',
        fieldKey: const ValueKey('hiker-theme-name-input'),
        validator: (value) {
          if (value.isEmpty || value.length > 25) return '请输入 1–25 个字符';
          if (!allowExisting && occupiedNames.contains(value)) {
            return '已存在该主题名';
          }
          return null;
        },
      ),
    );
  }

  void _toast(String message) {
    if (mounted) showHikerToast(message);
  }
}

class _CurrentThemeCard extends StatelessWidget {
  const _CurrentThemeCard({
    required this.theme,
    required this.onPreview,
    required this.onEdit,
    required this.menuItems,
    required this.onAction,
  });

  final HikerHomeTheme theme;
  final VoidCallback onPreview;
  final VoidCallback onEdit;
  final List<PopupMenuItem<String>> menuItems;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('hiker-theme-current-card-surface'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: Style.mdRadius,
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark
                  ? 0.24
                  : 0.07,
            ),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              height: 138,
              child: HikerHomeThemePreview(
                key: const ValueKey('hiker-theme-current-preview'),
                theme: theme,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '正在使用',
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    theme.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${theme.modules.length} 个模块 · '
                    '${theme.builtIn ? '内置' : '自定义'}',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: onEdit,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                        ),
                        child: const Text('编辑主题'),
                      ),
                      FilledButton.tonal(
                        onPressed: onPreview,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: const Text('预览'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: '当前主题操作',
                        padding: EdgeInsets.zero,
                        onSelected: onAction,
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 22,
                          color: colors.onSurfaceVariant,
                        ),
                        itemBuilder: (context) => menuItems,
                      ),
                    ],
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

class _ThemeLibraryTile extends StatelessWidget {
  const _ThemeLibraryTile({
    required this.theme,
    required this.onPreview,
    required this.menuItems,
    required this.onAction,
  });

  final HikerHomeTheme theme;
  final VoidCallback onPreview;
  final List<PopupMenuItem<String>> menuItems;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tags = _themeTags(theme);
    return Material(
      key: ValueKey('hiker-theme-library-surface-${theme.id}'),
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: Style.mdRadius,
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPreview,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                height: 74,
                child: HikerHomeThemePreview(theme: theme),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      theme.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${theme.modules.length} 个模块'
                      '${theme.builtIn ? ' · 内置' : ''}',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                    if (tags.isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final tag in tags)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                child: Text(
                                  tag,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 9.5,
                                    height: 1.15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '主题操作',
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
                onSelected: onAction,
                itemBuilder: (context) => menuItems,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryEmptyState extends StatelessWidget {
  const _LibraryEmptyState({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Icon(
            Icons.palette_outlined,
            size: 34,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            '还没有其他主题',
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

List<String> _themeTags(HikerHomeTheme theme) {
  final result = <String>[];
  for (final module in theme.modules) {
    if (!module.status) continue;
    final label = hikerThemeModuleCategory(module);
    if (!result.contains(label)) result.add(label);
    if (result.length == 2) break;
  }
  return result;
}

class _ThemeTextDialog extends StatefulWidget {
  const _ThemeTextDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.fieldKey,
    required this.validator,
  });

  final String title;
  final String initial;
  final String hint;
  final Key fieldKey;
  final String? Function(String value) validator;

  @override
  State<_ThemeTextDialog> createState() => _ThemeTextDialogState();
}

class _ThemeTextDialogState extends State<_ThemeTextDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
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
      title: Text(widget.title),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        autofocus: true,
        maxLength: 25,
        decoration: InputDecoration(hintText: widget.hint, errorText: _error),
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
