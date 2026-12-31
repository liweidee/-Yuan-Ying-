// lib/modules/setting/views/site_config_page.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/setting/controllers/site_config_controller.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_config.dart';
import 'package:yuanying/t4/models/site.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/utils/permission_handler.dart';
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/utils/storage_utils.dart';
import 'package:yuanying/modules/setting/widgets/setting_text_styles.dart';

class SiteConfigPage extends StatelessWidget {
  const SiteConfigPage({super.key});

  static Map<String, dynamic>? _pendingConfigPackage;
  static String? _pendingFileName;
  static String? _pendingFilePath;

  @override
  Widget build(BuildContext context) {
    final controller = Get.put(SiteConfigController());
    final theme = Theme.of(context);
    final phonePushPreset = PhonePushPendingConfig.peek();
    if (phonePushPreset != null && ModalRoute.of(context)?.isCurrent == true) {
      PhonePushPendingConfig.consume();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        _showAddDialog(
          context,
          controller,
          initialName: phonePushPreset.$1,
          initialApi: phonePushPreset.$2,
        );
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('接口配置'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 24),
            tooltip: '更多操作',
            onSelected: (value) {
              switch (value) {
                case 'backup_clipboard':
                  _exportToClipboard(context, controller);
                  break;
                case 'backup_file':
                  _exportToFile(context, controller);
                  break;
                case 'import_package':
                  _showImportPackageDialog(context, controller);
                  break;
                case 'restore_manual':
                  _showManualRestoreDialog(context, controller);
                  break;
                case 'restore_clipboard':
                  _restoreFromClipboard(context, controller);
                  break;
                case 'restore_file':
                  _restoreFromFile(context, controller);
                  break;
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'backup_clipboard',
                child: Row(
                  children: [
                    Icon(Icons.copy, size: 18),
                    SizedBox(width: 8),
                    Text('备份所有接口（剪切板）'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'backup_file',
                child: Row(
                  children: [
                    Icon(Icons.save_alt, size: 18),
                    SizedBox(width: 8),
                    Text('备份所有接口（文件）'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'import_package',
                child: Row(
                  children: [
                    Icon(Icons.archive, size: 18),
                    SizedBox(width: 8),
                    Text('导入配置包'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'restore_manual',
                child: Row(
                  children: [
                    Icon(Icons.edit, size: 18),
                    SizedBox(width: 8),
                    Text('手动输入（恢复）'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'restore_clipboard',
                child: Row(
                  children: [
                    Icon(Icons.content_paste, size: 18),
                    SizedBox(width: 8),
                    Text('恢复所有接口（剪切板）'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'restore_file',
                child: Row(
                  children: [
                    Icon(Icons.folder_open, size: 18),
                    SizedBox(width: 8),
                    Text('恢复所有接口（文件）'),
                  ],
                ),
              ),
            ],
          ),
          IconButton(
            onPressed: () => _showAddDialog(context, controller),
            icon: const Icon(Icons.add, size: 28),
            padding: const EdgeInsets.all(8),
            splashRadius: 20,
            tooltip: '',
          ),
        ],
      ),
      body: Obx(() {
        if (controller.sites.isEmpty) {
          return _buildEmptyState(context, theme, controller);
        }
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(
            Style.safeSpace,
            Style.safeSpace,
            Style.safeSpace,
            MainBottomBarInsets.standaloneContentPadding(context),
          ),
          itemCount: controller.sites.length,
          separatorBuilder: (context, index) =>
              const SizedBox(height: Style.cardSpace),
          itemBuilder: (context, index) {
            final site = controller.sites[index];
            final isCurrent = controller.currentSiteKey.value == site.key;
            if (site.isManualConfig) {
              return _buildManualConfigCard(
                context: context,
                theme: theme,
                site: site,
                isCurrent: isCurrent,
                controller: controller,
              );
            }
            return _buildSiteCard(
              context: context,
              theme: theme,
              site: site,
              isCurrent: isCurrent,
              controller: controller,
            );
          },
        );
      }),
    );
  }

  // ========== 手动源配置卡片 ==========
  Widget _buildManualConfigCard({
    required BuildContext context,
    required ThemeData theme,
    required Site site,
    required bool isCurrent,
    required SiteConfigController controller,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: () async {
          await controller.switchSite(site.key);
          SmartDialog.showToast('已切换到 ${site.name}');
        },
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: Style.mdRadius,
            border: Border.all(
              color: isCurrent
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline.withOpacity(0.15),
              width: isCurrent ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: theme.shadowColor.withOpacity(0.08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? theme.colorScheme.primary.withOpacity(0.1)
                        : theme.colorScheme.primaryContainer.withOpacity(0.2),
                    borderRadius: Style.mdRadius,
                  ),
                  child: Icon(
                    Icons.folder,
                    color: theme.colorScheme.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              site.name,
                              style: SettingTextStyles.itemTitle(theme)
                                  ?.copyWith(
                                    color: isCurrent
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurface,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '手动源',
                              style: TextStyle(
                                fontSize: 10,
                                color: theme.colorScheme.onTertiaryContainer,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '本地 py / dr2 / dr3 / js / html 源',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SettingTextStyles.itemDescription(theme),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  Icon(
                    Icons.check_circle,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 4),
                ],
                IconButton(
                  tooltip: '管理本地源',
                  icon: Icon(Icons.tune, color: theme.colorScheme.primary),
                  onPressed: () => Get.toNamed(AppPages.manualSource),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ========== 空状态 & 普通卡片 ==========
  Widget _buildEmptyState(
    BuildContext context,
    ThemeData theme,
    SiteConfigController controller,
  ) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.api, size: 64, color: theme.colorScheme.outline),
          const SizedBox(height: 16),
          Text('暂无接口配置', style: TextStyle(color: theme.colorScheme.outline)),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => _showAddDialog(context, controller),
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              shape: RoundedRectangleBorder(borderRadius: Style.mdRadius),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: const Text('添加接口'),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteCard({
    required BuildContext context,
    required ThemeData theme,
    required Site site,
    required bool isCurrent,
    required SiteConfigController controller,
  }) {
    final isLocalZip = site.isCatVodLocalZip;
    final isLocal = site.isLocalConfig || site.isLocalFile || isLocalZip;

    return Material(
      color: Colors.transparent,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: () {
          controller.switchSite(site.key);
          SmartDialog.showToast('已切换到 ${site.name}');
        },
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: Style.mdRadius,
            border: Border.all(
              color: isCurrent
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline.withOpacity(0.15),
              width: isCurrent ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: theme.shadowColor.withOpacity(0.08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? theme.colorScheme.primary.withOpacity(0.1)
                        : theme.colorScheme.primaryContainer.withOpacity(0.2),
                    borderRadius: Style.mdRadius,
                  ),
                  child: Icon(
                    isLocalZip
                        ? Icons.folder_zip
                        : (site.isLocalFile
                              ? Icons.insert_drive_file
                              : (isLocal
                                    ? Icons.folder_open_outlined
                                    : Icons.link)),
                    color: theme.colorScheme.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              site.name,
                              style: SettingTextStyles.itemTitle(theme)
                                  ?.copyWith(
                                    color: isCurrent
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurface,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isLocal) ...[
                            const SizedBox(width: 6),
                            if (isLocalZip)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '本地ZIP',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color:
                                        theme.colorScheme.onTertiaryContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )
                            else if (site.isLocalFile)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '本地文件',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )
                            else if (site.isLocalConfig)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '本地缓存',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          isLocalZip
                              ? (site.zipFilePath ?? site.api)
                              : site.api,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SettingTextStyles.itemDescription(theme),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  Icon(
                    Icons.check_circle,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                ],
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: theme.colorScheme.outline),
                  offset: const Offset(0, 40),
                  tooltip: '显示菜单',
                  onSelected: (value) {
                    if (value == 'edit') {
                      _showEditDialog(context, controller, site);
                    } else if (value == 'copy') {
                      _copyApiLink(context, site.api);
                    } else if (value == 'delete') {
                      _showDeleteConfirm(context, controller, site);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('编辑'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'copy',
                      child: Row(
                        children: [
                          Icon(Icons.copy, size: 18),
                          SizedBox(width: 8),
                          Text('复制链接'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: Colors.red,
                          ),
                          SizedBox(width: 8),
                          Text('删除', style: TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ========== 通用工具方法 ==========
  void _copyApiLink(BuildContext context, String api) {
    Clipboard.setData(ClipboardData(text: api));
    SmartDialog.showToast('接口链接已复制到剪贴板');
  }

  Future<bool> _checkStoragePermission(BuildContext context) async {
    if (!PlatformUtils.isMobile) return true;
    final status = await Permission.storage.request();
    if (status.isDenied) {
      SmartDialog.showToast('需要存储权限才能操作文件');
      return false;
    }
    if (status.isPermanentlyDenied) {
      SmartDialog.showToast('请在系统设置中授予存储权限');
      await openAppSettings();
      return false;
    }
    return status.isGranted;
  }

  // ================================================================
  // 恢复功能
  // ================================================================
  void _performRestore(
    List<Map<String, dynamic>> newSites,
    SiteConfigController controller,
  ) {
    // 保留手动源配置
    final existing = GStorage.getCustomSites();
    final manual = existing.firstWhere(
      (s) => s['key']?.toString() == 'manual_source',
      orElse: () => <String, dynamic>{},
    );
    for (final s in existing) {
      final k = s['key']?.toString() ?? '';
      if (k.isEmpty) continue;
      if (k == 'manual_source') continue;
      GStorage.removeCustomSite(k);
    }
    for (final site in newSites) {
      if (site['key']?.toString() == 'manual_source') continue;
      GStorage.addCustomSite(site);
    }
    if (manual.isNotEmpty) {
      GStorage.addCustomSite(manual);
    }

    String? currentKey = GStorage.getSetting<String>('selected_config_key');
    if (newSites.isNotEmpty) {
      if (currentKey == null || !newSites.any((s) => s['key'] == currentKey)) {
        currentKey = newSites.first['key']?.toString();
        if (currentKey != null) {
          GStorage.setSetting('selected_config_key', currentKey);
        }
      }
    }

    controller.loadSites();
    controller.sourceManager.loadConfig();
    SmartDialog.showToast('恢复成功');
  }

  Future<void> _restoreFromClipboard(
    BuildContext context,
    SiteConfigController controller,
  ) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData == null || clipboardData.text == null) {
      SmartDialog.showToast('剪切板为空');
      return;
    }
    final text = clipboardData.text!.trim();
    if (text.isEmpty) {
      SmartDialog.showToast('剪切板为空');
      return;
    }
    try {
      final jsonData = jsonDecode(text);
      if (jsonData is! List) {
        SmartDialog.showToast('剪切板内容格式错误：期望数组格式');
        return;
      }
      _performRestore(
        jsonData.map((e) => Map<String, dynamic>.from(e)).toList(),
        controller,
      );
    } catch (e) {
      SmartDialog.showToast('解析剪切板内容失败: $e');
    }
  }

  Future<void> _restoreFromFile(
    BuildContext context,
    SiteConfigController controller,
  ) async {
    if (!await _checkStoragePermission(context)) return;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
      );
      if (file == null) return;
      final content = utf8.decode(await file.readAsBytes());
      final jsonData = jsonDecode(content);
      if (jsonData is! List) {
        SmartDialog.showToast('文件内容格式错误：期望数组格式');
        return;
      }
      _performRestore(
        jsonData.map((e) => Map<String, dynamic>.from(e)).toList(),
        controller,
      );
    } catch (e) {
      SmartDialog.showToast('加载文件失败: $e');
    }
  }

  void _showManualRestoreDialog(
    BuildContext context,
    SiteConfigController controller,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final TextEditingController textController = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: colorScheme.surface,
        child: Container(
          padding: const EdgeInsets.all(24),
          constraints: const BoxConstraints(maxWidth: 500, maxHeight: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '恢复所有接口配置',
                style: SettingTextStyles.dialogTitle(theme),
              ),
              const SizedBox(height: 12),
              Text(
                '请粘贴完整的接口列表 JSON 数组',
                style: SettingTextStyles.itemDescription(theme),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TextField(
                  controller: textController,
                  maxLines: null,
                  expands: true,
                  style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.all(12),
                    hintText: '粘贴 JSON 数组...',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(dialogContext),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () {
                      final text = textController.text.trim();
                      if (text.isEmpty) {
                        SmartDialog.showToast('请输入内容');
                        return;
                      }
                      try {
                        final jsonData = jsonDecode(text);
                        if (jsonData is! List) {
                          SmartDialog.showToast('格式错误：期望数组');
                          return;
                        }
                        final sites = jsonData
                            .map((e) => Map<String, dynamic>.from(e))
                            .toList();
                        Navigator.pop(dialogContext);
                        _performRestore(sites, controller);
                      } catch (e) {
                        SmartDialog.showToast('解析失败: $e');
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '恢复',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================================================================
  // 导入配置包：中央弹窗
  // ================================================================
  void _showImportPackageDialog(
    BuildContext context,
    SiteConfigController controller,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: colorScheme.surface,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20),
          constraints: const BoxConstraints(maxWidth: 300),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '导入配置包',
                style: SettingTextStyles.dialogTitle(theme),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(Icons.edit, color: colorScheme.primary),
                title: Text(
                  '手动输入',
                  style: SettingTextStyles.itemTitle(theme),
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _showManualImportDialog(context, controller);
                },
              ),
              ListTile(
                leading: Icon(Icons.content_paste, color: colorScheme.primary),
                title: Text(
                  '从剪切板导入',
                  style: TextStyle(color: colorScheme.onSurface),
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _importFromClipboard(context, controller);
                },
              ),
              ListTile(
                leading: Icon(Icons.folder_open, color: colorScheme.primary),
                title: Text(
                  '从本地文件导入',
                  style: TextStyle(color: colorScheme.onSurface),
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _importFromLocalFile(context, controller);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showManualImportDialog(
    BuildContext context,
    SiteConfigController controller,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final TextEditingController textController = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: colorScheme.surface,
        child: Container(
          padding: const EdgeInsets.all(24),
          constraints: const BoxConstraints(maxWidth: 500, maxHeight: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '手动输入配置',
                style: SettingTextStyles.dialogTitle(theme),
              ),
              const SizedBox(height: 12),
              Text(
                '请粘贴完整的 JSON 配置（包含 sites 和 parses）',
                style: SettingTextStyles.itemDescription(theme),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TextField(
                  controller: textController,
                  maxLines: null,
                  expands: true,
                  style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.all(12),
                    hintText: '粘贴 JSON 配置...',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(dialogContext),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () {
                      final text = textController.text.trim();
                      if (text.isEmpty) {
                        SmartDialog.showToast('请输入配置内容');
                        return;
                      }
                      try {
                        final jsonData = jsonDecode(text);
                        if (jsonData is! Map<String, dynamic>) {
                          SmartDialog.showToast('配置格式错误：期望对象格式');
                          return;
                        }
                        if (jsonData['sites'] == null ||
                            jsonData['sites'] is! List) {
                          SmartDialog.showToast('配置格式错误：缺少 sites 字段');
                          return;
                        }
                        Navigator.pop(dialogContext);
                        _showImportConfirmDialog(context, controller, jsonData);
                      } catch (e) {
                        SmartDialog.showToast('解析失败: $e');
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '确定',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _importFromClipboard(
    BuildContext context,
    SiteConfigController controller,
  ) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData == null || clipboardData.text == null) {
      SmartDialog.showToast('剪切板为空');
      return;
    }
    final text = clipboardData.text!.trim();
    if (text.isEmpty) {
      SmartDialog.showToast('剪切板为空');
      return;
    }
    try {
      final jsonData = jsonDecode(text);
      if (jsonData is! Map<String, dynamic>) {
        SmartDialog.showToast('剪切板内容格式错误：期望对象格式');
        return;
      }
      if (jsonData['sites'] == null || jsonData['sites'] is! List) {
        SmartDialog.showToast('剪切板内容格式错误：缺少 sites 字段');
        return;
      }
      _showImportConfirmDialog(context, controller, jsonData);
    } catch (e) {
      SmartDialog.showToast('解析剪切板内容失败: $e');
    }
  }

  void _importFromLocalFile(
    BuildContext context,
    SiteConfigController controller,
  ) async {
    if (!await _checkStoragePermission(context)) return;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
      );
      if (file == null) return;

      final content = utf8.decode(await file.readAsBytes());
      final jsonData = jsonDecode(content);

      if (jsonData is! Map<String, dynamic>) {
        SmartDialog.showToast('配置格式错误：期望对象格式');
        return;
      }
      if (jsonData['sites'] == null || jsonData['sites'] is! List) {
        SmartDialog.showToast('配置格式错误：缺少 sites 字段');
        return;
      }

      _pendingFilePath = file.path;
      _pendingFileName = file.name;
      _pendingConfigPackage = jsonData;

      final baseName = file.name.split('.').first;
      _showAddDialog(
        context,
        controller,
        initialName: baseName,
        initialApi: file.path,
      );
    } catch (e) {
      SmartDialog.showToast('加载文件失败: $e');
    }
  }

  void _showImportConfirmDialog(
    BuildContext context,
    SiteConfigController controller,
    Map<String, dynamic> configPackage,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final nameController = TextEditingController(text: '导入配置_$dateStr');

    final sitesCount = (configPackage['sites'] as List).length;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: colorScheme.surface,
        child: Container(
          padding: const EdgeInsets.all(24),
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '导入配置',
                style: SettingTextStyles.dialogTitle(theme),
              ),
              const SizedBox(height: 16),
              Text(
                '检测到配置包，包含 $sitesCount 个站点',
                style: SettingTextStyles.itemDescription(theme),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
                decoration: InputDecoration(
                  labelText: '线路名称',
                  labelStyle: TextStyle(
                    fontSize: 13,
                    color: colorScheme.outline,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.outline.withOpacity(0.2),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(dialogContext),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () {
                      final name = nameController.text.trim();
                      if (name.isEmpty) {
                        SmartDialog.showToast('请输入线路名称');
                        return;
                      }
                      Navigator.pop(dialogContext);
                      final fileName =
                          '${name}_${DateTime.now().millisecondsSinceEpoch}.json';
                      controller.addLocalConfig(name, fileName, configPackage);
                      SmartDialog.showToast('配置导入成功');
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '导入',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================================================================
  // 备份功能
  // ================================================================
  void _exportToClipboard(
    BuildContext context,
    SiteConfigController controller,
  ) {
    final configs = GStorage.getCustomSites();
    Clipboard.setData(ClipboardData(text: jsonEncode(configs)));
    SmartDialog.showToast('已备份到剪切板');
  }

  void _exportToFile(
    BuildContext context,
    SiteConfigController controller,
  ) async {
    if (!await _checkStoragePermission(context)) return;
    final content = jsonEncode(GStorage.getCustomSites());
    final bytes = Uint8List.fromList(utf8.encode(content));
    await StorageUtils.saveBytes2File(
      name: 'site_config_backup.json',
      bytes: bytes,
    );
  }

  // ================================================================
  // 添加/编辑/删除
  // ================================================================
  void _showAddDialog(
    BuildContext context,
    SiteConfigController controller, {
    String? initialName,
    String? initialApi,
  }) {
    final nameController = TextEditingController(text: initialName ?? '');
    final apiController = TextEditingController(text: initialApi ?? '');
    String selectedConfigType = 'tvbox';

    if (initialApi != null &&
        initialApi.isNotEmpty &&
        initialApi.endsWith('.zip') &&
        File(initialApi).existsSync()) {
      selectedConfigType = 'catvod';
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          final colorScheme = theme.colorScheme;

          return Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            backgroundColor: colorScheme.surface,
            child: Container(
              padding: const EdgeInsets.all(24),
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '新增接口',
                    style: SettingTextStyles.dialogTitle(theme),
                  ),
                  const SizedBox(height: 20),

                  TextField(
                    controller: nameController,
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      labelText: '线路名称',
                      labelStyle: TextStyle(
                        fontSize: 13,
                        color: colorScheme.outline,
                      ),
                      hintText: '请输入线路名称',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: colorScheme.outline.withOpacity(0.5),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: colorScheme.outline.withOpacity(0.2),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: colorScheme.primary,
                          width: 1.5,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  DropdownButtonFormField<String>(
                    value: selectedConfigType,
                    decoration: InputDecoration(
                      labelText: '接口类型',
                      labelStyle: TextStyle(
                        fontSize: 13,
                        color: colorScheme.outline,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: colorScheme.outline.withOpacity(0.2),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: colorScheme.outline.withOpacity(0.2),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: colorScheme.primary,
                          width: 1.5,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                    dropdownColor: colorScheme.surface,
                    menuMaxHeight: 160,
                    iconSize: 20,
                    isExpanded: true,
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.onSurface,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'tvbox',
                        child: Text('TVBox', style: TextStyle(fontSize: 14)),
                      ),
                      DropdownMenuItem(
                        value: 'catvod',
                        child: Text(
                          'CatVod (猫影视)',
                          style: TextStyle(fontSize: 14),
                        ),
                      ),
                      // DropdownMenuItem(
                      //   value: 'manual',
                      //   child: Text('手动源配置', style: TextStyle(fontSize: 14)),
                      // ),
                    ],
                    onChanged: (value) {
                      setState(() {
                        selectedConfigType = value!;
                        if (!(initialApi != null &&
                            initialApi.isNotEmpty &&
                            File(initialApi).existsSync())) {
                          apiController.clear();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 14),

                  if (selectedConfigType != 'manual')
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: apiController,
                            style: TextStyle(
                              fontSize: 14,
                              color: colorScheme.onSurface,
                            ),
                            decoration: InputDecoration(
                              labelText: '接口链接或本地文件路径',
                              labelStyle: TextStyle(
                                fontSize: 13,
                                color: colorScheme.outline,
                              ),
                              hintText: '输入 URL 或点击右侧选择文件',
                              hintStyle: TextStyle(
                                fontSize: 13,
                                color: colorScheme.outline.withOpacity(0.5),
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: colorScheme.outline.withOpacity(0.2),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: colorScheme.primary,
                                  width: 1.5,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: () async {
                            final extensions = selectedConfigType == 'tvbox'
                                ? ['json', 'txt']
                                : ['zip'];

                            final file = await FilePicker.pickFile(
                              type: FileType.custom,
                              allowedExtensions: extensions,
                            );
                            if (file != null && file.path != null) {
                              setState(() {
                                apiController.text = file.path!;
                                if (nameController.text.isEmpty) {
                                  nameController.text = file.name.replaceAll(
                                    RegExp(r'\.[^.]+$'),
                                    '',
                                  );
                                }
                              });
                              SmartDialog.showToast('已选择文件: ${file.name}');
                            }
                          },
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.folder_open_outlined,
                              size: 18,
                              color: colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),

                  if (selectedConfigType != 'manual')
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        selectedConfigType == 'tvbox'
                            ? 'TVBox 支持远程 URL 或本地 json/txt 文件'
                            : 'CatVod 支持远程 URL 或本地 zip 文件',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),

                  if (selectedConfigType == 'manual')
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '手动源配置用于管理本地 py / dr2 / dr3 / js / html 源，可在创建后进入「本地源管理」上传文件。',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),

                  const SizedBox(height: 24),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(dialogContext),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            '取消',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.outline,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      GestureDetector(
                        onTap: () async {
                          final name = nameController.text.trim();
                          if (name.isEmpty) {
                            SmartDialog.showToast('请输入线路名称');
                            return;
                          }

                          if (selectedConfigType == 'manual') {
                            // 已存在则只改名，不存在则创建
                            final list = GStorage.getCustomSites();
                            final has = list.any(
                              (s) => s['key']?.toString() == 'manual_source',
                            );
                            if (has) {
                              controller.renameManualConfig(name);
                            } else {
                              GStorage.addCustomSite({
                                'key': 'manual_source',
                                'name': name,
                                'api': 'manual',
                                'searchable': 0,
                                'filterable': 0,
                                'quickSearch': 0,
                                'lang': 'manual',
                                'type': '3',
                                '_source': 'manual',
                                'configType': 'tvbox',
                              });
                              controller.loadSites();
                            }
                            Navigator.pop(dialogContext);
                            SmartDialog.showToast('手动源配置已保存');
                            return;
                          }

                          final api = apiController.text.trim();
                          if (api.isEmpty) {
                            SmartDialog.showToast('请输入接口链接或选择文件');
                            return;
                          }

                          final isLocalFile = File(api).existsSync();

                          if (isLocalFile) {
                            if (selectedConfigType == 'tvbox') {
                              if (!api.endsWith('.json') &&
                                  !api.endsWith('.txt')) {
                                SmartDialog.showToast(
                                  'TVBox 本地文件仅支持 .json 或 .txt 格式',
                                );
                                return;
                              }
                              controller.addLocalFileSite(name, api);
                              SmartDialog.showToast('TVBox 本地配置添加成功');
                            } else {
                              if (!api.endsWith('.zip')) {
                                SmartDialog.showToast('CatVod 本地文件仅支持 .zip 格式');
                                return;
                              }
                              await controller.sourceManager.importCatvodZip(
                                name,
                                api,
                              );
                              SmartDialog.showToast('CatVod 本地配置导入成功');
                            }
                          } else {
                            if (!api.contains('://')) {
                              SmartDialog.showToast('请输入有效的 URL（如 http://...）');
                              return;
                            }
                            controller.addSite(
                              name,
                              api,
                              configType: selectedConfigType,
                            );
                            SmartDialog.showToast('接口添加成功');
                          }

                          Navigator.pop(dialogContext);
                          controller.loadSites();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            '确定',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showEditDialog(
    BuildContext context,
    SiteConfigController controller,
    Site site,
  ) {
    final nameController = TextEditingController(text: site.name);
    final apiController = TextEditingController(text: site.api);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: colorScheme.surface,
        child: Container(
          padding: const EdgeInsets.all(24),
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                site.isLocalConfig
                    ? '编辑本地缓存配置'
                    : (site.isLocalFile ? '编辑本地文件配置' : '编辑接口'),
                style: SettingTextStyles.dialogTitle(theme),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: nameController,
                style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
                decoration: InputDecoration(
                  labelText: '线路名称',
                  labelStyle: TextStyle(
                    fontSize: 13,
                    color: colorScheme.outline,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.outline.withOpacity(0.2),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: apiController,
                enabled: !site.isLocalConfig && !site.isLocalFile,
                style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
                decoration: InputDecoration(
                  labelText: site.isLocalFile
                      ? '文件路径'
                      : (site.isLocalConfig ? '文件名' : '接口链接'),
                  labelStyle: TextStyle(
                    fontSize: 13,
                    color: colorScheme.outline,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.outline.withOpacity(0.2),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: colorScheme.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  fillColor: (site.isLocalConfig || site.isLocalFile)
                      ? colorScheme.surfaceContainerHighest.withOpacity(0.3)
                      : null,
                  filled: site.isLocalConfig || site.isLocalFile,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(dialogContext),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () {
                      final name = nameController.text.trim();
                      if (name.isEmpty) {
                        SmartDialog.showToast('请输入线路名称');
                        return;
                      }
                      controller.updateSite(
                        site.key,
                        name,
                        apiController.text.trim(),
                      );
                      Navigator.pop(dialogContext);
                      controller.loadSites();
                      SmartDialog.showToast('配置已更新');
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        '保存',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDeleteConfirm(
    BuildContext context,
    SiteConfigController controller,
    Site site,
  ) {
    if (site.isManualConfig) {
      SmartDialog.showToast('手动源配置不可删除');
      return;
    }
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('删除接口'),
        content: Text('确定要删除"${site.name}"吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              controller.deleteSite(site.key);
              Navigator.pop(dialogContext);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}
