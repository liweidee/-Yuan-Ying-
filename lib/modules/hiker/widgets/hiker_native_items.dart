part of 'hiker_list_renderer.dart';

class _NativeMovieDetailHeader extends StatelessWidget {
  const _NativeMovieDetailHeader({required this.view});

  final HikerNativeView view;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final height = view.number('backdropHeight', 260).clamp(220, 420);
    final cover = view.itemString(
      'cover',
      view.itemString('coverUrl'),
    );
    final title = view.itemString('title');
    final original = view.itemString('original');
    final meta = view.itemString('meta');
    final director = view.itemString('director');
    final actors = view.itemString('actors');
    final actorLabel = view.itemString('actorLabel', '主演');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final backdropScrim = dark
        ? const Color(0x80000000)
        : const Color(0x80FFFFFF);
    final extra = [
      if (meta.isNotEmpty) meta,
      if (director.isNotEmpty) '导演：$director',
      if (actors.isNotEmpty) '$actorLabel：$actors',
    ].join(' · ');
    return SizedBox(
      key: const ValueKey('hiker-native-detail-header'),
      height: height.toDouble(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: dark
                ? const Color(0xFF1B1B1B)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          ClipRect(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: _HikerImage(url: cover, showErrorIcon: false),
            ),
          ),
          ColoredBox(
            key: const ValueKey('hiker-native-detail-scrim'),
            color: backdropScrim,
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  key: const ValueKey('hiker-native-detail-cover'),
                  width: 95,
                  height: 130,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _HikerImage(url: cover),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        HikerStyledText(
                          title,
                          maxLines: 2,
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: view.number('titleSize', 25),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (original.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: HikerStyledText(
                              original,
                              maxLines: 1,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        if (extra.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: HikerStyledText(
                              extra,
                              maxLines: 3,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 14,
                                height: 1.45,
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
        ],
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
    final text = view.itemString('text');
    final title = view.string('title', '剧情简介');
    final previewLines = view.integer('previewLines', 3).clamp(1, 20);
    final textSize = view.number('textSize', 14);
    final titleSize = view.number('titleSize', 15);
    final inset = view.number('inset', 16);
    final spacing = view.number('lineSpacing', 3);
    final canExpand = text.runes.length > previewLines * 22;
    return Padding(
      key: const ValueKey('hiker-native-expandable-intro'),
      padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            HikerStyledText(
              title,
              maxLines: 1,
              style: TextStyle(
                color:
                    _hikerColor(view.string('titleColor')) ??
                    const Color(0xFF1E88E5),
                fontSize: titleSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (title.isNotEmpty) const SizedBox(height: 8),
          HikerStyledText(
            text,
            maxLines: expanded ? null : previewLines,
            style: TextStyle(
              color:
                  _hikerColor(view.string('textColor')) ??
                  Theme.of(context).colorScheme.onSurface,
              fontSize: textSize,
              height: (textSize + spacing) / textSize,
            ),
          ),
          if (canExpand)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => expanded = !expanded),
                child: Text(
                  expanded ? '收起' : '展开',
                  style: TextStyle(
                    color:
                        _hikerColor(view.string('moreColor')) ??
                        const Color(0xFF1E88E5),
                  ),
                ),
              ),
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
