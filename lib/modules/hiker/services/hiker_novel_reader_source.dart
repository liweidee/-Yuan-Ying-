import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/novel/models/novel_reader_chapter_source.dart';

class HikerNovelReaderChapter implements NovelReaderChapterRef {
  HikerNovelReaderChapter({
    required this.id,
    required this.title,
    required this.navigationUrl,
    required this.params,
  });

  @override
  final String id;

  @override
  String title;

  final String navigationUrl;
  final Map<String, dynamic> params;
}

class HikerNovelPageData {
  const HikerNovelPageData({
    required this.title,
    required this.text,
    required this.previousNavigationUrl,
    required this.previousParams,
    required this.nextNavigationUrl,
    required this.nextParams,
  });

  final String title;
  final String text;
  final String previousNavigationUrl;
  final Map<String, dynamic> previousParams;
  final String nextNavigationUrl;
  final Map<String, dynamic> nextParams;
}

typedef HikerNovelPageLoader =
    Future<HikerNovelPageData> Function(
      HikerNovelReaderChapter chapter,
      String fallbackRuleCode,
    );

/// 把海阔 `#readTheme#` / `#autoReader#` 规则的章节输出适配成通用阅读器数据。
///
/// 规则详情页通常只展示一个章节区间；阅读页自带上一章/下一章链接。加载正文
/// 时这里会按阅读顺序补充缺失的相邻章节，因此滚动到区间边界仍可继续阅读。
class HikerNovelReaderSource implements NovelReaderChapterSource {
  HikerNovelReaderSource({
    required this.bookId,
    required this.bookName,
    required this.bookCover,
    required this.sourceName,
    required List<HikerNovelReaderChapter> chapters,
    required this.initialIndex,
    required this.fallbackRuleCode,
    required this.loader,
  }) : _chapters = List<HikerNovelReaderChapter>.of(chapters);

  @override
  final String bookId;

  @override
  final String bookName;

  @override
  final String bookCover;

  @override
  final String sourceName;

  @override
  final int initialIndex;

  final String fallbackRuleCode;
  final HikerNovelPageLoader loader;
  final List<HikerNovelReaderChapter> _chapters;
  final Map<String, HikerNovelPageData> _cache = {};

  @override
  List<NovelReaderChapterRef> get chapters =>
      List<NovelReaderChapterRef>.unmodifiable(_chapters);

  @override
  Future<NovelReaderChapterPayload> loadChapter(
    NovelReaderChapterRef chapter,
  ) async {
    if (chapter is! HikerNovelReaderChapter) {
      throw StateError('无效的小程序章节');
    }
    final data =
        _cache[chapter.id] ??
        await loader(
          chapter,
          fallbackRuleCode,
        );
    if (data.title.trim().isNotEmpty) {
      chapter.title = data.title.trim();
      _cache[chapter.id] = data;
    }
    _ensureNeighbor(
      chapter,
      data.previousNavigationUrl,
      data.previousParams,
      bookPrevious: true,
    );
    _ensureNeighbor(
      chapter,
      data.nextNavigationUrl,
      data.nextParams,
      bookPrevious: false,
    );
    return NovelReaderChapterPayload(title: chapter.title, text: data.text);
  }

  bool get _descending {
    if (_chapters.length < 2) return false;
    final first = int.tryParse(_chapterNumber(_chapters.first.id));
    final last = int.tryParse(_chapterNumber(_chapters.last.id));
    return first != null && last != null && first > last;
  }

  void _ensureNeighbor(
    HikerNovelReaderChapter current,
    String rawNavigationUrl,
    Map<String, dynamic> params, {
    required bool bookPrevious,
  }) {
    final navigationUrl = rawNavigationUrl.trim();
    if (navigationUrl.isEmpty ||
        navigationUrl == 'hiker://empty' ||
        navigationUrl.startsWith('toast://')) {
      return;
    }
    final id = hikerNovelChapterId(navigationUrl);
    if (id.isEmpty || _chapters.any((chapter) => chapter.id == id)) return;
    final currentIndex = _chapters.indexWhere(
      (chapter) => chapter.id == current.id,
    );
    if (currentIndex < 0) return;
    // 详情页可以按正序或逆序排列。上一章/下一章是书内顺序，补充到当前
    // 阅读列表时必须换成当前展示顺序，滚动末尾才会接着读下一项。
    final goesAfterCurrent = _descending ? bookPrevious : !bookPrevious;
    _chapters.insert(
      currentIndex + (goesAfterCurrent ? 1 : 0),
      HikerNovelReaderChapter(
        id: id,
        title: bookPrevious ? '上一章' : '下一章',
        navigationUrl: navigationUrl,
        params: Map<String, dynamic>.of(params),
      ),
    );
  }

  static String _chapterNumber(String value) {
    return RegExp(r'(\d+)(?!.*\d)').firstMatch(value)?.group(1) ?? '';
  }
}

String hikerNovelChapterId(String rawNavigationUrl) {
  final nativeUrl = hikerNativeNovelChapterUrl(rawNavigationUrl);
  if (nativeUrl.isNotEmpty) return nativeUrl;
  var route = _hikerNovelNavigationRoute(rawNavigationUrl);
  final uri = Uri.tryParse(route.trim());
  if (uri != null && uri.hasScheme) {
    return uri.replace(query: '', fragment: '').toString();
  }
  return route.split('?').first.trim();
}

/// 解出海阔 883 原生的四段阅读主题链接：
/// `hiker://empty##rdN##base64({u,b,i,k,h})##autoPage##readTheme#`。
///
/// 这类链接的底层章节地址藏在 base64 JSON 的 `u` 中，不能按普通 HTTP URL
/// 判断，也不能直接用整个 wrapper 作为章节 id，否则所有章节都会落成
/// `hiker://empty`。
String hikerNativeNovelChapterUrl(String rawNavigationUrl) {
  // 直接按原始串找 payload，不能先走 HikerUrlFlags：它会清掉
  // `#autoPage#`/`#readTheme#`，把结尾的分隔符合并成单个 `#`，
  // 导致原本按 `##` 截取的 base64 末尾粘上 `#` 而解码失败。
  // base64 / base64Url 字符集不包含 `#`，所以取最近的 `#` 作为结束即可，
  // 同时也兼容清理后的、以单个 `#` 结尾的链接。
  final raw = rawNavigationUrl.trim();
  const marker = '##rdN##';
  final markerIndex = raw.indexOf(marker);
  if (markerIndex < 0) return '';
  final start = markerIndex + marker.length;
  final end = raw.indexOf('#', start);
  final payload = (end < 0 ? raw.substring(start) : raw.substring(start, end))
      .trim();
  if (payload.isEmpty) return '';
  try {
    // 规则使用标准 base64，链接经 URL 编码后 `+` 可能被还原成空格。
    final normalized = base64Url.normalize(payload.replaceAll(' ', '+'));
    final decoded = jsonDecode(
      utf8.decode(base64Url.decode(normalized)),
    );
    if (decoded is! Map) return '';
    final url = decoded['u']?.toString().trim() ?? '';
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return '';
    }
    return url;
  } on FormatException {
    return '';
  }
}

String _hikerNovelNavigationRoute(String rawNavigationUrl) {
  final flags = HikerUrlFlags.parse(rawNavigationUrl.trim());
  var route = flags.cleanUrl;
  final modifiers = <int>[
    route.indexOf('@rule='),
    route.indexOf('@lazyRule='),
  ].where((index) => index >= 0).toList();
  if (modifiers.isNotEmpty) {
    modifiers.sort();
    route = route.substring(0, modifiers.first);
  }
  return route.trim();
}

/// 解析一章阅读规则的输出。标题项用于补齐章节名并避免在正文中重复，
/// 真正正文来自 rich_text/long_text 项，章节切换来自上一章/下一章按钮。
HikerNovelPageData decodeHikerNovelPage(
  List<HikerItem> items, {
  String fallbackTitle = '',
}) {
  String previousUrl = '';
  var previousParams = <String, dynamic>{};
  String nextUrl = '';
  var nextParams = <String, dynamic>{};
  final candidates = <({String text, String source})>[];
  for (final item in items) {
    final plainTitle = hikerPlainText(item.title).trim();
    final compactTitle = plainTitle.replaceAll(RegExp(r'[\s【】\[\]<>《》]'), '');
    final navigation = _itemNavigationUrl(item);
    if (navigation.isNotEmpty) {
      if (compactTitle.contains('上一章') || compactTitle.contains('上一页')) {
        previousUrl = navigation;
        previousParams = Map<String, dynamic>.of(item.extra.raw);
        continue;
      }
      if (compactTitle.contains('下一章') || compactTitle.contains('下一页')) {
        nextUrl = navigation;
        nextParams = Map<String, dynamic>.of(item.extra.raw);
        continue;
      }
    }
    if (item.colType != 'rich_text' && item.colType != 'long_text') {
      continue;
    }
    final route = HikerUrlFlags.parse(item.url.trim()).cleanUrl.trim();
    if (route.isNotEmpty && route != 'hiker://empty') continue;
    final source = item.content.isEmpty ? item.title : item.content;
    final text = hikerPlainText(source, preserveLines: true).trim();
    if (text.isNotEmpty) candidates.add((text: text, source: source));
  }

  var title = fallbackTitle.trim();
  var bodyStart = 0;
  String? heading;
  if (candidates.isNotEmpty) {
    final firstLines = candidates.first.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    final firstLine = firstLines.isEmpty ? '' : firstLines.first;
    final normalizedFallback = _compactTitle(title);
    final firstLineMatchesFallback =
        normalizedFallback.isNotEmpty &&
        _compactTitle(firstLine).contains(normalizedFallback);
    final firstLooksLikeHeading =
        candidates.length >= 2 &&
        firstLine.length <= 80 &&
        (firstLineMatchesFallback ||
            candidates[1].text.length > candidates.first.text.length * 2);
    if (firstLooksLikeHeading) {
      heading = firstLine;
      bodyStart = 1;
    } else if (firstLines.length > 1 &&
        (firstLineMatchesFallback ||
            (title.isEmpty &&
                firstLine.length <= 40 &&
                candidates.first.text.length > firstLine.length + 80))) {
      heading = firstLine;
      candidates[0] = (
        text: firstLines.skip(1).join('\n').trim(),
        source: candidates.first.source,
      );
    }
  }
  if (heading != null && heading.isNotEmpty) title = heading;
  var text = candidates
      .skip(bodyStart)
      .map((candidate) => candidate.text.trim())
      .where((value) => value.isNotEmpty)
      .join('\n\n');
  if (title.isNotEmpty && text.isNotEmpty) {
    final lines = text.split('\n');
    if (lines.isNotEmpty &&
        _compactTitle(lines.first) == _compactTitle(title)) {
      text = lines.skip(1).join('\n').trim();
    }
  }
  return HikerNovelPageData(
    title: title,
    text: text,
    previousNavigationUrl: previousUrl,
    previousParams: previousParams,
    nextNavigationUrl: nextUrl,
    nextParams: nextParams,
  );
}

String _itemNavigationUrl(HikerItem item) {
  final direct = item.url.trim();
  if (direct.isNotEmpty && direct != 'hiker://empty') return direct;
  final extra = item.extra.raw['url']?.toString().trim() ?? '';
  return extra == 'hiker://empty' ? '' : extra;
}

String _compactTitle(String value) {
  return value.replaceAll(
    RegExp(r'''[\s!！?？,，.。:：;；'"“”‘’()（）【】\[\]<>《》·、—-]'''),
    '',
  );
}
