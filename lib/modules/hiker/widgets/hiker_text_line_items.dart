part of 'hiker_list_renderer.dart';

class _HikerLineBoundary extends StatelessWidget {
  const _HikerLineBoundary({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: const ValueKey('hiker-line-boundary'),
      fit: StackFit.passthrough,
      children: [
        child,
        const Positioned(
          left: 15,
          right: 15,
          bottom: 0,
          child: IgnorePointer(
            child: SizedBox(
              key: ValueKey('hiker-line-boundary-divider'),
              height: 1.2,
              child: ColoredBox(color: HikerStyleTokens.divider),
            ),
          ),
        ),
      ],
    );
  }
}

class _HikerLineItem extends StatelessWidget {
  const _HikerLineItem();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 15),
      child: SizedBox(
        key: ValueKey('hiker-line-spacing'),
        height: 1.2,
        child: Divider(
          height: 1.2,
          thickness: 1.2,
          color: HikerStyleTokens.divider,
        ),
      ),
    );
  }
}

class _HikerLineBlankItem extends StatelessWidget {
  const _HikerLineBlankItem();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      key: const ValueKey('hiker-line-blank'),
      color: HikerStyleTokens.lineBlankFor(context),
      child: const SizedBox(height: 12, width: double.infinity),
    );
  }
}

class _TextItem extends StatelessWidget {
  const _TextItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = const {
      'text_2',
      'text_3',
      'text_4',
      'text_5',
    }.contains(type);
    final alignLeft = item.extra.textAlign.toLowerCase() == 'left';
    final alignment = compact && !alignLeft
        ? TextAlign.center
        : type == 'text_center_1'
        ? TextAlign.center
        : TextAlign.start;
    final colors = Theme.of(context).colorScheme;
    final explicitColor = item.extra.textColor == 0
        ? null
        : Color(item.extra.textColor);
    final selectedColor = item.selected ? HikerStyleTokens.selectedText : null;
    final compactColor =
        explicitColor ??
        (item.selected
            ? colors.primary
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFAAAAAA)
            : HikerStyleTokens.textSecondary);
    final explicitBackground = _parseHikerColor(
      item.extra.backgroundColor,
    );
    final compactFill =
        explicitBackground ??
        (item.selected
            ? colors.primaryContainer.withValues(alpha: 0.68)
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF2D2D2D)
            : HikerStyleTokens.compactFill);
    if (compact) {
      return SizedBox(
        key: ValueKey('hiker-compact-$type'),
        height: 40,
        child: _TapSurface(
          onTap: onTap,
          filled: true,
          fillColor: compactFill,
          cornerRadius: 8,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: type == 'text_5' ? 5 : 10,
            ),
            child: Align(
              alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
              child: HikerStyledText(
                item.title,
                key: const ValueKey('hiker-compact-text-label'),
                maxLines: 1,
                textAlign: alignment,
                style: TextStyle(
                  fontSize: switch (type) {
                    'text_3' ||
                    'text_4' => HikerStyleTokens.textCompactFontSize,
                    'text_5' => 15,
                    _ => HikerStyleTokens.textCompactFontSize,
                  },
                  color: compactColor,
                  fontWeight: item.selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final hasDesc =
        item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null';
    final centered = type == 'text_center_1';
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        key: ValueKey('hiker-text-spacing-$type'),
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 1.2),
        child: Column(
          crossAxisAlignment: centered
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: HikerStyledText(
                item.title,
                key: const ValueKey('hiker-text-title'),
                maxLines: 3,
                textAlign: alignment,
                style: TextStyle(
                  fontSize: HikerStyleTokens.textOneFontSize,
                  fontWeight: FontWeight.w500,
                  color: explicitColor ?? selectedColor,
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (hasDesc)
              Padding(
                padding: type == 'text_center_1'
                    ? const EdgeInsets.fromLTRB(4, 0, 4, 4)
                    : const EdgeInsets.all(4),
                child: HikerStyledText(
                  item.desc,
                  maxLines: 3,
                  textAlign: alignment,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (hasDesc && type != 'text_center_1') const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
