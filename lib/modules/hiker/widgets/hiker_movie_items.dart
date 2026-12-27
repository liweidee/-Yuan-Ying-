part of 'hiker_list_renderer.dart';

class _MovieItem extends StatelessWidget {
  const _MovieItem({
    required this.item,
    required this.type,
    required this.onTap,
    this.immersiveTheme = false,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;
  final bool immersiveTheme;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    if (type == 'movie_1_vertical_pic_blur') {
      return _TapSurface(
        onTap: onTap,
        child: _MovieBlurCard(
          item: item,
          immersiveTheme: immersiveTheme,
        ),
      );
    }
    if (type == 'movie_1' || type == 'movie_1_left_pic') {
      final picture = SizedBox(
        width: 130,
        height: 90,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: _HikerImage(url: item.pic, fallbackReferer: imageReferer),
        ),
      );
      final text = Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: _MovieText(
            item: item,
            titleFontSize: 14,
            descFontSize: 14,
            descMaxLines: 2,
            descGap: 10,
            fixedHeight: 90,
            descAtBottom: true,
          ),
        ),
      );
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          key: ValueKey('hiker-movie-row-spacing-$type'),
          padding: type == 'movie_1'
              ? const EdgeInsets.only(top: 10, bottom: 11)
              : const EdgeInsets.only(top: 15, bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: type == 'movie_1'
                ? [text, picture, const SizedBox(width: 10)]
                : [const SizedBox(width: 10), picture, text],
          ),
        ),
      );
    }
    if (type == 'movie_1_vertical_pic') {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          key: const ValueKey('hiker-movie-vertical-spacing'),
          padding: const EdgeInsets.only(top: 12, bottom: 1.2),
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: 5, bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 95,
                  height: 130,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _HikerImage(
                      url: item.pic,
                      fallbackReferer: imageReferer,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MovieText(
                    item: item,
                    titleFontSize: 14,
                    descFontSize: 14,
                    descMaxLines: 3,
                    descGap: 15,
                    titleMinHeight: 40,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _MovieGridCard(
      key: const ValueKey('hiker-movie-grid-card'),
      item: item,
      type: type,
      imageHeight: type == 'movie_2' ? 120 : 150,
      descFontSize: type.startsWith('movie_3') ? 14 : 12,
      descAlignment: type == 'movie_2' ? TextAlign.end : TextAlign.center,
      marquee: type == 'movie_3_marquee',
      onTap: onTap,
    );
  }
}

class _MovieGridCard extends StatelessWidget {
  const _MovieGridCard({
    super.key,
    required this.item,
    required this.type,
    required this.imageHeight,
    required this.descFontSize,
    required this.descAlignment,
    required this.marquee,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final double imageHeight;
  final double descFontSize;
  final TextAlign descAlignment;
  final bool marquee;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    final showDesc =
        item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null';
    return _TapSurface(
      onTap: onTap,
      filled: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: imageHeight,
            child: ClipRRect(
              key: const ValueKey('hiker-movie-image-clip'),
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _HikerImage(url: item.pic, fallbackReferer: imageReferer),
                  if (showDesc)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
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
                        child: Padding(
                          padding: type.startsWith('movie_3')
                              ? const EdgeInsets.fromLTRB(4, 5, 4, 2)
                              : const EdgeInsets.all(5),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-movie-grid-desc'),
                            maxLines: 1,
                            textAlign: descAlignment,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: descFontSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (hikerPlainText(item.title).trim().isNotEmpty)
            Padding(
              key: const ValueKey('hiker-movie-grid-title'),
              padding: const EdgeInsets.all(4),
              child: marquee
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Center(
                        child: HikerStyledText(
                          item.title,
                          maxLines: 1,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    )
                  : HikerStyledText(
                      item.title,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14),
                    ),
            ),
        ],
      ),
    );
  }
}

class _MovieBlurCard extends StatelessWidget {
  const _MovieBlurCard({
    required this.item,
    this.immersiveTheme = false,
  });

  final HikerItem item;
  final bool immersiveTheme;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final topInset = immersiveTheme
        ? (statusBarHeight > 0 ? statusBarHeight : 21.0) + 64.0
        : 85.0;
    final fadeColor = colors.surface;
    final gradientColors = [
      fadeColor.withValues(alpha: 0),
      fadeColor.withValues(alpha: 0),
      fadeColor.withValues(alpha: 0),
      fadeColor.withValues(alpha: 0.5),
      fadeColor,
      fadeColor,
    ];
    return Stack(
      key: const ValueKey('hiker-movie-blur-card'),
      children: [
        Positioned.fill(
          child: ColoredBox(
            color: dark
                ? const Color(0xFF1B1B1B)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
        Positioned.fill(
          child: Padding(
            // ImageFiltered 的模糊边缘会在取整后的底边渗出一行深色像素；
            // 883 的渐变底部本来就是纯 surface，因此让背景在底边前 1dp
            // 收住，再由渐变/底部实色收尾。
            padding: EdgeInsets.only(bottom: item.extra.gradient ? 1 : 0),
            child: _MovieBlurBackdrop(
              url: item.pic,
              fallbackReferer: imageReferer,
            ),
          ),
        ),
        Positioned.fill(
          child: ColoredBox(
            key: const ValueKey('hiker-movie-blur-scrim'),
            color: dark ? const Color(0x80000000) : const Color(0x80FFFFFF),
          ),
        ),
        if (item.extra.gradient)
          Positioned.fill(
            child: DecoratedBox(
              key: const ValueKey('hiker-movie-blur-gradient'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  stops: const [0, 0.2, 0.4, 0.6, 0.8, 1],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(0, topInset, 0, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 15),
              SizedBox(
                key: const ValueKey('hiker-movie-blur-cover'),
                width: 95,
                height: 130,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _HikerImage(
                    url: item.pic,
                    fallbackReferer: imageReferer,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 9, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HikerStyledText(
                        item.title,
                        key: const ValueKey('hiker-movie-blur-title'),
                        maxLines: 3,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 14,
                        ),
                      ),
                      if (item.desc.isNotEmpty &&
                          item.desc != '*' &&
                          item.desc != 'null')
                        Padding(
                          padding: const EdgeInsets.only(top: 15),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-movie-blur-desc'),
                            maxLines: 3,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 14,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (item.extra.gradient)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 1,
            child: ColoredBox(
              key: const ValueKey('hiker-movie-blur-bottom-mask'),
              color: fadeColor,
            ),
          ),
      ],
    );
  }
}

class _MovieBlurBackdrop extends StatelessWidget {
  const _MovieBlurBackdrop({
    required this.url,
    required this.fallbackReferer,
  });

  final String url;
  final String fallbackReferer;

  // 883 先将封面缩到 1/12 再模糊；高半径配合边缘钳制可避免透明边发白。
  static const double _sigma = 160;
  // 补偿 sRGB 高半径模糊造成的灰白化，使背景主色与 883 对齐。
  static const Color _tone = Color(0xFFECE2DF);

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(_tone, BlendMode.multiply),
        child: ImageFiltered(
          key: const ValueKey('hiker-movie-blur-filter'),
          imageFilter: ui.ImageFilter.blur(
            sigmaX: _sigma,
            sigmaY: _sigma,
            tileMode: ui.TileMode.clamp,
          ),
          child: _HikerImage(
            url: url,
            fallbackReferer: fallbackReferer,
            fit: BoxFit.cover,
            showErrorIcon: false,
          ),
        ),
      ),
    );
  }
}

class _MovieText extends StatelessWidget {
  const _MovieText({
    required this.item,
    required this.titleFontSize,
    required this.descFontSize,
    this.descMaxLines = 1,
    this.descGap = 0,
    this.titleMinHeight = 0,
    this.fixedHeight,
    this.descAtBottom = false,
  });

  final HikerItem item;
  final double titleFontSize;
  final double descFontSize;
  final int descMaxLines;
  final double descGap;
  final double titleMinHeight;
  final double? fixedHeight;
  final bool descAtBottom;

  @override
  Widget build(BuildContext context) {
    final showDesc =
        item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null';
    final title = ConstrainedBox(
      constraints: BoxConstraints(minHeight: titleMinHeight),
      child: HikerStyledText(
        item.title,
        key: const ValueKey('hiker-movie-row-title'),
        maxLines: 2,
        style: TextStyle(
          fontSize: titleFontSize,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
    final desc = HikerStyledText(
      item.desc,
      key: const ValueKey('hiker-movie-row-desc'),
      maxLines: descMaxLines,
      style: TextStyle(
        fontSize: descFontSize,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    if (fixedHeight == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          title,
          if (showDesc)
            Padding(
              padding: EdgeInsets.only(top: descGap),
              child: desc,
            ),
        ],
      );
    }
    if (!showDesc || !descAtBottom) {
      return SizedBox(
        key: const ValueKey('hiker-movie-row-text-box'),
        height: fixedHeight,
        child: Align(alignment: Alignment.topLeft, child: title),
      );
    }
    // 883 `item_movie_one_col_left_pic.xml` 中文字区高 90dp，标题在上沿，
    // AdaptiveTextView 正文 height=match_parent 且 gravity=bottom。
    return SizedBox(
      key: const ValueKey('hiker-movie-row-text-box'),
      height: fixedHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: descGap),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: desc,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
