import 'package:flutter/material.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';
import 'package:yuanying/modules/live/widgets/live_option_sheet.dart';

typedef LiveLineSelected = Future<void> Function(int index);

class LiveLineButton extends StatelessWidget {
  final LiveChannel channel;
  final bool onDark;
  final LiveLineSelected onSelected;
  final int? currentIndex;

  const LiveLineButton({
    super.key,
    required this.channel,
    required this.onSelected,
    this.onDark = false,
    this.currentIndex,
  });

  @override
  Widget build(BuildContext context) {
    if (channel.urls.length < 2) return const SizedBox.shrink();
    final effectiveIndex = (currentIndex ?? channel.currentUrlIndex)
        .clamp(0, channel.urls.length - 1)
        .toInt();
    final colorScheme = Theme.of(context).colorScheme;
    final color = onDark ? Colors.white : colorScheme.primary;
    return TextButton.icon(
      onPressed: () async {
        final selected = await showLiveLineSheet(
          context: context,
          channel: channel,
          currentIndex: effectiveIndex,
        );
        if (!context.mounted ||
            selected == null ||
            selected == effectiveIndex) {
          return;
        }
        await onSelected(selected);
      },
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.playlist_play_rounded, size: 18),
      label: Text(
        '${effectiveIndex + 1}/${channel.urls.length}',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

Future<int?> showLiveLineSheet({
  required BuildContext context,
  required LiveChannel channel,
  int? currentIndex,
}) {
  final effectiveIndex = (currentIndex ?? channel.currentUrlIndex)
      .clamp(0, channel.urls.length - 1)
      .toInt();
  return showModalBottomSheet<int>(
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
      final maxHeight = liveSheetMaxHeight(
        sheetContext,
        preferred: 460,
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
                title: '播放线路',
                countText: '${channel.urls.length} 条',
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                  itemCount: channel.urls.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final selected = index == effectiveIndex;
                    return LiveSheetTile(
                      icon: selected
                          ? Icons.check_circle_rounded
                          : Icons.play_circle_outline_rounded,
                      title: '线路 ${index + 1}',
                      subtitle: selected ? '当前正在使用此线路' : '切换到此播放线路',
                      selected: selected,
                      enabled: !selected,
                      badge: selected ? '当前' : null,
                      onTap: () => Navigator.of(sheetContext).pop(index),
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
