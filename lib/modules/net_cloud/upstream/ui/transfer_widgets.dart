import 'package:flutter/material.dart';
import 'package:yuanying/modules/net_cloud/widgets/cloud_transfer_ui.dart';
import 'common.dart';

/// 上传与跨盘共用的任务卡，与下载任务保持同一视觉结构。
class TransferTaskRow extends StatelessWidget {
  const TransferTaskRow({
    super.key,
    required this.rowKey,
    required this.name,
    required this.directory,
    required this.onTap,
    required this.statusLabel,
    required this.statusColor,
    required this.meta,
    required this.location,
    required this.progress,
    required this.trailing,
    required this.platformMark,
    this.badge,
    this.failed = false,
  });

  final Key rowKey;
  final String name;
  final bool directory;
  final VoidCallback? onTap;
  final String statusLabel, location;
  final Color statusColor;
  final Widget meta, progress, trailing, platformMark;
  final Widget? badge;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final base = backgroundSurface(context, color: colors.surface);
    final cardColor = failed
        ? Color.alphaBlend(
            colors.errorContainer.withValues(alpha: .16),
            base,
          )
        : base;
    return Material(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(
          color: failed
              ? colors.error.withValues(alpha: .32)
              : border(context).withValues(alpha: .78),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 11, 15),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 80),
            child: Row(
              children: [
                CloudTransferFileTile(name: name, directory: directory),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            constraints: const BoxConstraints(
                              minHeight: 23,
                              maxWidth: 140,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: .13),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  statusLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 10,
                                    height: 1,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 6),
                            badge!,
                          ],
                        ],
                      ),
                      const SizedBox(height: 7),
                      meta,
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: 13,
                            color: colors.onSurfaceVariant.withValues(
                              alpha: .78,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.onSurfaceVariant.withValues(
                                  alpha: .84,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          platformMark,
                        ],
                      ),
                      progress,
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TransferFilterBar extends StatelessWidget {
  const TransferFilterBar({
    super.key,
    required this.entries,
    required this.selected,
    required this.onSelected,
    required this.accent,
    required this.keyPrefix,
  });
  final List<(String, int)> entries;
  final int selected;
  final ValueChanged<int>? onSelected;
  final Color accent;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        for (var i = 0; i < entries.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: Semantics(
              selected: selected == i,
              button: true,
              child: InkWell(
                key: ValueKey('$keyPrefix-$i'),
                onTap: onSelected == null ? null : () => onSelected!(i),
                borderRadius: BorderRadius.circular(6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Text(
                        i == 0
                            ? entries[i].$1
                            : '${entries[i].$1} ${entries[i].$2}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected == i
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected == i ? accent : secondary(context),
                        ),
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 2,
                      width: 18,
                      decoration: BoxDecoration(
                        color: selected == i ? accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class TransferActionButton extends StatelessWidget {
  const TransferActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: color.withValues(alpha: onPressed == null ? .04 : .12),
      foregroundColor: onPressed == null ? secondary(context) : color,
      minimumSize: const Size(40, 40),
      maximumSize: const Size(40, 40),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: Icon(icon, size: 20),
  );
}
