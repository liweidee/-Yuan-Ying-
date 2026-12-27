part of 'hiker_list_renderer.dart';

String? _firstAnchorHref(String value) {
  final lower = value.toLowerCase();
  final anchorStart = lower.indexOf('<a');
  if (anchorStart < 0) return null;
  final anchorClose = lower.indexOf('</a', anchorStart + 2);
  final searchLimit = anchorClose >= 0 ? anchorClose : value.length;
  final hrefMatch = RegExp(
    r'''\bhref\s*=''',
    caseSensitive: false,
  ).firstMatch(value.substring(anchorStart, searchLimit));
  if (hrefMatch == null) return null;
  var start = anchorStart + hrefMatch.end;
  while (start < searchLimit && _isHtmlSpace(value.codeUnitAt(start))) {
    start++;
  }
  if (start >= searchLimit) return null;
  final quote = value[start];
  var end = start + 1;
  if (quote == '"' || quote == "'") {
    // Hiker rules may place the same quote inside a lazyRule body. The real
    // attribute terminator is the last matching quote before the tag's final
    // `>`, not the first quote encountered inside JavaScript.
    end = value.lastIndexOf(quote, searchLimit - 1);
    if (end <= start) return null;
    start++;
  } else {
    while (end < searchLimit &&
        !_isHtmlSpace(value.codeUnitAt(end)) &&
        value[end] != '>') {
      end++;
    }
  }
  final href = value.substring(start, end).trim();
  return href.isEmpty ? null : href;
}

bool _isHtmlSpace(int codeUnit) {
  return codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D;
}

class _HikerGridItem extends StatelessWidget {
  const _HikerGridItem({
    required this.item,
    required this.type,
    required this.index,
    required this.onOpen,
    required this.onInput,
    this.onInputChange,
    required this.onLoadMore,
    required this.onLongAction,
    this.onEditRule,
    required this.onOpenUrl,
    this.onOpenWebsiteHome,
    required this.onWebPlayback,
    required this.onWebRule,
    this.onWebLazyRule,
    this.onWebUrlInterceptor,
    required this.pageHorizontalInset,
    required this.revision,
    required this.forceSyncRevision,
    this.immersiveTheme = false,
    this.pageViewportHeight,
    this.dense = false,
    this.centerRuleLoadingInViewport = false,
  });

  final HikerItem item;
  final String type;
  final int index;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final void Function(HikerItem item, String value)? onInputChange;
  final VoidCallback onLoadMore;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;
  final VoidCallback? onEditRule;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(HikerItem item)? onOpenWebsiteHome;
  final Future<void> Function(String payload) onWebPlayback;
  final Future<void> Function(String payload) onWebRule;
  final Future<String> Function(String code, String pageUrl)? onWebLazyRule;
  final Future<String?> Function(HikerItem item, String url)?
  onWebUrlInterceptor;
  final int pageHorizontalInset;
  final bool immersiveTheme;
  final double? pageViewportHeight;
  final int revision;
  final int forceSyncRevision;
  final bool dense;
  final bool centerRuleLoadingInViewport;

  @override
  Widget build(BuildContext context) {
    Widget withMenu(Widget child) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () => _showItemMenu(context),
        child: child,
      );
    }

    final nativeCarousel = item.extra.nativeCarousel;
    if (nativeCarousel != null && nativeCarousel.items.isNotEmpty) {
      return withMenu(
        _NativeCarouselItem(
          item: item,
          carousel: nativeCarousel,
          onOpen: onOpen,
        ),
      );
    }
    final nativeView = item.extra.nativeView;
    if (nativeView?.kind == 'movieDetailHeader') {
      return withMenu(_NativeMovieDetailHeader(view: nativeView!));
    }
    if (nativeView?.kind == 'fullCoverDetailHeader') {
      return withMenu(_NativeFullCoverDetailHeader(view: nativeView!));
    }
    if (nativeView?.kind == 'expandableIntro') {
      return withMenu(_NativeExpandableIntro(view: nativeView!));
    }
    if (nativeView?.kind == 'floatingCategories') {
      return withMenu(
        _NativeFloatingCategories(
          item: item,
          view: nativeView!,
          onOpen: onOpen,
        ),
      );
    }
    if (type == 'line') {
      if (!item.extra.lineVisible) return const SizedBox.shrink();
      return const _HikerLineItem();
    }
    if (type == 'line_blank') {
      return const _HikerLineBlankItem();
    }
    if (type == 'blank_block') return const SizedBox(height: 1);
    if (type == 'big_blank_block') return const SizedBox(height: 5);
    if (type == 'big_big_blank_block') return const SizedBox(height: 50);
    if (type == 'footer') {
      return SizedBox(
        height: 42,
        child: Center(
          child: SizedBox(
            height: 32,
            child: TextButton(
              onPressed: onLoadMore,
              child: HikerStyledText(
                item.title.isEmpty ? '下一页' : item.title,
              ),
            ),
          ),
        ),
      );
    }
    if (type == 'input') {
      return _HikerInput(
        item: item,
        revision: revision,
        forceSyncRevision: forceSyncRevision,
        onSubmit: (value) => onInput(item, value),
        onChange: onInputChange == null
            ? null
            : (value) => onInputChange!(item, value),
      );
    }
    if (type == 'x5_webview_single' || type == 'video') {
      return withMenu(
        _HikerEmbeddedWebView(
          item: item,
          onOpenUrl: onOpenUrl,
          onPlayback: onWebPlayback,
          onRule: onWebRule,
          onUrlInterceptor: onWebUrlInterceptor,
          onLazyRule: onWebLazyRule,
          pageViewportHeight: pageViewportHeight,
        ),
      );
    }
    if (type == 'long_text' || type == 'rich_text') {
      // 883 的详情规则普遍把长正文提交在 desc，也有规则使用 title/content；
      // 三者必须按同一优先级解析，否则规则结果完整但正文会被渲染成空白。
      final source = item.title.trim().isNotEmpty
          ? item.title
          : item.desc.trim().isNotEmpty
          ? item.desc
          : item.content;
      final actionHref = _firstAnchorHref(source);
      final configuredSize = item.extra.textSize;
      final fontSize = configuredSize > 0 ? configuredSize.toDouble() : 14.0;
      final spacing = type == 'rich_text' && item.extra.lineSpacing == 0
          ? 10
          : item.extra.lineSpacing;
      final lineHeight = spacing > 0 ? (fontSize + spacing) / fontSize : 1.6;
      final textColor = item.extra.textColor;
      final contentPadding = type == 'long_text'
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
          : const EdgeInsets.symmetric(horizontal: 9, vertical: 15);
      final effectiveTextColor = textColor == 0
          ? type == 'rich_text'
                ? const Color(0xFF222222)
                : Theme.of(context).colorScheme.onSurface
          : Color(textColor);
      final richTextStyle = TextStyle(
        fontSize: fontSize,
        height: lineHeight,
        color: effectiveTextColor,
      );
      final richImageHeaders = <String, String>{
        ...item.extra.headers,
        if (item.extra.referer.trim().isNotEmpty)
          'Referer': item.extra.referer.trim(),
      };
      return withMenu(
        _TapSurface(
          onTap: () => onOpen(
            actionHref == null ? item : item.copyWith({'url': actionHref}),
          ),
          child: Padding(
            key: ValueKey('hiker-long-text-spacing-$type'),
            padding: contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: type == 'long_text'
                      ? const EdgeInsets.only(top: 12, bottom: 5)
                      : EdgeInsets.zero,
                  child: type == 'rich_text'
                      ? _HikerRichTextContent(
                          source: source,
                          baseStyle: richTextStyle,
                          imageHeaders: richImageHeaders,
                          onImageTap: (url) => onOpen(
                            item.copyWith({
                              'url': url,
                              'col_type': 'pic_1',
                            }),
                          ),
                          onLinkTap: (href) {
                            if (href.trim().isEmpty) return;
                            onOpen(item.copyWith({'url': href.trim()}));
                          },
                        )
                      : SimpleHtmlText(
                          data: source,
                          allowCssStyles: true,
                          baseStyle: richTextStyle,
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (type.startsWith('pic_')) {
      return withMenu(
        _PictureItem(
          item: item,
          type: type,
          onTap: () => onOpen(item),
          centerRuleLoadingInViewport: centerRuleLoadingInViewport,
        ),
      );
    }
    if (type.startsWith('movie_')) {
      return withMenu(
        _MovieItem(
          item: item,
          type: type,
          immersiveTheme: immersiveTheme,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type == 'text_icon') {
      return withMenu(_TextIconItem(item: item, onTap: () => onOpen(item)));
    }
    if (type.startsWith('icon_')) {
      return withMenu(
        _IconItem(
          item: item,
          type: type,
          index: index,
          dense: dense,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type.startsWith('card_pic_')) {
      return withMenu(
        _CardPictureItem(
          item: item,
          type: type,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type == 'avatar') {
      return withMenu(
        _AvatarItem(
          item: item,
          index: index,
          onTap: () => onOpen(item),
        ),
      );
    }
    return withMenu(
      _TextItem(item: item, type: type, onTap: () => onOpen(item)),
    );
  }

  Future<void> _showItemMenu(BuildContext context) async {
    final custom = item.extra.longClick;
    final textContent = type == 'rich_text' || type == 'long_text';
    final action = await showHikerAdaptiveBottomSheet<Object>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          if (!textContent &&
              item.url.isNotEmpty &&
              item.url != 'hiker://empty')
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('访问链接'),
              onTap: () => Navigator.pop(context, 'open'),
            ),
          if (onEditRule != null)
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('编辑小程序'),
              onTap: () => Navigator.pop(context, 'edit_rule'),
            ),
          if (!textContent)
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('网站首页'),
              onTap: () => Navigator.pop(context, 'home'),
            ),
          if (!textContent && item.url.startsWith('http'))
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('下载资源'),
              onTap: () => Navigator.pop(context, 'download'),
            ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: Text(textContent ? '自由复制' : '复制链接'),
            onTap: () => Navigator.pop(
              context,
              textContent ? 'copy_text' : 'copy_url',
            ),
          ),
          if (!textContent &&
              (item.title.isNotEmpty || item.content.isNotEmpty))
            ListTile(
              leading: const Icon(Icons.content_copy),
              title: const Text('复制文本'),
              onTap: () => Navigator.pop(context, 'copy_text'),
            ),
          ListTile(
            leading: const Icon(Icons.data_object),
            title: const Text('查看调试数据'),
            onTap: () => Navigator.pop(context, 'debug'),
          ),
          for (var index = 0; index < custom.length; index++)
            ListTile(
              leading: const Icon(Icons.bolt),
              title: Text(custom[index]['title']?.toString() ?? '自定义操作'),
              onTap: () => Navigator.pop(context, index),
            ),
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'open') {
      onOpen(item);
      return;
    }
    if (action == 'edit_rule') {
      onEditRule?.call();
      return;
    }
    if (action == 'home') {
      final openWebsiteHome = onOpenWebsiteHome;
      if (openWebsiteHome != null) {
        await openWebsiteHome(item);
        return;
      }
      final homeUrl = HikerUrlCodec.websiteHomeUrl(item.url);
      if (homeUrl != null) {
        await onOpenUrl(homeUrl);
      } else {
        SmartDialog.showToast('当前卡片没有可访问的网站首页');
      }
      return;
    }
    if (action == 'download') {
      await onOpenUrl('download://${item.url}');
      return;
    }
    if (action == 'copy_url') {
      await Clipboard.setData(ClipboardData(text: item.url));
      SmartDialog.showToast(item.url.isEmpty ? '链接为空' : '链接已复制');
      return;
    }
    if (action == 'copy_text') {
      final text = item.content.isEmpty ? item.title : item.content;
      await Clipboard.setData(ClipboardData(text: text));
      SmartDialog.showToast('文本已复制');
      return;
    }
    if (action == 'debug') {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          constraints: Style.dialogMaxWidthConstraints,
          title: const Text('Hiker Item'),
          content: SingleChildScrollView(
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert(item.raw),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }
    if (action is int) {
      onLongAction(item, custom[action]);
    }
  }
}
