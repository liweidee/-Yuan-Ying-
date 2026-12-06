import 'package:flutter/material.dart';

class WebTabLinkCardAction {
  final IconData? icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool primary;

  const WebTabLinkCardAction({
    this.icon,
    required this.tooltip,
    required this.onPressed,
    this.primary = false,
  });
}

class WebTabLinkCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String url;
  final String? badge;
  final List<String> meta;
  final List<WebTabLinkCardAction> actions;

  const WebTabLinkCard({
    super.key,
    required this.icon,
    required this.title,
    required this.url,
    required this.actions,
    this.badge,
    this.meta = const [],
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 21, color: cs.onPrimaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (badge != null && badge!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: cs.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: cs.outline),
                  ),
                  if (meta.any((item) => item.isNotEmpty)) ...[
                    const SizedBox(height: 3),
                    Text(
                      meta.where((item) => item.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: cs.primary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 4),
            for (final action in actions)
              action.primary
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FilledButton(
                        onPressed: action.onPressed,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 36),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(action.tooltip),
                      ),
                    )
                  : IconButton(
                      tooltip: action.tooltip,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(action.icon ?? Icons.more_horiz, size: 20),
                      onPressed: action.onPressed,
                    ),
          ],
        ),
      ),
    );
  }
}
