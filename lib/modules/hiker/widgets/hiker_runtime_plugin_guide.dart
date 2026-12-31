import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

typedef HikerQjsPluginStateProvider = QjsPluginState Function();

/// 打开插件中心对应 Tab：未安装去市场，已关闭去插件列表。
Future<void> openHikerQjsPluginCenter(QjsPluginState state) async {
  await Get.toNamed<void>(
    AppPages.pluginCenter,
    arguments: {'initialTab': state == QjsPluginState.notInstalled ? 2 : 0},
  );
}

/// 旧版列表/规则测试的前置检查。
///
/// 插件未就绪时只弹出引导，不自动执行原操作。用户从插件中心返回后仍返回
/// `false`，必须手动再次点击原入口或重试，避免返回时突然继续跳转。
Future<bool> ensureHikerQjsRuntimeReady(
  BuildContext context, {
  HikerQjsPluginStateProvider? stateProvider,
}) async {
  QjsPluginState readState() =>
      stateProvider?.call() ?? QjsPlatformHelper.pluginState;

  final initialState = readState();
  if (initialState == QjsPluginState.ready) return true;
  await WidgetsBinding.instance.endOfFrame;
  if (!context.mounted) return false;

  final notInstalled = initialState == QjsPluginState.notInstalled;
  final action = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colors = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        key: const ValueKey('hiker-qjs-plugin-guide'),
        icon: Icon(Icons.extension_outlined, color: colors.primary),
        title: Text(notInstalled ? '需要安装 QJS 爬虫引擎' : 'QJS 爬虫引擎已关闭'),
        content: Text(
          notInstalled
              ? '小程序需要 QJS 爬虫引擎才能运行。请前往插件中心的市场安装 '
                    '${_pluginDisplayName(dialogContext)}，完成后返回并重新点击。'
              : '小程序需要 QJS 爬虫引擎才能运行。请前往插件中心开启 '
                    '${_pluginDisplayName(dialogContext)}，完成后返回并重新点击。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('hiker-qjs-plugin-action'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('去插件中心'),
          ),
        ],
      );
    },
  );
  if (action != true) return false;

  await openHikerQjsPluginCenter(initialState);
  return false;
}

/// 页面内 QJS 插件阻断态：小程序内容、首页主题、聚合搜索结果共用。
class HikerQjsPluginBlockedView extends StatelessWidget {
  const HikerQjsPluginBlockedView({
    super.key,
    required this.state,
    required this.onOpenPluginCenter,
    required this.onRetry,
  });

  final QjsPluginState state;
  final VoidCallback onOpenPluginCenter;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ready = state == QjsPluginState.ready;
    final notInstalled = state == QjsPluginState.notInstalled;
    final pluginName = _pluginDisplayName(context);
    final title = ready
        ? 'QJS 爬虫引擎已就绪'
        : notInstalled
        ? '需要安装 QJS 爬虫引擎'
        : 'QJS 爬虫引擎已关闭';
    final message = ready
        ? '插件已可用，点击重试继续加载。'
        : notInstalled
        ? '当前功能需要 QJS 爬虫引擎才能运行。请前往插件中心 → 市场安装 '
              '$pluginName，完成后返回并点击重试。'
        : '当前功能需要 QJS 爬虫引擎才能运行。请前往插件中心 → 插件开启 '
              '$pluginName，完成后返回并点击重试。';
    return Center(
      key: const ValueKey('hiker-qjs-plugin-blocked-view'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ready ? Icons.check_circle_outline : Icons.extension_outlined,
              color: ready ? colors.primary : colors.error,
              size: 44,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                if (!ready)
                  FilledButton.icon(
                    key: const ValueKey('hiker-qjs-plugin-open-center'),
                    onPressed: onOpenPluginCenter,
                    icon: const Icon(Icons.extension_outlined, size: 18),
                    label: const Text('去插件中心'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('hiker-qjs-plugin-retry'),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('重试'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _pluginDisplayName(BuildContext context) {
  if (Theme.of(context).platform == TargetPlatform.windows) {
    return '「QJS 爬虫引擎（Windows）」';
  }
  return '「QJS 爬虫引擎」';
}
