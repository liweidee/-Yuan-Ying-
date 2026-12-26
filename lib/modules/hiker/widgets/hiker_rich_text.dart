part of 'hiker_list_renderer.dart';

/// 海阔 883 的 rich_text 不是普通纯文本：ArticleListAdapter 把 title 交给
/// zzhoujay RichText，由 HtmlToSpannedConverter 转成带样式的 Spanned，并保留
/// 其中的 `<img>`。这里按同一套标签规则做 Flutter 侧的等价排版；long_text
/// 仍使用原来的 Html.fromHtml 轻量渲染，不扩大改动范围。
class _HikerRichTextContent extends StatefulWidget {
  const _HikerRichTextContent({
    required this.source,
    required this.baseStyle,
    this.imageHeaders = const <String, String>{},
    this.onImageTap,
    this.onLinkTap,
  });

  final String source;
  final TextStyle baseStyle;
  final Map<String, String> imageHeaders;
  final ValueChanged<String>? onImageTap;
  final ValueChanged<String>? onLinkTap;

  @override
  State<_HikerRichTextContent> createState() => _HikerRichTextContentState();
}

class _HikerRichTextContentState extends State<_HikerRichTextContent> {
  List<_HikerRichBlock> _blocks = const <_HikerRichBlock>[];
  final Map<_HikerRichRun, TapGestureRecognizer> _recognizers = {};

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(covariant _HikerRichTextContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source == widget.source &&
        oldWidget.baseStyle == widget.baseStyle) {
      return;
    }
    _disposeRecognizers();
    _parse();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _parse() {
    _blocks = _HikerRichHtmlParser(widget.baseStyle).parse(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 18;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final block in _blocks) _buildBlock(block, maxWidth, context),
          ],
        );
      },
    );
  }

  Widget _buildBlock(
    _HikerRichBlock block,
    double maxWidth,
    BuildContext context,
  ) {
    if (block is _HikerRichImageBlock) {
      return _HikerRichImage(
        url: block.url,
        alt: block.alt,
        headers: widget.imageHeaders,
        width: maxWidth,
        onTap: widget.onImageTap == null
            ? null
            : () => widget.onImageTap!(block.url),
      );
    }
    if (block is _HikerRichQuoteBlock) {
      return Container(
        // ZQuoteSpan：15px 灰色竖条 + 40px 间距；按常见 3x 密度换算成逻辑像素。
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: Color(0xFFCCCCCC), width: 5),
          ),
        ),
        padding: const EdgeInsets.only(left: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final child in block.children)
              _buildBlock(child, maxWidth - 18, context),
          ],
        ),
      );
    }
    if (block is! _HikerRichTextBlock) return const SizedBox.shrink();
    final spans = <InlineSpan>[];
    for (final run in block.runs) {
      if (run.text.isEmpty) continue;
      if (run.code && !run.text.contains('\n')) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: run.href == null || run.href!.isEmpty
                  ? null
                  : () => widget.onLinkTap?.call(run.href!),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(run.text, style: run.style),
              ),
            ),
          ),
        );
        continue;
      }
      TapGestureRecognizer? recognizer;
      if (run.href != null && run.href!.isNotEmpty) {
        recognizer = _recognizers.putIfAbsent(
          run,
          () =>
              TapGestureRecognizer()
                ..onTap = () => widget.onLinkTap?.call(run.href!),
        );
      }
      spans.add(
        TextSpan(text: run.text, style: run.style, recognizer: recognizer),
      );
    }
    return Text.rich(TextSpan(children: spans), softWrap: true);
  }
}

class _HikerRichImage extends StatefulWidget {
  const _HikerRichImage({
    required this.url,
    required this.alt,
    required this.headers,
    required this.width,
    this.onTap,
  });

  final String url;
  final String alt;
  final Map<String, String> headers;
  final double width;
  final VoidCallback? onTap;

  @override
  State<_HikerRichImage> createState() => _HikerRichImageState();
}

class _HikerRichImageState extends State<_HikerRichImage> {
  Uint8List? _bytes;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _HikerRichImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url == widget.url &&
        mapEquals(oldWidget.headers, widget.headers)) {
      return;
    }
    _bytes = null;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final bytes = await HikerImageRequestCache.load(
      widget.url,
      widget.headers,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _bytes = bytes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    Widget child;
    if (bytes == null) {
      // RichTextConfig 的加载/失败占位图固定为宽等于文本区、高为宽的一半。
      child = Container(
        width: widget.width,
        height: widget.width / 2,
        color: const Color(0xFFF7F7F7),
      );
    } else if (HikerImageRequestCache.looksLikeSvg(bytes)) {
      child = SvgPicture.memory(
        HikerImageRequestCache.sanitizeSvg(bytes),
        width: widget.width,
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        errorBuilder: (context, _, _) => _failedPlaceholder(),
      );
    } else {
      child = Image.memory(
        bytes,
        width: widget.width,
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        semanticLabel: widget.alt.isEmpty ? null : widget.alt,
        errorBuilder: (context, _, _) => _failedPlaceholder(),
      );
    }
    if (widget.onTap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: child,
    );
  }

  Widget _failedPlaceholder() {
    return Container(
      width: widget.width,
      height: widget.width / 2,
      color: const Color(0xFFF7F7F7),
    );
  }
}

sealed class _HikerRichBlock {
  const _HikerRichBlock();
}

class _HikerRichTextBlock extends _HikerRichBlock {
  const _HikerRichTextBlock(this.runs);

  final List<_HikerRichRun> runs;
}

class _HikerRichImageBlock extends _HikerRichBlock {
  const _HikerRichImageBlock(this.url, this.alt);

  final String url;
  final String alt;
}

class _HikerRichQuoteBlock extends _HikerRichBlock {
  const _HikerRichQuoteBlock(this.children);

  final List<_HikerRichBlock> children;
}

class _HikerRichRun {
  _HikerRichRun(this.text, this.style, this.href, this.code);

  String text;
  final TextStyle style;
  final String? href;
  final bool code;
}

class _HikerRichInlineStyle {
  const _HikerRichInlineStyle(
    this.style, {
    this.href,
    this.code = false,
  });

  final TextStyle style;
  final String? href;
  final bool code;

  _HikerRichInlineStyle copyWith({
    TextStyle? style,
    String? href,
    bool? code,
  }) {
    return _HikerRichInlineStyle(
      style ?? this.style,
      href: href ?? this.href,
      code: code ?? this.code,
    );
  }
}

class _HikerRichInlineCollector {
  final List<_HikerRichRun> runs = [];
  bool _atLineStart = true;

  void addText(String value, _HikerRichInlineStyle inlineStyle) {
    if (value.isEmpty) return;
    var text = value.replaceAll(RegExp(r'[\t\r\n ]+'), ' ');
    if (_atLineStart || runs.isEmpty) {
      text = text.replaceFirst(RegExp(r'^ +'), '');
    }
    if (text.isEmpty) return;
    if (runs.isNotEmpty &&
        runs.last.text.endsWith(' ') &&
        text.startsWith(' ')) {
      text = text.substring(1);
    }
    if (text.isEmpty) return;
    var style = inlineStyle.style;
    if (inlineStyle.href != null) {
      style = style.copyWith(
        color: const Color(0xFF4078C0),
        decoration: TextDecoration.underline,
      );
    }
    if (inlineStyle.code) {
      style = style.copyWith(
        color: const Color(0xFF24292E),
        fontFamily: 'monospace',
      );
    }
    runs.add(_HikerRichRun(text, style, inlineStyle.href, inlineStyle.code));
    _atLineStart = false;
  }

  void addBreak(_HikerRichInlineStyle inlineStyle) {
    if (runs.isNotEmpty) {
      runs.last.text = runs.last.text.replaceFirst(RegExp(r' +$'), '');
      if (runs.last.text.isEmpty) runs.removeLast();
    }
    runs.add(
      _HikerRichRun('\n', inlineStyle.style, inlineStyle.href, false),
    );
    _atLineStart = true;
  }

  _HikerRichTextBlock? take({
    required bool keepBlankLine,
    bool keepTrailingBreaks = false,
  }) {
    if (runs.isEmpty) return null;
    final result = [
      for (final run in runs)
        _HikerRichRun(run.text, run.style, run.href, run.code),
    ];
    _trimLeading(result);
    _trimTrailing(result, keepLineBreaks: keepTrailingBreaks);
    if (result.isEmpty) {
      final hasExplicitBreak = runs.any((run) => run.text.contains('\n'));
      if (!keepBlankLine || !hasExplicitBreak) {
        return null;
      }
      return _HikerRichTextBlock([
        _HikerRichRun('\n', runs.first.style, null, false),
      ]);
    }
    return _HikerRichTextBlock(result);
  }

  static void _trimLeading(List<_HikerRichRun> runs) {
    while (runs.isNotEmpty) {
      runs.first.text = runs.first.text.replaceFirst(RegExp(r'^[ \n]+'), '');
      if (runs.first.text.isNotEmpty) break;
      runs.removeAt(0);
    }
  }

  static void _trimTrailing(
    List<_HikerRichRun> runs, {
    required bool keepLineBreaks,
  }) {
    final pattern = keepLineBreaks ? RegExp(r' +$') : RegExp(r'[ \n]+$');
    while (runs.isNotEmpty) {
      runs.last.text = runs.last.text.replaceFirst(pattern, '');
      if (runs.last.text.isNotEmpty) break;
      runs.removeLast();
    }
  }
}

class _HikerRichHtmlParser {
  _HikerRichHtmlParser(this.baseStyle);

  final TextStyle baseStyle;

  List<_HikerRichBlock> parse(String source) {
    if (source.trim().isEmpty) return const <_HikerRichBlock>[];
    final fragment = html_parser.parseFragment(source);
    final blocks = <_HikerRichBlock>[];
    final collector = _HikerRichInlineCollector();
    _consume(
      fragment.nodes,
      _HikerRichInlineStyle(baseStyle),
      collector,
      blocks,
    );
    _flush(
      collector,
      blocks,
      keepBlankLine: true,
      keepTrailingBreaks: true,
    );
    return blocks;
  }

  void _consume(
    List<html_dom.Node> nodes,
    _HikerRichInlineStyle inlineStyle,
    _HikerRichInlineCollector collector,
    List<_HikerRichBlock> blocks,
  ) {
    for (final node in nodes) {
      if (node is html_dom.Text) {
        collector.addText(node.data, inlineStyle);
        continue;
      }
      if (node is! html_dom.Element) continue;
      final tag = node.localName?.toLowerCase() ?? '';
      switch (tag) {
        case 'script':
        case 'style':
        case 'head':
        case 'title':
          continue;
        case 'img':
          _flush(collector, blocks);
          final source =
              node.attributes['src'] ??
              node.attributes['data-src'] ??
              node.attributes['data-original'] ??
              '';
          final url = source.trim();
          if (url.isNotEmpty) {
            blocks.add(
              _HikerRichImageBlock(url, node.attributes['alt'] ?? ''),
            );
          }
          continue;
        case 'br':
          collector.addBreak(inlineStyle);
          continue;
        case 'blockquote':
          _flush(collector, blocks);
          final quoteBlocks = <_HikerRichBlock>[];
          final quoteCollector = _HikerRichInlineCollector();
          _consume(node.nodes, inlineStyle, quoteCollector, quoteBlocks);
          _flush(quoteCollector, quoteBlocks);
          if (quoteBlocks.isNotEmpty) {
            blocks.add(_HikerRichQuoteBlock(quoteBlocks));
          }
          continue;
        case 'code':
          _consume(
            node.nodes,
            inlineStyle.copyWith(
              code: true,
              style: inlineStyle.style.copyWith(
                fontSize: inlineStyle.style.fontSize == null
                    ? null
                    : inlineStyle.style.fontSize! * 0.92,
              ),
            ),
            collector,
            blocks,
          );
          continue;
        case 'a':
          _consume(
            node.nodes,
            inlineStyle.copyWith(href: node.attributes['href'] ?? ''),
            collector,
            blocks,
          );
          continue;
        case 'p':
        case 'div':
        case 'section':
        case 'article':
        case 'header':
        case 'footer':
        case 'figure':
        case 'figcaption':
        case 'ul':
        case 'ol':
        case 'li':
        case 'dl':
        case 'dt':
        case 'dd':
        case 'table':
        case 'tr':
          _flush(collector, blocks);
          var childStyle = inlineStyle;
          if (tag == 'li') {
            collector.addText('• ', inlineStyle);
            childStyle = inlineStyle.copyWith(
              style: inlineStyle.style.copyWith(
                color: inlineStyle.style.color,
                decoration: inlineStyle.style.decoration,
              ),
            );
          }
          _consume(node.nodes, childStyle, collector, blocks);
          _flush(collector, blocks);
          continue;
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          _flush(collector, blocks);
          const scales = <String, double>{
            'h1': 1.5,
            'h2': 1.4,
            'h3': 1.3,
            'h4': 1.2,
            'h5': 1.1,
            'h6': 1.0,
          };
          final size = inlineStyle.style.fontSize ?? baseStyle.fontSize ?? 16;
          final headingStyle = inlineStyle.copyWith(
            style: inlineStyle.style.copyWith(
              fontSize: size * (scales[tag] ?? 1),
              fontWeight: FontWeight.bold,
            ),
          );
          _consume(node.nodes, headingStyle, collector, blocks);
          _flush(collector, blocks);
          continue;
      }

      final next = _inlineStyleForElement(tag, node.attributes, inlineStyle);
      _consume(node.nodes, next, collector, blocks);
    }
  }

  _HikerRichInlineStyle _inlineStyleForElement(
    String tag,
    Map<Object, String> attributes,
    _HikerRichInlineStyle current,
  ) {
    final style = current.style;
    switch (tag) {
      case 'b':
      case 'strong':
        return current.copyWith(
          style: style.copyWith(fontWeight: FontWeight.bold),
        );
      case 'i':
      case 'em':
      case 'cite':
      case 'dfn':
        return current.copyWith(
          style: style.copyWith(fontStyle: FontStyle.italic),
        );
      case 'u':
        return current.copyWith(
          style: style.copyWith(decoration: TextDecoration.underline),
        );
      case 's':
      case 'del':
      case 'strike':
        return current.copyWith(
          style: style.copyWith(decoration: TextDecoration.lineThrough),
        );
      case 'big':
        return current.copyWith(
          style: style.copyWith(
            fontSize: (style.fontSize ?? baseStyle.fontSize ?? 16) * 1.25,
          ),
        );
      case 'small':
        return current.copyWith(
          style: style.copyWith(
            fontSize: (style.fontSize ?? baseStyle.fontSize ?? 16) * 0.8,
          ),
        );
      case 'tt':
        return current.copyWith(
          style: style.copyWith(fontFamily: 'monospace'),
        );
      case 'sup':
      case 'sub':
        return current.copyWith(
          style: style.copyWith(
            fontSize: (style.fontSize ?? baseStyle.fontSize ?? 16) * 0.75,
            fontFeatures: const <ui.FontFeature>[
              ui.FontFeature.enable('subs'),
            ],
          ),
        );
      case 'font':
        final color = _parseHtmlColor(attributes['color']);
        final face = attributes['face']?.trim().toLowerCase();
        return current.copyWith(
          style: style.copyWith(
            color: color ?? style.color,
            fontFamily: face == null || face.isEmpty ? style.fontFamily : face,
          ),
        );
      case 'span':
        return _applyCssStyle(attributes['style'] ?? '', current);
      default:
        return current;
    }
  }

  _HikerRichInlineStyle _applyCssStyle(
    String source,
    _HikerRichInlineStyle current,
  ) {
    var style = current.style;
    for (final declaration in source.split(';')) {
      final colon = declaration.indexOf(':');
      if (colon <= 0) continue;
      final name = declaration.substring(0, colon).trim().toLowerCase();
      final value = declaration.substring(colon + 1).trim();
      if (name == 'color') {
        style = style.copyWith(color: _parseHtmlColor(value) ?? style.color);
      } else if (name == 'background' || name == 'background-color') {
        style = style.copyWith(
          backgroundColor: _parseHtmlColor(value) ?? style.backgroundColor,
        );
      } else if (name == 'text-decoration') {
        final lower = value.toLowerCase();
        if (lower.contains('line-through')) {
          style = style.copyWith(decoration: TextDecoration.lineThrough);
        } else if (lower.contains('underline')) {
          style = style.copyWith(decoration: TextDecoration.underline);
        }
      } else if (name == 'font-weight') {
        final lower = value.toLowerCase();
        if (lower == 'bold' ||
            lower == 'bolder' ||
            (int.tryParse(lower) ?? 0) >= 600) {
          style = style.copyWith(fontWeight: FontWeight.bold);
        }
      } else if (name == 'font-style' && value.toLowerCase() == 'italic') {
        style = style.copyWith(fontStyle: FontStyle.italic);
      }
    }
    return current.copyWith(style: style);
  }

  static void _flush(
    _HikerRichInlineCollector collector,
    List<_HikerRichBlock> blocks, {
    bool keepBlankLine = false,
    bool keepTrailingBreaks = false,
  }) {
    final block = collector.take(
      keepBlankLine: keepBlankLine,
      keepTrailingBreaks: keepTrailingBreaks,
    );
    if (block != null) blocks.add(block);
    collector.runs.clear();
    collector._atLineStart = true;
  }
}

Color? _parseHtmlColor(String? raw) {
  if (raw == null) return null;
  final value = raw.trim().toLowerCase().replaceAll('!important', '').trim();
  if (value.isEmpty) return null;
  const named = <String, int>{
    'black': 0xFF000000,
    'silver': 0xFFC0C0C0,
    'gray': 0xFF808080,
    'grey': 0xFF808080,
    'darkgray': 0xFFA9A9A9,
    'darkgrey': 0xFFA9A9A9,
    'lightgray': 0xFFD3D3D3,
    'lightgrey': 0xFFD3D3D3,
    'white': 0xFFFFFFFF,
    'maroon': 0xFF800000,
    'red': 0xFFFF0000,
    'purple': 0xFF800080,
    'fuchsia': 0xFFFF00FF,
    'magenta': 0xFFFF00FF,
    'green': 0xFF008000,
    'lime': 0xFF00FF00,
    'olive': 0xFF808000,
    'yellow': 0xFFFFFF00,
    'navy': 0xFF000080,
    'blue': 0xFF0000FF,
    'teal': 0xFF008080,
    'aqua': 0xFF00FFFF,
    'cyan': 0xFF00FFFF,
    'orange': 0xFFFFA500,
    'pink': 0xFFFFC0CB,
    'brown': 0xFFA52A2A,
  };
  final namedValue = named[value];
  if (namedValue != null) return Color(namedValue);
  if (value.startsWith('#')) {
    final hex = value.substring(1);
    if (hex.length == 3) {
      final expanded = hex.split('').map((value) => '$value$value').join();
      return Color(int.tryParse('FF$expanded', radix: 16) ?? 0);
    }
    if (hex.length == 6) {
      final parsed = int.tryParse('FF$hex', radix: 16);
      return parsed == null ? null : Color(parsed);
    }
    if (hex.length == 8) {
      final parsed = int.tryParse(hex, radix: 16);
      return parsed == null ? null : Color(parsed);
    }
    return null;
  }
  final rgb = RegExp(
    r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([\d.]+))?\s*\)',
  ).firstMatch(value);
  if (rgb != null) {
    final red = int.parse(rgb.group(1)!).clamp(0, 255).toInt();
    final green = int.parse(rgb.group(2)!).clamp(0, 255).toInt();
    final blue = int.parse(rgb.group(3)!).clamp(0, 255).toInt();
    final alpha = double.tryParse(rgb.group(4) ?? '') ?? 1;
    return Color.fromRGBO(red, green, blue, alpha.clamp(0.0, 1.0));
  }
  return null;
}
