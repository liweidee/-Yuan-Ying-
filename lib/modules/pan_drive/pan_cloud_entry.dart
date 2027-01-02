import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/views/net_cloud_share_push_page.dart';
import 'package:yuanying/services/pan_driver/pan_backend_router.dart';
import 'package:yuanying/services/pan_driver/pan_backend_routing_service.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/services/pan_driver/pan_link_parser.dart';
import 'package:yuanying/services/pan_driver/pan_local_playback_launcher.dart';

/// 所有网盘推送入口共用的执行边界。
///
/// 返回 false 表示内容不是可识别的网盘分享，调用方继续保留原兼容路径。
Future<bool> openPanCloudEntry({
  required BuildContext context,
  required String content,
  required Future<void> Function() openOnline,
}) async {
  final link = PanLinkParser.parse(content);
  if (link == null) return false;

  final route = await PanBackendRoutingService.instance.select(
    operation: PanOperation.playback,
    provider: link.provider,
  );
  if (!context.mounted) return true;

  if (route.isOnline) {
    await openOnline();
    return true;
  }
  if (route.isLocal && route.usesBuiltInCloud) {
    try {
      await openNetCloudSharePush(
        context: context,
        content: PanLinkParser.decodePush(content),
      );
    } on AppException catch (error) {
      if (context.mounted) {
        await _showMessage(
          context,
          title: '网盘解析失败',
          message: error.message,
        );
      }
    } catch (_) {
      if (context.mounted) {
        await _showMessage(
          context,
          title: '网盘解析失败',
          message: '内置网盘解析未完成，请稍后重试',
        );
      }
    }
    return true;
  }
  if (route.isLocal) {
    try {
      await PanLocalPlaybackLauncher.launch(link);
    } on PanDriverException catch (error) {
      if (context.mounted) {
        await _showMessage(
          context,
          title: '网盘播放失败',
          message: error.message,
        );
      }
    } catch (_) {
      if (context.mounted) {
        await _showMessage(
          context,
          title: '网盘播放失败',
          message: '本地网盘解析未完成，请稍后重试',
        );
      }
    }
    return true;
  }

  await _showRemediation(context, route);
  return true;
}

Future<void> _showRemediation(
  BuildContext context,
  PanRouteResult route,
) async {
  final localReason = route.localReason;
  final onlineReason = route.onlineReason;
  final both = route.reason == PanRouteReason.bothUnavailable;
  final title = both ? '没有可用的网盘解析服务' : '当前无法解析这个网盘链接';
  final messages = <String>[
    if (both) ...[
      if (localReason != null) _reasonMessage(localReason),
      if (onlineReason != null) _reasonMessage(onlineReason),
    ] else if (route.reason == PanRouteReason.localServiceUnavailable ||
        route.reason == PanRouteReason.localUnsupportedPlatform ||
        route.reason == PanRouteReason.localNotInstalled ||
        route.reason == PanRouteReason.localDisabled ||
        route.reason == PanRouteReason.localRuntimeUnavailable ||
        route.reason == PanRouteReason.localProviderUnsupported ||
        route.reason == PanRouteReason.localOperationUnsupported ||
        route.reason == PanRouteReason.localLoginRequired ||
        route.reason == PanRouteReason.builtInCloudUnsupported)
      _reasonMessage(localReason ?? route.reason!)
    else
      _reasonMessage(onlineReason ?? route.reason!),
  ];

  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: Text(title),
      content: Text(messages.join('\n')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
        if (localReason == PanRouteReason.localLoginRequired)
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'local'),
            child: const Text('管理网盘账号'),
          )
        else if (localReason != null &&
            localReason != PanRouteReason.localProviderUnsupported &&
            localReason != PanRouteReason.localOperationUnsupported &&
            localReason != PanRouteReason.builtInCloudUnsupported)
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'local'),
            child: const Text('插件中心'),
          ),
        if (both || route.reason == PanRouteReason.onlineNotConfigured)
          FilledButton.tonal(
            onPressed: () => Navigator.pop(ctx, 'online'),
            child: const Text('配置 push_agent'),
          ),
      ],
    ),
  );
  if (action == 'local') {
    if (localReason == PanRouteReason.localLoginRequired) {
      if (Get.isRegistered<MainController>()) {
        Get.until((route) => route.isFirst);
        final main = Get.find<MainController>();
        final index = main.indexOfNavigationBarType(NavigationBarType.cloud);
        if (index >= 0) main.switchPage(index);
      }
    } else {
      await Get.toNamed(AppPages.pluginCenter);
    }
  } else if (action == 'online') {
    await Get.toNamed(AppPages.manualSource);
  }
}

String _reasonMessage(PanRouteReason reason) => switch (reason) {
  PanRouteReason.localNotInstalled => '本地网盘驱动尚未安装。',
  PanRouteReason.localDisabled => '本地网盘驱动已关闭，请先在插件中心开启。',
  PanRouteReason.localRuntimeUnavailable => '本地网盘驱动依赖的 Node.js 运行时不可用。',
  PanRouteReason.localServiceUnavailable => '本地网盘驱动服务未就绪，请查看插件中心服务日志。',
  PanRouteReason.localProviderUnsupported => '当前版本的本地网盘驱动暂不支持该网盘。',
  PanRouteReason.localOperationUnsupported => '当前版本的本地网盘驱动暂不支持这个操作。',
  PanRouteReason.localLoginRequired => '本次播放需要先登录对应网盘账号。',
  PanRouteReason.builtInCloudUnsupported => '内置网盘暂不支持解析这个网盘分享链接。',
  PanRouteReason.onlineNotConfigured => '尚未配置 push_agent 爬虫源。',
  PanRouteReason.onlineInvalidApi => 'push_agent 线路的 api 地址无效，请修正爬虫源配置。',
  PanRouteReason.localUnsupportedPlatform ||
  PanRouteReason.bothUnavailable => '请安装本地网盘驱动，或配置 push_agent 爬虫源。',
};

Future<void> _showMessage(
  BuildContext context, {
  required String title,
  required String message,
}) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    constraints: Style.dialogMaxWidthConstraints,
    title: Text(title),
    content: Text(message),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('知道了'),
      ),
    ],
  ),
);

void showPanUnavailableToast(String message) {
  SmartDialog.showToast(message);
}
