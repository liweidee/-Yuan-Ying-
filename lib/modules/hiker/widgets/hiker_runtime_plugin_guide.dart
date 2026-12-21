import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

typedef HikerQjsPluginStateProvider = QjsPluginState Function();

/// 小程序启动前的 QJS 插件门禁。
///
/// 返回 `true` 表示当前可以直接启动；若引导用户去插件中心后插件已就绪，
/// 也会返回 `true`，调用方可以继续打开原小程序。
Future<bool> ensureHikerQjsRuntimeReady(
  BuildContext context, {
  HikerQjsPluginStateProvider? stateProvider,
}) async {
  QjsPluginState readState() =>
      stateProvider?.call() ?? QjsPlatformHelper.pluginState;

  final initialState = readState();
  if (initialState == QjsPluginState.ready) return true;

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
                    '${_pluginDisplayName(dialogContext)}，安装完成后会自动继续打开。'
              : '小程序需要 QJS 爬虫引擎才能运行。请前往插件中心开启 '
                    '${_pluginDisplayName(dialogContext)}，启用后会自动继续打开。',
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

  await Get.toNamed(
    AppPages.pluginCenter,
    arguments: {'initialTab': notInstalled ? 2 : 0},
  );
  if (!context.mounted) return false;
  return readState() == QjsPluginState.ready;
}

String _pluginDisplayName(BuildContext context) {
  if (Theme.of(context).platform == TargetPlatform.windows) {
    return '「QJS 爬虫引擎（Windows）」';
  }
  return '「QJS 爬虫引擎」';
}
