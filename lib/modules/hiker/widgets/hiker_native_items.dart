part of 'hiker_list_renderer.dart';

class _NativeMovieDetailHeader extends StatelessWidget {
  const _NativeMovieDetailHeader({required this.view});

  final HikerNativeView view;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = colors.surface;
    final backdropHeight = view
        .number('backdropHeight', 300)
        .clamp(180, 480)
        .toDouble();
    final topInset = view.number('topInset', 140).clamp(80, 240).toDouble();
    final titleSize = view.number('titleSize', 25).clamp(18, 32).toDouble();
    var cover = view.itemString(
      'cover',
      view.itemString('coverUrl'),
    );
    final rawHeaders = view.raw['imageHeaders'];
    if (cover.isNotEmpty && rawHeaders is Map && rawHeaders.isNotEmpty) {
      final headers = <String, String>{
        for (final entry in rawHeaders.entries)
          if (entry.value != null) entry.key.toString(): entry.value.toString(),
      };
      if (headers.isNotEmpty) {
        cover = '$cover@headers=${jsonEncode(headers)}';
      }
    }
    final title = view.itemString('title');
    final original = view.itemString('original');
    final meta = view.itemString('meta');
    final director = view.itemString('director');
    final actors = view.itemString('actors');
    final actorLabel = view.itemString('actorLabel', '主演');
    final score = view.itemNumber('score', 0);
    final ratingCount = view.itemNumber('ratingCount', 0).round();
    final credits = [
      if (director.isNotEmpty) '导演：$director',
      if (actors.isNotEmpty) '$actorLabel：$actors',
    ].join('\n');
    final veilColors = [
      surface.withValues(alpha: 0.18),
      surface.withValues(alpha: 0.42),
      surface.withValues(alpha: 0.8),
      surface,
    ];

    Widget buildBackdrop() {
      return ClipRect(
        key: const ValueKey('hiker-native-detail-backdrop'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: dark
                  ? colors.surfaceContainerHighest
                  : const Color(0xFFEEEEF2),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: 560,
                    child: _HikerImage(
                      url: cover,
                      width: constraints.maxWidth,
                      height: 560,
                      fit: BoxFit.fitWidth,
                      alignment: Alignment.topCenter,
                      showErrorIcon: false,
                    ),
                  ),
                );
              },
            ),
            DecoratedBox(
              key: const ValueKey('hiker-native-detail-veil'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: veilColors,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ColoredBox(
      key: const ValueKey('hiker-native-detail-header'),
      color: surface,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: backdropHeight),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: backdropHeight,
              child: buildBackdrop(),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, topInset, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HikerStyledText(
                              title,
                              key: const ValueKey(
                                'hiker-native-detail-title',
                              ),
                              maxLines: 2,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: titleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (original.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: HikerStyledText(
                                  original,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (score > 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 10, top: 9),
                          child: SizedBox(
                            width: 104,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        score.toStringAsFixed(1),
                                        key: const ValueKey(
                                          'hiker-native-detail-score',
                                        ),
                                        style: const TextStyle(
                                          color: Color(0xFFD95082),
                                          fontSize: 32,
                                          fontWeight: FontWeight.w700,
                                          height: 1,
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 12),
                                        child: Text(
                                          ' /10',
                                          style: TextStyle(
                                            color: colors.onSurfaceVariant,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (ratingCount > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '$ratingCount人评分',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: HikerStyledText(
                        meta,
                        key: const ValueKey('hiker-native-detail-meta'),
                        maxLines: 1,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  if (credits.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: HikerStyledText(
                        credits,
                        key: const ValueKey('hiker-native-detail-credits'),
                        maxLines: 2,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NativeFullCoverDetailHeader extends StatelessWidget {
  const _NativeFullCoverDetailHeader({required this.view});

  final HikerNativeView view;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surface = colors.surface;
    final title = view.itemString('title');
    final cover = view.itemString(
      'cover',
      view.itemString('coverUrl'),
    );
    final rawMeta = view.item['metaItems'];
    final metaItems = rawMeta is List
        ? rawMeta
              .map((value) => value.toString().trim())
              .where((value) => value.isNotEmpty)
              .toList(growable: false)
        : view
              .itemString('meta')
              .split(RegExp(r'\s*[·|]\s*'))
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .toList(growable: false);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final height = view
        .number('height', viewportHeight * 0.39)
        .clamp(240.0, 420.0)
        .toDouble();
    final fadeColors = [
      surface.withValues(alpha: 0),
      surface.withValues(alpha: 0),
      surface.withValues(alpha: 0.10),
      surface.withValues(alpha: 0.54),
      surface.withValues(alpha: 0.94),
      surface,
    ];
    return ClipRect(
      key: const ValueKey('hiker-full-cover-detail-header'),
      child: ColoredBox(
        color: surface,
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (cover.isNotEmpty) ...[
                Opacity(
                  opacity: 0.20,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                    child: _HikerImage(
                      key: const ValueKey('hiker-full-cover-detail-ambient'),
                      url: cover,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -0.2),
                      showErrorIcon: false,
                    ),
                  ),
                ),
                _HikerImage(
                  key: const ValueKey('hiker-full-cover-detail-image'),
                  url: cover,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.2),
                  showErrorIcon: false,
                ),
              ],
              DecoratedBox(
                key: const ValueKey('hiker-full-cover-detail-gradient'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: fadeColors,
                    stops: const [0, 0.28, 0.52, 0.72, 0.9, 1],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 0, 15, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title.isNotEmpty)
                        HikerStyledText(
                          title,
                          key: const ValueKey(
                            'hiker-full-cover-detail-title',
                          ),
                          maxLines: 2,
                          style: TextStyle(
                            color: colors.onSurface.withValues(alpha: 0.82),
                            fontSize: 21,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                            letterSpacing: 0.5,
                          ),
                        ),
                      if (metaItems.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          key: const ValueKey(
                            'hiker-full-cover-detail-meta',
                          ),
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            for (final item in metaItems)
                              HikerStyledText(
                                item,
                                maxLines: 1,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: 0.82,
                                  ),
                                  fontSize: 13,
                                  height: 1.3,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NativeExpandableIntro extends StatefulWidget {
  const _NativeExpandableIntro({required this.view});

  final HikerNativeView view;

  @override
  State<_NativeExpandableIntro> createState() => _NativeExpandableIntroState();
}

class _NativeExpandableIntroState extends State<_NativeExpandableIntro> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rawText = view.itemString('text');
    final plainText = hikerPlainText(rawText, preserveLines: true);
    final title = view.string('title', '剧情简介');
    final previewLines = view.integer('previewLines', 3).clamp(1, 30);
    final textSize = view.number('textSize', 14).clamp(10, 26).toDouble();
    final titleSize = view.number('titleSize', 15).clamp(10, 26).toDouble();
    final inset = view.number('inset', 16).clamp(0, 32).toDouble();
    final spacing = view.number('lineSpacing', 3).clamp(0, 16).toDouble();
    var textColor = _hikerColor(view.string('textColor')) ?? colors.onSurface;
    if (dark && textColor == const Color(0xFF333333)) {
      textColor = colors.onSurface;
    }
    final titleColor =
        _hikerColor(view.string('titleColor')) ?? _hikerColor('#22D59C')!;
    final moreColor =
        _hikerColor(view.string('moreColor')) ?? _hikerColor('#22D59C')!;
    final bodyStyle = TextStyle(
      color: textColor,
      fontSize: textSize,
      height: (textSize + spacing) / textSize,
    );
    final capsuleColor = dark
        ? colors.surfaceContainerHighest
        : const Color(0xFFF3F3F5);
    return Padding(
      key: const ValueKey('hiker-native-expandable-intro'),
      padding: EdgeInsets.fromLTRB(inset, 6, inset, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            HikerStyledText(
              title,
              maxLines: 1,
              style: TextStyle(
                color: titleColor,
                fontSize: titleSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (title.isNotEmpty) const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final painter = TextPainter(
                text: TextSpan(text: plainText, style: bodyStyle),
                maxLines: previewLines,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                ellipsis: '…',
              )..layout(maxWidth: constraints.maxWidth);
              final canExpand = painter.didExceedMaxLines;
              painter.dispose();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  HikerStyledText(
                    rawText,
                    key: const ValueKey('hiker-native-intro-body'),
                    maxLines: expanded ? null : previewLines,
                    style: bodyStyle,
                  ),
                  if (canExpand || expanded)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          button: true,
                          label: expanded ? '收起' : '展开全文',
                          child: GestureDetector(
                            key: const ValueKey('hiker-native-expand-more'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => expanded = !expanded),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: capsuleColor,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                child: Text(
                                  expanded ? '收起' : '展开全文',
                                  style: TextStyle(
                                    color: moreColor,
                                    fontSize: 12,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NativeFloatingCategories extends StatelessWidget {
  const _NativeFloatingCategories({
    required this.item,
    required this.view,
    required this.onOpen,
  });

  final HikerItem item;
  final HikerNativeView view;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final groups = <Map<String, dynamic>>[
      for (final value in (view.raw['groups'] as List? ?? const []))
        if (value is Map)
          value.map((key, value) => MapEntry(key.toString(), value)),
    ];
    if (groups.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final rowHeight = view.number('rowHeight', 44).clamp(36, 64);
    final maxHeight = view.number('maxHeight', 360).clamp(120, 600).toDouble();
    return Container(
      key: const ValueKey('hiker-native-floating-categories'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final group in groups)
              _NativeFloatingCategoryRow(
                item: item,
                group: group,
                rowHeight: rowHeight.toDouble(),
                onOpen: onOpen,
              ),
          ],
        ),
      ),
    );
  }
}

class _NativeFloatingCategoryRow extends StatelessWidget {
  const _NativeFloatingCategoryRow({
    required this.item,
    required this.group,
    required this.rowHeight,
    required this.onOpen,
  });

  final HikerItem item;
  final Map<String, dynamic> group;
  final double rowHeight;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rawTitle = group['title']?.toString().trim() ?? '';
    final genericTitle = rawTitle.replaceFirst(RegExp(r'[：:]$'), '') == '分类';
    final title = genericTitle ? '' : rawTitle;
    final selected = group['selected']?.toString() ?? '';
    final entries = group['items'] is List
        ? (group['items'] as List)
              .whereType<Map>()
              .map(
                (value) => value.map(
                  (key, value) => MapEntry(key.toString(), value),
                ),
              )
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: [
          if (title.isNotEmpty)
            SizedBox(
              width: 64,
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in entries)
                    _NativeFloatingCategoryButton(
                      item: item,
                      entry: entry,
                      selected: entry['id']?.toString() == selected,
                      onOpen: onOpen,
                    ),
                ],
              ),
            ),
          ),
          if (entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: HikerExpandButton(
                key: ValueKey(
                  'hiker-native-category-expand-${title.isEmpty ? 'default' : title}',
                ),
                onPressed: () => _showExpanded(context, entries),
              ),
            ),
        ],
      ),
    );
  }

  HikerItem _entryItem(Map<String, dynamic> entry) {
    return item.copyWith({
      'title': entry['title']?.toString() ?? '',
      'url': entry['url']?.toString() ?? entry['actionUrl']?.toString() ?? '',
      'col_type': 'text_1',
    });
  }

  Future<void> _showExpanded(
    BuildContext context,
    List<Map<String, dynamic>> entries,
  ) async {
    final colors = Theme.of(context).colorScheme;
    final value = await showHikerChoiceGridDialog<Map<String, dynamic>>(
      context: context,
      entries: [
        for (final entry in entries)
          HikerChoiceEntry(
            value: entry,
            label: entry['title']?.toString() ?? '',
            selected: entry['id']?.toString() == group['selected']?.toString(),
            builder: (context) => HikerStyledText(
              entry['title']?.toString() ?? '',
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: entry['id']?.toString() == group['selected']?.toString()
                    ? colors.primary
                    : colors.onSurface,
                fontWeight:
                    entry['id']?.toString() == group['selected']?.toString()
                    ? FontWeight.w600
                    : null,
              ),
            ),
          ),
      ],
    );
    if (value == null || !context.mounted) return;
    onOpen(_entryItem(value));
  }
}

class _NativeFloatingCategoryButton extends StatelessWidget {
  const _NativeFloatingCategoryButton({
    required this.item,
    required this.entry,
    required this.selected,
    required this.onOpen,
  });

  final HikerItem item;
  final Map<String, dynamic> entry;
  final bool selected;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = entry['title']?.toString() ?? '';
    final url =
        entry['url']?.toString() ?? entry['actionUrl']?.toString() ?? '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: url.isEmpty
          ? null
          : () => onOpen(
              item.copyWith({
                'title': title,
                'url': url,
                'col_type': 'text_1',
              }),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          title,
          maxLines: 1,
          style: TextStyle(
            color: selected ? colors.primary : colors.onSurface,
            fontSize: 16,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

Color? _hikerColor(String value) {
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  return parsed == null ? null : Color(parsed);
}

class _NativeCarouselItem extends StatefulWidget {
  const _NativeCarouselItem({
    required this.item,
    required this.carousel,
    required this.onOpen,
  });

  final HikerItem item;
  final HikerNativeCarousel carousel;
  final ValueChanged<HikerItem> onOpen;

  @override
  State<_NativeCarouselItem> createState() => _NativeCarouselItemState();
}

class _NativeCarouselItemState extends State<_NativeCarouselItem> {
  late final PageController _pageController;
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    if (widget.carousel.autoplay && widget.carousel.items.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted || !_pageController.hasClients) return;
        final next = _index + 1;
        if (next >= widget.carousel.items.length) {
          if (widget.carousel.noLoop) {
            _timer?.cancel();
            return;
          }
          _pageController.animateToPage(
            0,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        } else {
          _pageController.animateToPage(
            next,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final carousel = widget.carousel;
    final height = carousel.fixedHeight > 0
        ? carousel.fixedHeight
        : carousel.height;
    final radius = BorderRadius.circular(carousel.cornerRadius);
    return Padding(
      key: const ValueKey('hiker-native-carousel'),
      padding: EdgeInsets.fromLTRB(carousel.inset, 6, carousel.inset, 6),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: carousel.items.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) {
                final entry = carousel.items[index];
                final headers = carousel.imageHeaders;
                final pic = headers.isEmpty
                    ? entry.pic
                    : '${entry.pic}@headers=${jsonEncode(headers)}';
                return GestureDetector(
                  onTap: () => widget.onOpen(
                    widget.item.copyWith({
                      'title': entry.title,
                      'url': entry.url,
                      'pic': entry.pic,
                    }),
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _HikerImage(url: pic),
                        if (carousel.style == 'overlay')
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Color(0xAA000000),
                                ],
                              ),
                            ),
                          ),
                        if (entry.title.isNotEmpty)
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                18,
                              ),
                              child: HikerStyledText(
                                entry.title,
                                maxLines: 2,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (carousel.items.length > 1)
              Positioned(
                right: 10,
                bottom: 8,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        var index = 0;
                        index < carousel.items.length;
                        index++
                      )
                        AnimatedContainer(
                          key: ValueKey('hiker-carousel-dot-$index'),
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: index == _index
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
