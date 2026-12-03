import 'package:flutter/material.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

class MobileMoreNavigationSheet extends StatelessWidget {
  const MobileMoreNavigationSheet({
    super.key,
    required this.entries,
    required this.selectedPageIndex,
    required this.onSelected,
  });

  final List<MobileNavEntry> entries;
  final int selectedPageIndex;
  final ValueChanged<MobileNavEntry> onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outline.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
              child: Row(
                children: [
                  Text(
                    '更多标签页',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final type = entry.type;
                  if (type == null) return const SizedBox.shrink();
                  final selected = entry.pageIndex == selectedPageIndex;
                  return ListTile(
                    leading: Icon(
                      type.icon.icon,
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      type.label,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colorScheme.outline,
                    ),
                    onTap: () => onSelected(entry),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
