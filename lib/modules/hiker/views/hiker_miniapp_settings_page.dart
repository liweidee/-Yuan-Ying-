import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_import_request.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_edit_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_manager_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_script_service.dart';
import 'package:yuanying/utils/platform_utils.dart';

/// 小程序设置页：集中展示全局入口与低频维护，管理操作复用小程序管理面板。
class HikerMiniProgramSettingsPage extends StatefulWidget {
  const HikerMiniProgramSettingsPage({super.key});

  @override
  State<HikerMiniProgramSettingsPage> createState() =>
      _HikerMiniProgramSettingsPageState();
}

class _HikerMiniProgramSettingsPageState
    extends State<HikerMiniProgramSettingsPage> {
  late final HikerController _controller;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    final store = Get.find<HikerRuleStore>();
    _controller = Get.isRegistered<HikerController>()
        ? Get.find<HikerController>()
        : Get.put(HikerController(store));
    if (_controller.rules.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadRules());
    }
  }

  Future<void> _loadRules() async {
    await _controller.load();
    if (mounted) setState(() {});
  }

  Future<void> _refreshRules() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await _controller.load();
    if (!mounted) return;
    setState(() => _refreshing = false);
    SmartDialog.showToast('已刷新规则库');
  }

  Future<void> _runImport(HikerImportSource source) async {
    HikerImportHandoff? handoff;
    await runHikerImportRequest(
      context,
      _controller,
      HikerImportRequest(source: source),
      onHandoff: (value) => handoff = value,
    );
    if (!mounted) return;
    if (handoff != null) {
      Navigator.of(context).pop(handoff);
      return;
    }
    setState(() {});
  }

  Future<void> _openThemeManager() async {
    final workspace = Get.isRegistered<HikerWorkspaceController>()
        ? Get.find<HikerWorkspaceController>()
        : null;
    final store = Get.isRegistered<HikerWorkspaceStore>()
        ? Get.find<HikerWorkspaceStore>()
        : null;
    if (workspace == null || store == null) {
      SmartDialog.showToast('主题管理需要从小程序工作台进入');
      return;
    }
    final result = await Navigator.of(context)
        .push<HikerHomeThemeManagerResult>(
          MaterialPageRoute(
            builder: (_) => HikerHomeThemeManagerPage(
              store: store,
              activeThemeId: workspace.activeTheme.value.id,
            ),
          ),
        );
    if (!mounted || result == null) return;
    if (result.apply) {
      await workspace.applyTheme(result.theme);
    } else {
      workspace
        ..setThemePreview(result.theme)
        ..selectTab(HikerWorkspaceController.homeTabId);
    }
    if (mounted) setState(() {});
  }

  Future<void> _editCurrentTheme() async {
    final workspace = Get.isRegistered<HikerWorkspaceController>()
        ? Get.find<HikerWorkspaceController>()
        : null;
    if (workspace == null) {
      SmartDialog.showToast('主题编辑需要从小程序工作台进入');
      return;
    }
    final edited = await Navigator.of(context).push<HikerHomeTheme>(
      MaterialPageRoute(
        builder: (_) => HikerHomeThemeEditPage(
          theme: workspace.displayedTheme,
        ),
      ),
    );
    if (!mounted || edited == null) return;
    await workspace.applyTheme(edited);
    if (mounted) setState(() {});
  }

  Future<void> _copyHikerDirectory() async {
    final directory = _controller.store.paths.root.path;
    await Clipboard.setData(ClipboardData(text: directory));
    if (mounted) SmartDialog.showToast('已复制 Hiker 本地目录');
  }

  Future<void> _clearCaches() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('清理缓存'),
        content: const Text(
          '将清理全部小程序的运行数据、临时缓存与图片缓存。'
          '不会删除小程序规则和依赖文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清理'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final titles = _controller.store.allRules
        .map((rule) => rule.title)
        .toList(growable: false);
    await _controller.clearData(titles);
    _deleteDirectoryChildren(_controller.store.paths.cache);
    await HikerImageRequestCache.clearDiskCache();
    if (!mounted) return;
    setState(() {});
    SmartDialog.showToast('运行缓存与图片缓存已清理');
  }

  static void _deleteDirectoryChildren(Directory directory) {
    if (!directory.existsSync()) return;
    try {
      for (final entity in directory.listSync(followLinks: false)) {
        try {
          entity.deleteSync(recursive: true);
        } catch (_) {
          // 被占用的单个缓存文件跳过，避免整个清理失败。
        }
      }
    } catch (_) {
      // 目录不可访问时忽略。
    }
  }

  Future<void> _showModuleInfo() async {
    final root = _controller.store.paths.root.path;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('小程序模块信息'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _infoRow('兼容版本', '海阔视界 883'),
              _infoRow('Windows / Android 内核', 'qjs_ultra'),
              _infoRow('iOS / macOS 内核', 'flutter_js（JavaScriptCore）'),
              _infoRow('规则数量', '${_controller.rules.length}'),
              _infoRow('分组数量', '${_controller.store.groups.length}'),
              _infoRow('沙盒目录', root),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  static Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rootPath = _controller.store.paths.root.path;
    return Scaffold(
      appBar: AppBar(title: const Text('小程序设置')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _SectionTitle(
              '导入与更新',
              first: true,
              trailing: '管理弹窗顶部保留剪贴板与文件快捷入口',
            ),
            _SettingsCard(
              child: Column(
                children: [
                  _SettingTile(
                    icon: Icons.content_paste_go_outlined,
                    color: colors.primary,
                    title: '从剪贴板导入',
                    subtitle: '粘贴小程序口令或 JSON 合集',
                    onTap: () => _runImport(HikerImportSource.clipboard),
                  ),
                  _SettingTile(
                    icon: Icons.file_open_outlined,
                    color: const Color(0xFFBA6B2B),
                    title: '从文件导入',
                    subtitle: '支持 JSON、ZIP、hkzip 格式',
                    onTap: () => _runImport(HikerImportSource.file),
                  ),
                  _SettingTile(
                    icon: Icons.link_rounded,
                    color: const Color(0xFF2D806A),
                    title: '从链接导入合集',
                    subtitle: '下载 JSON/ZIP 合集并单次导入',
                    onTap: () => _runImport(HikerImportSource.link),
                  ),
                  _SettingTile(
                    icon: Icons.refresh_rounded,
                    color: const Color(0xFF6853A7),
                    title: '刷新规则库',
                    subtitle: '重新载入本地规则与分组数据',
                    trailing: _refreshing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: _refreshRules,
                  ),
                ],
              ),
            ),
            const _SectionTitle('首页与外观', trailing: '沿用首页主题能力'),
            _SettingsCard(
              child: Column(
                children: [
                  _SettingTile(
                    icon: Icons.palette_outlined,
                    color: colors.primary,
                    title: '首页主题管理',
                    subtitle:
                        '当前：${Get.isRegistered<HikerWorkspaceController>() ? Get.find<HikerWorkspaceController>().activeTheme.value.name : '默认主题'}',
                    onTap: _openThemeManager,
                  ),
                  _SettingTile(
                    icon: Icons.edit_outlined,
                    color: const Color(0xFFBA6B2B),
                    title: '编辑当前主题',
                    subtitle: '调整页面模块、标签组与全局变量',
                    onTap: _editCurrentTheme,
                  ),
                ],
              ),
            ),
            const _SectionTitle('存储与维护', trailing: 'Hiker 沙盒目录'),
            _SettingsCard(
              child: Column(
                children: [
                  _SettingTile(
                    icon: Icons.folder_open_outlined,
                    color: const Color(0xFF2D806A),
                    title: 'Hiker 本地目录',
                    subtitle: rootPath,
                    trailing: const Text(
                      '复制',
                      style: TextStyle(
                        color: Color(0xFF2F6D9D),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: _copyHikerDirectory,
                  ),
                  _SettingTile(
                    icon: Icons.delete_outline_rounded,
                    color: colors.error,
                    title: '清理缓存',
                    subtitle: '运行数据与图片缓存，不删除规则',
                    onTap: _clearCaches,
                  ),
                ],
              ),
            ),
            const _SectionTitle('开发者与帮助'),
            _SettingsCard(
              child: Column(
                children: [
                  _SettingTile(
                    icon: Icons.menu_book_outlined,
                    color: const Color(0xFF6853A7),
                    title: '开发者手册',
                    subtitle: '海阔视界规则语法与 JS API',
                    onTap: () => Get.toNamed(AppPages.hikerDeveloperManual),
                  ),
                  _SettingTile(
                    icon: Icons.info_outline_rounded,
                    color: colors.primary,
                    title: '小程序模块信息',
                    subtitle: '运行内核 qjs / flutter_js · 兼容版本 883',
                    onTap: _showModuleInfo,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                PlatformUtils.isDesktop
                    ? 'hiker://hksetting 进入本页 · setting / settingMore 进入应用设置'
                    : '支持 hiker://hksetting · setting / settingMore 进入应用设置',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(
    this.title, {
    this.trailing = '',
    this.first = false,
  });

  final String title;
  final String trailing;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 4 : 16, 4, 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.primary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (trailing.isNotEmpty) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                trailing,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: Style.mdRadius,
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: Style.mdRadius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: child,
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: Style.mdRadius,
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
          ],
        ),
      ),
    );
  }
}
