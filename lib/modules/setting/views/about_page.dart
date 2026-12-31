import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:hive_ce/hive.dart';

import 'package:yuanying/common/assets.dart';
import 'package:yuanying/common/extensions/num_ext.dart';
import 'package:yuanying/common/widgets/dialog/backup_dialog.dart';
import 'package:yuanying/core/constants/app_constants.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/services/system_log_service.dart';
import 'package:yuanying/services/runtime_log/floating_log_settings.dart';
import 'package:yuanying/services/desktop/desktop_tray_service.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/app_version.dart';
import 'package:yuanying/utils/page_utils.dart';
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/utils/update.dart';
import 'package:yuanying/utils/utils.dart';
import 'package:yuanying/modules/setting/widgets/setting_text_styles.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/models/gesture_lock_storage_keys.dart';

/// 重置操作的三种粒度
enum _ResetAction { settings, userData, all }

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.showAppBar = true});
  final bool showAppBar;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  int _pressCount = 0;
  bool _trayBusy = false;

  Future<void> _setCloseToTray(bool enabled) async {
    if (!Platform.isWindows || _trayBusy) return;
    setState(() => _trayBusy = true);
    try {
      if (enabled) {
        final ready = await DesktopTrayService.instance.enable();
        if (!ready) {
          if (mounted) {
            SmartDialog.showToast('托盘初始化失败，关闭窗口仍将退出应用');
          }
          return;
        }
        SettingPref.closeToTray = true;
      } else {
        SettingPref.closeToTray = false;
        await DesktopTrayService.instance.disable();
      }
    } finally {
      if (mounted) setState(() => _trayBusy = false);
    }
  }

  void _showDebugDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        content: TextField(
          autofocus: true,
          onSubmitted: (value) {
            Get.back();
            if (value.isNotEmpty) {
              PageUtils.handleWebview(value);
            }
          },
        ),
      ),
    );
  }

  // ============================================================
  // 重置相关
  // ============================================================
  Future<void> _showResetDialog(BuildContext context) async {
    final action = await showDialog<_ResetAction>(
      context: context,
      builder: (ctx) => SimpleDialog(
        clipBehavior: Clip.hardEdge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('重置'),
        children: [
          _buildResetOption(
            ctx,
            title: '重置设置',
            subtitle: '主题、播放器、弹幕、服务器、站点等配置',
            action: _ResetAction.settings,
            icon: Icons.tune,
          ),
          _buildResetOption(
            ctx,
            title: '重置用户数据',
            subtitle: '收藏、历史、观看进度、自定义站点',
            action: _ResetAction.userData,
            icon: Icons.folder_delete_outlined,
          ),
          const Divider(height: 1),
          _buildResetOption(
            ctx,
            title: '重置全部',
            subtitle: '清空所有配置与数据',
            action: _ResetAction.all,
            icon: Icons.delete_forever_outlined,
            danger: true,
          ),
        ],
      ),
    );

    if (action == null || !mounted) return;
    await _confirmAndReset(action);
  }

  Widget _buildResetOption(
    BuildContext ctx, {
    required String title,
    required String subtitle,
    required _ResetAction action,
    required IconData icon,
    bool danger = false,
  }) {
    final theme = Theme.of(ctx);
    final color = danger ? theme.colorScheme.error : theme.colorScheme.primary;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        title,
        style: SettingTextStyles.itemTitle(theme)?.copyWith(
          color: danger ? color : null,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: SettingTextStyles.itemDescription(theme),
      ),
      onTap: () => Navigator.of(ctx).pop(action),
    );
  }

  Future<void> _confirmAndReset(_ResetAction action) async {
    String label;
    switch (action) {
      case _ResetAction.settings:
        label = '设置';
        break;
      case _ResetAction.userData:
        label = '用户数据';
        break;
      case _ResetAction.all:
        label = '全部数据';
        break;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认重置？'),
        content: Text('将清空$label，此操作不可撤销。\n\n重置后部分设置需重启应用才能生效。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    SmartDialog.showLoading(msg: '正在重置...');
    try {
      await _performReset(action);
      if (!mounted) return;
      SmartDialog.dismiss();
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('重置完成'),
          content: const Text('请重启应用以完全生效。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    } catch (e) {
      SmartDialog.dismiss();
      if (!mounted) return;
      SmartDialog.showToast('重置失败：$e');
    }
  }

  Future<void> _performReset(_ResetAction action) async {
    Future<void> resetSettings() async {
      // setting Box
      await GStorage.setting.clear();
      // app_settings Box
      await StorageManager.resetSettingBox();
      // video_settings Box
      await Hive.box('video_settings').clear();
      // 手势密码使用独立 Box，重置设置时同步删除本机凭据
      await Hive.box(GestureLockStorageKeys.box).clear();
      if (Get.isRegistered<GestureLockController>()) {
        Get.find<GestureLockController>().reloadFromStorage();
      }
    }

    Future<void> resetUserData() async {
      // 收藏
      await GStorage.video.clear();
      // 搜索历史
      await GStorage.historyWord.clear();
      // 观看进度
      await GStorage.watchProgress.clear();
      // 自定义站点
      await GStorage.sitesBox.clear();
      // 本地配置包
      await GStorage.configPackageBox.clear();
    }

    /// 额外清理"缓存类 Box"（仅在"重置全部"时使用）
    Future<void> resetCacheBoxes() async {
      try {
        await Hive.box('tmdb_matches').clear();
      } catch (_) {
        // Box 未打开时忽略
      }
    }

    switch (action) {
      case _ResetAction.settings:
        await resetSettings();
        break;
      case _ResetAction.userData:
        await resetUserData();
        break;
      case _ResetAction.all:
        await resetSettings();
        await resetUserData();
        await resetCacheBoxes();
        break;
    }
    FloatingLogSettings.reload();
    if (Platform.isWindows && action != _ResetAction.userData) {
      await DesktopTrayService.instance.disable();
    }
  }

  // ============================================================
  // UI
  // ============================================================
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = theme.colorScheme.outline;
    final subTitleStyle = SettingTextStyles.itemDescription(theme);
    final showAppBar = widget.showAppBar;
    final padding = MediaQuery.viewPaddingOf(context);

    return Scaffold(
      appBar: showAppBar ? AppBar(title: const Text('关于')) : null,
      resizeToAvoidBottomInset: false,
      body: ListView(
        padding: EdgeInsets.only(
          left: showAppBar ? padding.left : 0,
          right: showAppBar ? padding.right : 0,
          bottom: MainBottomBarInsets.standaloneContentPadding(context),
        ),
        children: [
          // ===== Logo（隐藏调试入口）=====
          GestureDetector(
            onTap: () {
              if (++_pressCount == 5) {
                _pressCount = 0;
                _showDebugDialog();
              }
            },
            onSecondaryTap: PlatformUtils.isDesktop ? _showDebugDialog : null,
            child: Image.asset(
              width: 150,
              height: 150,
              excludeFromSemantics: true,
              cacheWidth: 150.cacheSize(context),
              theme.brightness == Brightness.dark
                  ? Assets.logoDark
                  : Assets.logoLight,
              errorBuilder: (context, error, stackTrace) {
                return const Icon(
                  Icons.broken_image,
                  size: 150,
                  color: Colors.grey,
                );
              },
            ),
          ),

          // ===== 应用名称 + 标语 =====
          ListTile(
            title: Text(
              AppConstants.appName,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(height: 2),
            ),
            subtitle: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '使用Flutter开发的影视聚合客户端',
                  style: TextStyle(color: outline),
                ),
              ],
            ),
          ),

          // ===== 当前版本 =====
          ListTile(
            onTap: () => Update.checkUpdate(false),
            onLongPress: () => Utils.copyText(AppVersion.display),
            title: const Text('当前版本'),
            subtitle: Text('点击检查更新', style: subTitleStyle),
            leading: const Icon(Icons.commit_outlined),
            trailing: Text('v${AppVersion.display}', style: subTitleStyle),
          ),

          // ===== 构建信息 =====
          ListTile(
            title: Text(
              '版本号: ${AppVersion.name} '
              '(build: ${AppVersion.code})',
              style: SettingTextStyles.itemTitle(theme),
            ),
            leading: const Icon(Icons.info_outline),
            onLongPress: () => Utils.copyText(AppVersion.display),
          ),

          Divider(
            thickness: 1,
            height: 30,
            color: theme.colorScheme.outlineVariant,
          ),

          // ===== Windows: 关闭窗口最小化到托盘 =====
          if (Platform.isWindows)
            ListTile(
              leading: const Icon(Icons.minimize_rounded),
              title: const Text('关闭窗口时最小化到托盘'),
              subtitle: Text(
                '开启后点击关闭仅隐藏窗口，手机推送和后台服务保持运行；'
                '请通过托盘图标菜单彻底退出。',
                style: subTitleStyle,
              ),
              trailing: Switch(
                value: SettingPref.closeToTray,
                onChanged: _trayBusy ? null : _setCloseToTray,
              ),
            ),

          // ===== Android: 打开受支持的链接 =====
          if (Platform.isAndroid)
            ListTile(
              onTap: () => SmartDialog.showToast('请前往系统设置-应用-打开受支持的链接'),
              leading: const Icon(Icons.link_outlined),
              title: const Text('打开受支持的链接'),
              trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
            ),

          // ===== 调试日志开关 =====
          Obx(() {
            final enabled = DebugLogService.instance.enabled.value;
            return ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: const Text('详细调试记录'),
              subtitle: Text(
                enabled ? '已开启，系统与接口日志会写入本地' : '已关闭，不新增系统与接口落盘记录',
                style: subTitleStyle,
              ),
              trailing: Switch(
                value: enabled,
                onChanged: (v) {
                  DebugLogService.instance.setEnabled(v);
                  if (Get.isRegistered<SystemLogService>()) {
                    Get.find<SystemLogService>().setEnabled(v);
                  }
                },
              ),
            );
          }),

          // ===== 悬浮日志开关 =====
          ValueListenableBuilder<bool>(
            valueListenable: FloatingLogSettings.enabled,
            builder: (context, enabled, _) {
              return ListTile(
                leading: const Icon(Icons.terminal_rounded),
                title: const Text('悬浮日志'),
                subtitle: Text(
                  enabled ? '已开启，可拖动悬浮按钮查看实时/接口日志' : '开启后在应用内显示实时日志悬浮层',
                  style: subTitleStyle,
                ),
                trailing: Switch(
                  value: enabled,
                  onChanged: FloatingLogSettings.setEnabled,
                ),
              );
            },
          ),

          // ===== 系统日志入口 =====
          Obx(() {
            final enabled = DebugLogService.instance.enabled.value;
            if (!enabled) return const SizedBox.shrink();

            final count = Get.isRegistered<SystemLogService>()
                ? Get.find<SystemLogService>().logCount.value
                : 0;
            return ListTile(
              onTap: () => Get.toNamed('/systemLog'),
              onLongPress: () async {
                if (Get.isRegistered<SystemLogService>()) {
                  await Get.find<SystemLogService>().clearLogs();
                  SmartDialog.showToast('日志已清除');
                }
              },
              leading: const Icon(Icons.terminal_outlined),
              title: const Text('系统日志'),
              subtitle: Text(
                '共 $count 条日志记录（广告过滤 / 代理 / 播放器等）',
                style: subTitleStyle,
              ),
              trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
            );
          }),

          // ===== 接口日志入口 =====
          Obx(() {
            final enabled = DebugLogService.instance.enabled.value;
            if (!enabled) return const SizedBox.shrink();

            final count = DebugLogService.instance.logCount.value;
            return ListTile(
              onTap: () => Get.toNamed('/debugLogs'),
              onLongPress: () async {
                await DebugLogService.instance.clearLogs();
                SmartDialog.showToast('日志已清除');
              },
              leading: const Icon(Icons.list_alt_outlined),
              title: const Text('接口日志'),
              subtitle: Text(
                '共 $count 条日志记录',
                style: subTitleStyle,
              ),
              trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
            );
          }),

          // ===== 猫影视调试日志 =====
          Obx(() {
            final isCatVod =
                Get.find<SourceManager>().currentConfigType.value == 'catvod';
            if (!isCatVod) return const SizedBox.shrink();

            return ListTile(
              onTap: () => Get.toNamed('/catvodLog'),
              leading: const Icon(Icons.movie_filter_outlined),
              title: const Text('猫影视日志'),
              subtitle: Text(
                '查看 Node.js 运行日志',
                style: subTitleStyle,
              ),
              trailing: Icon(Icons.arrow_forward, size: 16, color: outline),
            );
          }),

          // ===== 备份与恢复（ZIP）=====
          ListTile(
            title: const Text('备份与恢复'),
            subtitle: Text('导出/导入所有设置为 ZIP 文件', style: subTitleStyle),
            leading: const Icon(Icons.backup_outlined),
            onTap: () => showBackupDialog(context),
          ),

          // ===== 重置所有设置 =====
          ListTile(
            title: const Text('重置所有设置'),
            leading: const Icon(Icons.settings_backup_restore_outlined),
            onTap: () => _showResetDialog(context),
          ),
        ],
      ),
    );
  }
}
