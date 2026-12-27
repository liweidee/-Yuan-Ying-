import 'dart:convert';

class HikerItemExtra {
  HikerItemExtra(Object? value) : raw = _normalize(value);

  final Map<String, dynamic> raw;

  String get id => _string(raw['id']);
  String get cls => _string(raw['cls']);
  bool get newWindow => raw['newWindow'] == true;
  String get windowId => _string(raw['windowId']);
  String get rules => _string(raw['rules']);
  String get pageTitle => _string(raw['pageTitle']);
  bool get inheritTitle => raw['inheritTitle'] != false;
  bool get delegateOnlySearch => raw['delegateOnlySearch'] == true;
  bool get lineVisible => raw['lineVisible'] != false;
  bool get gradient => raw['gradient'] == true;
  String get backgroundColor => _string(raw['backgroundColor']);
  String get textAlign => _string(raw['textAlign']);
  int get textSize => _int(raw['textSize']);

  /// 元素是否显式覆盖了字重；null 表示使用 col_type 的原版默认字重。
  bool? get textBoldOverride =>
      raw.containsKey('textBold') ? raw['textBold'] == true : null;
  bool get textBold => raw['textBold'] == true;
  int get lineSpacing => _int(raw['lineSpacing']);
  int get textColor => _int(raw['tc']);
  Map<String, String> get headers {
    final value = raw['headers'];
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  String get js => _string(raw['js']);
  bool get jsLoadingInject => raw['jsLoadingInject'] == true;
  List<String> get videoRules => _strings(raw['videoRules']);
  List<String> get videoExcludeRules => _strings(raw['videoExcludeRules']);
  String get referer => _string(raw['referer']);
  String get ua => _string(raw['ua']);
  String get urlInterceptor => _string(raw['urlInterceptor']);
  bool get canBack => raw['canBack'] == true;
  bool get redirect => raw['redirect'] != false;
  bool get showProgress => raw['showProgress'] != false;
  bool get autoPlay => raw['autoPlay'] == true;
  bool get imgLongClick => raw['imgLongClick'] != false;
  bool get floatVideo => raw['floatVideo'] == true;
  bool get disableX5 => raw['disableX5'] == true;
  String get defaultValue => _string(raw['defaultValue']);
  int get height => _int(raw['height']);
  bool get highlight => raw['highlight'] == true;
  String get lastText => _string(raw['lastText']);
  String get onChange => _string(raw['onChange']);
  bool get titleVisible => raw['titleVisible'] != false;
  String get inputType => _string(raw['type']);
  HikerNativeCarousel? get nativeCarousel {
    final value = raw['nativeCarousel'];
    return value is Map
        ? HikerNativeCarousel.fromMap(
            value.map((key, value) => MapEntry(key.toString(), value)),
          )
        : null;
  }

  HikerNativeView? get nativeView {
    final value = raw['nativeView'];
    return value is Map
        ? HikerNativeView.fromMap(
            value.map((key, value) => MapEntry(key.toString(), value)),
          )
        : null;
  }

  List<dynamic> get blockRules {
    final value = raw['blockRules'];
    return value is List ? value : const [];
  }

  List<Map<String, dynamic>> get longClick {
    final value = raw['longClick'];
    if (value is! List) return const [];
    return [
      for (final entry in value)
        if (entry is Map)
          entry.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static List<String> _strings(Object? value) {
    if (value is! List) return const [];
    return [
      for (final entry in value)
        if (entry != null && entry.toString().isNotEmpty) entry.toString(),
    ];
  }

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static Map<String, dynamic> _normalize(Object? value) {
    var source = value;
    if (source is String && source.trim().isNotEmpty) {
      try {
        source = jsonDecode(source);
      } on FormatException {
        return const {};
      }
    }
    if (source is! Map) return const {};
    return source.map((key, value) => MapEntry(key.toString(), value));
  }
}

class HikerNativeCarousel {
  const HikerNativeCarousel({
    required this.items,
    required this.portrait,
    required this.style,
    required this.height,
    required this.fixedHeight,
    required this.cornerRadius,
    required this.inset,
    required this.autoplay,
    required this.noLoop,
    required this.imageDecoder,
    required this.imageHeaders,
  });

  final List<HikerNativeCarouselItem> items;
  final bool portrait;
  final String style;
  final double height;
  final double fixedHeight;
  final double cornerRadius;
  final double inset;
  final bool autoplay;
  final bool noLoop;
  final String imageDecoder;
  final Map<String, String> imageHeaders;

  static HikerNativeCarousel fromMap(Map<String, dynamic> raw) {
    final rawItems = raw['items'];
    return HikerNativeCarousel(
      items: rawItems is List
          ? [
              for (final entry in rawItems)
                if (entry is Map)
                  HikerNativeCarouselItem.fromMap(
                    entry.map(
                      (key, value) => MapEntry(key.toString(), value),
                    ),
                  ),
            ]
          : const [],
      portrait: raw['portrait'] == true,
      style: HikerItem._string(raw['style']),
      height: HikerItem._number(raw['height'], 200),
      fixedHeight: HikerItem._number(raw['fixedHeight'], 0),
      cornerRadius: HikerItem._number(raw['cornerRadius'], 8),
      inset: HikerItem._number(raw['inset'], 8),
      autoplay: raw['autoplay'] != false,
      noLoop: raw['noLoop'] == true,
      imageDecoder: HikerItem._string(raw['imageDecoder']),
      imageHeaders: raw['imageHeaders'] is Map
          ? {
              for (final entry in (raw['imageHeaders'] as Map).entries)
                if (entry.value != null)
                  entry.key.toString(): entry.value.toString(),
            }
          : const {},
    );
  }
}

class HikerNativeCarouselItem {
  const HikerNativeCarouselItem({
    required this.id,
    required this.title,
    required this.pic,
    required this.url,
    required this.blurb,
    required this.score,
  });

  final String id;
  final String title;
  final String pic;
  final String url;
  final String blurb;
  final double score;

  static HikerNativeCarouselItem fromMap(Map<String, dynamic> raw) {
    return HikerNativeCarouselItem(
      id: HikerItem._string(raw['id']),
      title: HikerItem._string(raw['title']),
      pic: HikerItem._string(raw['pic']),
      url: HikerItem._string(raw['url']),
      blurb: HikerItem._string(raw['blurb']),
      score: HikerItem._number(raw['score'], 0),
    );
  }
}

class HikerNativeView {
  const HikerNativeView({required this.kind, required this.raw});

  final String kind;
  final Map<String, dynamic> raw;

  Map<String, dynamic> get item {
    final value = raw['item'];
    return value is Map
        ? value.map((key, value) => MapEntry(key.toString(), value))
        : const {};
  }

  String string(String key, [String fallback = '']) =>
      HikerItem._string(raw[key]).isEmpty
      ? fallback
      : HikerItem._string(raw[key]);
  double number(String key, double fallback) =>
      HikerItem._number(raw[key], fallback);
  int integer(String key, int fallback) =>
      HikerItem._number(raw[key], fallback.toDouble()).round();

  String itemString(String key, [String fallback = '']) {
    final value = item[key];
    final text = HikerItem._string(value);
    return text.isEmpty ? fallback : text;
  }

  double itemNumber(String key, double fallback) =>
      HikerItem._number(item[key], fallback);

  static HikerNativeView fromMap(Map<String, dynamic> raw) {
    return HikerNativeView(
      kind: HikerItem._string(raw['kind']),
      raw: raw,
    );
  }
}

class HikerItem {
  const HikerItem({required this.raw});

  final Map<String, dynamic> raw;

  static HikerItem? tryParse(Object? value) {
    if (value is! Map) return null;
    return HikerItem(
      raw: value.map(
        (key, value) => MapEntry(key.toString(), value),
      ),
    );
  }

  static List<HikerItem> parseMany(Object? value) {
    if (value is! List) return const [];
    return [
      for (final entry in value) ?tryParse(entry),
    ];
  }

  String get title => _string(raw['title']);
  String get desc => _string(raw['desc']);
  String get content => _string(raw['content']);
  String get url => _string(raw['url']);
  String get pic => _firstNonEmpty([raw['img'], raw['pic'], raw['pic_url']]);
  String get configuredColType => _string(raw['col_type']).trim();
  bool get selected =>
      raw['isSel'] == true || raw['selected'] == true || raw['select'] == true;
  String get colType {
    if (pic == '*') return 'text_1';
    return configuredColType.isEmpty ? 'movie_3' : configuredColType;
  }

  HikerItemExtra get extra => HikerItemExtra(raw['extra']);

  HikerItem copyWith(Map<String, dynamic> changes) {
    return HikerItem(
      raw: <String, dynamic>{...raw, ...changes},
    );
  }

  HikerItem withDefaultColType(String fallback) {
    final type = pic == '*'
        ? 'text_1'
        : configuredColType.isEmpty
        ? fallback.trim().isEmpty
              ? 'movie_3'
              : fallback.trim()
        : configuredColType;
    return copyWith({'col_type': type});
  }

  Map<String, dynamic> toJson() => <String, dynamic>{...raw};

  static String _firstNonEmpty(List<Object?> values) {
    for (final value in values) {
      final text = _string(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static double _number(Object? value, double fallback) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }
}

/// 详情页的首个 movie_1 是规则详情头。海阔详情展示使用“封面左、信息右”，
/// 而 movie_1 在普通列表中仍是“文字左、图片右”，因此只在详情结果里将
/// 首个详情头条目映射为 left_pic，不能全局反转 movie_1。
List<HikerItem> hikerNormalizeDetailHeaderItems(List<HikerItem> items) {
  final result = List<HikerItem>.of(items);
  for (var index = 0; index < result.length; index++) {
    if (result[index].colType != 'movie_1') continue;
    result[index] = result[index].copyWith({
      'col_type': 'movie_1_left_pic',
    });
    break;
  }
  return result;
}

/// 只有带背景型头图时才允许内容穿到 AppBar 下方；普通 movie_1/long_text
/// 详情必须保留标准工具栏占位，避免标题被重复绘制或被透明栏覆盖。
bool hikerItemsNeedOverlayToolbar(Iterable<HikerItem> items) {
  return items.take(6).any((item) {
    if (item.colType == 'movie_1_vertical_pic_blur' ||
        item.colType == 'pic_1_full') {
      return true;
    }
    final kind = item.extra.nativeView?.kind;
    return kind == 'movieDetailHeader' || kind == 'fullCoverDetailHeader';
  });
}

/// 单个 WebView 自己占据整个内容视口并由网页内部滚动。
///
/// `auto` 是海阔全屏自适应写法；`float&&100%` 是聚阅、字幕吐槽、御图网等
/// data URL 单页常用的写法。这类结果是完整嵌入文档，不属于外层列表的一页，
/// 不能被首页 `fypage` 规则继续追加、查重或显示“没有更多了”。
bool hikerIsFullViewportEmbeddedWeb(List<HikerItem> items) {
  if (items.length != 1) return false;
  final item = items.single;
  if (item.colType != 'x5_webview_single') return false;
  final parts = item.desc
      .split('&&')
      .map((value) => value.trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toSet();
  return parts.contains('auto') ||
      (parts.contains('float') && parts.contains('100%'));
}
