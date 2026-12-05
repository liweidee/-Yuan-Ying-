import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/live/controllers/live_controller.dart';
import 'package:yuanying/modules/live/widgets/channel_logo.dart';
import 'package:yuanying/modules/live/widgets/live_config_selector.dart';

class LiveDesktopChannelPanel extends StatelessWidget {
  const LiveDesktopChannelPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<LiveController>(tag: 'live');
    final colorScheme = Theme.of(context).colorScheme;
    return Obx(() {
      final channel = ctrl.currentChannel.value;
      if (channel == null) {
        return Center(
          child: Text(
            '未选择频道',
            style: TextStyle(fontSize: 13, color: colorScheme.outline),
          ),
        );
      }
      final programmes = ctrl.todayProgrammes;
      final current = ctrl.currentProgramme;
      final next = ctrl.nextProgramme;
      final subtitle = ctrl.epgLoading.value
          ? '节目单加载中...'
          : ctrl.epgError.value.isNotEmpty
          ? ctrl.epgError.value
          : current != null
          ? '正在播 · ${current.startLabel}-${current.stopLabel} ${current.title}'
          : '暂无节目单信息';

      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                ChannelLogo(url: ctrl.currentLogoUrl, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
                const LiveConfigButton(),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colorScheme.outline.withValues(alpha: 0.1),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Row(
                children: [
                  Text(
                    '下一档',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.outline,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${next.startLabel}  ${next.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: programmes.isEmpty
                ? Center(
                    child: ctrl.epgLoading.value
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.primary,
                            ),
                          )
                        : Text(
                            ctrl.epgError.value.isNotEmpty
                                ? ctrl.epgError.value
                                : '暂无节目单信息',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.outline,
                            ),
                          ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    itemCount: programmes.length,
                    itemBuilder: (context, index) {
                      final programme = programmes[index];
                      final now = DateTime.now();
                      final isCurrent = programme.isPlayingAt(now);
                      final isEnded = programme.stop.isBefore(now);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? colorScheme.primary.withValues(alpha: 0.08)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 92,
                              child: Text(
                                '${programme.startLabel}-${programme.stopLabel}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isCurrent
                                      ? colorScheme.primary
                                      : colorScheme.outline,
                                  fontWeight: isCurrent
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                programme.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isCurrent
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: isCurrent
                                      ? colorScheme.primary
                                      : isEnded
                                      ? colorScheme.outline
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ),
                            if (isCurrent) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '正在播',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    });
  }
}
