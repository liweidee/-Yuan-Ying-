import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/views/gesture_setup_page.dart';
import 'package:yuanying/modules/privacy/views/gesture_verification_page.dart';

class PrivacySecurityPage extends StatelessWidget {
  const PrivacySecurityPage({
    super.key,
    this.controller,
  });

  final GestureLockController? controller;

  GestureLockController get _controller =>
      controller ?? Get.find<GestureLockController>();

  Future<void> _handleEnabledChanged(
    BuildContext context,
    bool value,
  ) async {
    final lock = _controller;
    if (value) {
      if (!lock.hasPattern.value) {
        final saved = await Get.to<bool>(
          () => GestureSetupPage(controller: lock),
        );
        if (saved != true) return;
        return;
      }
      try {
        await lock.setEnabled(true);
      } catch (_) {
        if (!context.mounted) return;
        _showMessage(context, '开启手势密码失败，请重试');
      }
      return;
    }

    final verified = await _verifyPattern(
      context,
      title: '关闭手势密码',
      reason: '请验证当前手势以关闭启动锁定',
    );
    if (!verified) return;
    try {
      await lock.setEnabled(false);
    } catch (_) {
      if (!context.mounted) return;
      _showMessage(context, '关闭手势密码失败，请重试');
    }
  }

  Future<void> _changePattern(BuildContext context) async {
    final lock = _controller;
    if (lock.hasPattern.value) {
      final verified = await _verifyPattern(
        context,
        title: '修改手势密码',
        reason: '请验证当前手势后再绘制新图案',
      );
      if (!verified) return;
    }
    final saved = await Get.to<bool>(
      () => GestureSetupPage(controller: lock),
    );
    if (saved == true && context.mounted) {
      _showMessage(context, '手势密码已更新');
    }
  }

  Future<void> _removePattern(BuildContext context) async {
    final lock = _controller;
    final verified = await _verifyPattern(
      context,
      title: '删除手势密码',
      reason: '请验证当前手势以删除本地手势密码',
    );
    if (!verified) return;
    try {
      await lock.clearPattern();
      if (!context.mounted) return;
      _showMessage(context, '手势密码已删除');
    } catch (_) {
      if (!context.mounted) return;
      _showMessage(context, '删除手势密码失败，请重试');
    }
  }

  Future<bool> _verifyPattern(
    BuildContext context, {
    required String title,
    required String reason,
  }) async {
    final verified = await Get.to<bool>(
      () => GestureVerificationPage(
        controller: _controller,
        title: title,
        reason: reason,
      ),
    );
    return verified == true;
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final lock = _controller;
    return Obx(() {
      final configured = lock.hasPattern.value;
      final active = lock.enabled.value;
      final theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(title: const Text('隐私与安全')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            Style.safeSpace,
            Style.safeSpace,
            Style.safeSpace,
            Style.safeSpace + MediaQuery.viewPaddingOf(context).bottom,
          ),
          children: <Widget>[
            _SettingsCard(
              child: SwitchListTile(
                secondary: const Icon(Icons.lock_person_rounded),
                title: const Text('启用手势密码'),
                subtitle: Text(
                  active
                      ? '已启用：每次冷启动需要绘制手势解锁'
                      : configured
                      ? '已关闭：手势密码仍保留在本机'
                      : '未设置：启用手势后将进入图案设置',
                ),
                value: active,
                onChanged: (value) {
                  unawaited(_handleEnabledChanged(context, value));
                },
              ),
            ),
            const SizedBox(height: 12),
            if (configured || active)
              _SettingsCard(
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.gesture_rounded),
                      title: Text(configured ? '修改手势密码' : '设置手势密码'),
                      subtitle: const Text('需要先验证当前手势'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        unawaited(_changePattern(context));
                      },
                    ),
                    if (!active)
                      ListTile(
                        leading: Icon(
                          Icons.delete_outline_rounded,
                          color: theme.colorScheme.error,
                        ),
                        title: Text(
                          '删除手势密码',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                        subtitle: const Text('删除后下次冷启动不再显示锁屏'),
                        onTap: () {
                          unawaited(_removePattern(context));
                        },
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            _SettingsCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '手势密码用于阻止他人打开应用时看到内容。'
                  '每次应用进程启动时校验一次；进入后台、恢复前台不会再次锁定。'
                  '手势仅以加盐哈希保存在本机，不参与设置备份。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: Style.mdRadius,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
