import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/models/live/live_config.dart';
import 'package:yuanying/modules/live/controllers/live_controller.dart';
import 'package:yuanying/modules/live/services/live_config_service.dart';
import 'package:yuanying/modules/live/widgets/live_option_sheet.dart';

class LiveConfigButton extends StatelessWidget {
  final bool onDark;

  const LiveConfigButton({super.key, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '切换直播配置',
      icon: Icon(
        Icons.settings,
        size: 20,
        color: onDark ? Colors.white : colorScheme.primary,
      ),
      visualDensity: VisualDensity.compact,
      onPressed: () => _showConfigs(context),
    );
  }

  Future<void> _showConfigs(BuildContext context) async {
    final configs = LiveConfigService.configs();
    if (configs.isEmpty) {
      await Get.toNamed(AppPages.liveConfig);
      if (!context.mounted) return;
      await Get.find<LiveController>(tag: 'live').refreshChannels(
        showLoading: true,
      );
      return;
    }
    final selected = await showLiveConfigSheet(
      context: context,
      configs: configs,
      currentKey: LiveConfigService.currentKey,
    );
    if (!context.mounted || selected == null) return;
    if (selected == _manageConfigsValue) {
      await Get.toNamed(AppPages.liveConfig);
      if (!context.mounted) return;
      await Get.find<LiveController>(tag: 'live').refreshChannels(
        showLoading: true,
      );
      return;
    }
    if (selected == LiveConfigService.currentKey) return;

    await LiveConfigService.select(selected);
    if (!context.mounted) return;
    await Get.find<LiveController>(tag: 'live').refreshChannels(
      showLoading: true,
    );
    SmartDialog.showToast('已切换直播配置');
  }
}

const _manageConfigsValue = '__manage_live_configs__';

Future<String?> showLiveConfigSheet({
  required BuildContext context,
  required List<LiveConfig> configs,
  required String currentKey,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      final maxHeight = liveSheetMaxHeight(
        sheetContext,
        preferred: 440,
      );
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const LiveSheetDragHandle(),
              const SizedBox(height: 10),
              LiveSheetHeader(
                title: '直播配置',
                countText: '${configs.length} 个',
                action: TextButton.icon(
                  onPressed: () =>
                      Navigator.of(sheetContext).pop(_manageConfigsValue),
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.settings_outlined, size: 16),
                  label: const Text(
                    '管理',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                  itemCount: configs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final config = configs[index];
                    final selected = config.key == currentKey;
                    return LiveSheetTile(
                      icon: selected
                          ? Icons.check_circle_rounded
                          : Icons.live_tv_outlined,
                      title: config.name,
                      subtitle: selected ? '当前生效的直播配置' : '切换到此直播配置',
                      selected: selected,
                      enabled: !selected,
                      badge: selected ? '当前' : null,
                      onTap: () => Navigator.of(sheetContext).pop(config.key),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
