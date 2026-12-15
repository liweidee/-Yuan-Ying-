part of 'hiker_list_renderer.dart';

class _PictureItem extends StatelessWidget {
  const _PictureItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (type == 'pic_1_center') {
      return _TapSurface(
        onTap: onTap,
        child: Center(
          child: _HikerImage(
            url: item.pic,
            fit: BoxFit.contain,
          ),
        ),
      );
    }
    if (type == 'pic_1_full') {
      return _TapSurface(
        onTap: onTap,
        child: _HikerImage(url: item.pic),
      );
    }
    if (type == 'pic_2') {
      return _TapSurface(
        onTap: onTap,
        filled: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 5 / 3,
              key: const ValueKey('hiker-pic-2-image'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _HikerImage(url: item.pic),
                  if (item.desc.isNotEmpty &&
                      item.desc != '*' &&
                      item.desc != 'null')
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.55),
                            ],
                            stops: const [0, 1],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-pic-2-desc'),
                            maxLines: 1,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (item.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(4),
                child: HikerStyledText(
                  item.title,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
          ],
        ),
      );
    }
    if (type == 'pic_2_card') {
      return _TapSurface(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _HikerImage(url: item.pic),
                if (item.title.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(5, 10, 5, 5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.58),
                          ],
                          stops: const [0, 1],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                      child: HikerStyledText(
                        item.title,
                        maxLines: 2,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (type == 'pic_3' || type == 'pic_3_square') {
      return _TapSurface(
        onTap: onTap,
        filled: true,
        child: _HikerImage(
          url: item.pic,
          aspectRatio: type == 'pic_3_square' ? 1 : 3 / 4,
        ),
      );
    }
    if (type == 'pic_1') {
      return _TapSurface(
        onTap: onTap,
        child: _picOneContent(context),
      );
    }
    if (type == 'pic_1_card') {
      return _TapSurface(
        onTap: onTap,
        child: _picOneContent(context, roundedCover: true),
      );
    }
    final image = switch (type) {
      _ => _HikerImage(url: item.pic, aspectRatio: 3 / 4),
    };
    final showTitle = type == 'pic_2';
    final showDesc = type == 'pic_2';
    return _TapSurface(
      onTap: onTap,
      filled: type == 'pic_3' || type == 'pic_3_square',
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            image,
            if (showTitle && item.title.isNotEmpty) ...[
              const SizedBox(height: 8),
              HikerStyledText(
                item.title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (showDesc &&
                item.desc.isNotEmpty &&
                item.desc != '*' &&
                item.desc != 'null') ...[
              const SizedBox(height: 5),
              HikerStyledText(
                item.desc,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _picOneContent(
    BuildContext context, {
    bool roundedCover = false,
  }) {
    Widget cover = AspectRatio(
      key: const ValueKey('hiker-pic-one-cover'),
      aspectRatio: 2,
      child: _HikerImage(
        url: item.pic,
        fallbackReferer: _hikerImageReferer(item),
      ),
    );
    if (roundedCover) {
      cover = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: cover,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          key: const ValueKey('hiker-pic-one-result'),
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cover,
              if (item.title.isNotEmpty) ...[
                const SizedBox(height: 10),
                HikerStyledText(
                  item.title,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    height: 1.2,
                  ),
                ),
              ],
              if (item.desc.isNotEmpty &&
                  item.desc != '*' &&
                  item.desc != 'null') ...[
                const SizedBox(height: 10),
                HikerStyledText(
                  item.desc,
                  maxLines: 3,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        ColoredBox(
          key: const ValueKey('hiker-pic-one-gap'),
          color: HikerStyleTokens.lineBlankFor(context),
          child: const SizedBox(height: 12, width: double.infinity),
        ),
      ],
    );
  }
}

class _CardPictureItem extends StatelessWidget {
  const _CardPictureItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final center = type == 'card_pic_3_center';
    if (type == 'card_pic_3' || type == 'card_pic_3_center') {
      final titleMinHeight = MediaQuery.textScalerOf(context).scale(40);
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _HikerImage(url: item.pic),
            ],
          ),
        ),
      );
      return _TapSurface(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            image,
            if (item.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: ConstrainedBox(
                  key: const ValueKey('hiker-card-pic-3-title'),
                  constraints: BoxConstraints(minHeight: titleMinHeight),
                  child: Align(
                    alignment: center ? Alignment.topCenter : Alignment.topLeft,
                    child: HikerStyledText(
                      item.title,
                      maxLines: 2,
                      textAlign: center ? TextAlign.center : TextAlign.start,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    final blur = int.tryParse(item.desc.trim())?.clamp(0, 25) ?? 15;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (blur > 0)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: blur.toDouble(),
                sigmaY: blur.toDouble(),
              ),
              child: _HikerImage(url: item.pic),
            )
          else
            _HikerImage(url: item.pic),
          if (item.title.isNotEmpty)
            Align(
              alignment: center ? Alignment.center : Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: HikerStyledText(
                  item.title,
                  maxLines: 2,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (type == 'card_pic_1') {
          final oneColumnHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : ((constraints.maxWidth - 45) / 3).clamp(
                  70.0,
                  constraints.maxWidth,
                );
          return _TapSurface(
            onTap: onTap,
            child: SizedBox(
              key: const ValueKey('hiker-card-pic-1-height'),
              height: oneColumnHeight,
              child: card,
            ),
          );
        }
        return _TapSurface(
          onTap: onTap,
          child: constraints.hasBoundedHeight
              ? card
              : AspectRatio(aspectRatio: 1, child: card),
        );
      },
    );
  }
}
