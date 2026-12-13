import 'package:yuanying/modules/hiker/models/hiker_item.dart';

class HikerColTypeSpec {
  const HikerColTypeSpec({
    required this.code,
    required this.itemType,
    required this.leftRight,
    required this.span,
    required this.landSpan,
  });

  final String code;
  final int itemType;
  final int leftRight;
  final int span;
  final int landSpan;
}

/// 海阔视界 883 `ArticleColTypeEnum` 的 Dart 镜像。
///
/// 顺序必须与 Java 枚举一致，因为 `getColTypes()` 会按该顺序返回。
abstract final class HikerColTypeTable {
  static const specs = <HikerColTypeSpec>[
    HikerColTypeSpec(
      code: 'text_1',
      itemType: 5,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'text_2',
      itemType: 6,
      leftRight: 10,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'text_3',
      itemType: 11,
      leftRight: 10,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'text_4',
      itemType: 12,
      leftRight: 10,
      span: 15,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'text_5',
      itemType: 44,
      leftRight: 5,
      span: 12,
      landSpan: 12,
    ),
    HikerColTypeSpec(
      code: 'text_center_1',
      itemType: 18,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'movie_1',
      itemType: 4,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'movie_2',
      itemType: 9,
      leftRight: 12,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'movie_3',
      itemType: 1,
      leftRight: 12,
      span: 20,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'movie_1_left_pic',
      itemType: 20,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'movie_1_vertical_pic',
      itemType: 21,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'movie_1_vertical_pic_blur',
      itemType: 45,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'movie_3_marquee',
      itemType: 27,
      leftRight: 12,
      span: 20,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'pic_1',
      itemType: 7,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'pic_2',
      itemType: 8,
      leftRight: 12,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'pic_3',
      itemType: 10,
      leftRight: 3,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'pic_1_full',
      itemType: 19,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'pic_1_center',
      itemType: 51,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'pic_3_square',
      itemType: 30,
      leftRight: 0,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'pic_1_card',
      itemType: 32,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'pic_2_card',
      itemType: 47,
      leftRight: 10,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'icon_1_search',
      itemType: 33,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'icon_2',
      itemType: 17,
      leftRight: 10,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'icon_2_round',
      itemType: 35,
      leftRight: 10,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'icon_3_round_fill',
      itemType: 53,
      leftRight: 10,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'icon_3_fill',
      itemType: 55,
      leftRight: 10,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'icon_small_3',
      itemType: 25,
      leftRight: 10,
      span: 20,
      landSpan: 20,
    ),
    HikerColTypeSpec(
      code: 'icon_4',
      itemType: 13,
      leftRight: 10,
      span: 15,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'icon_4_card',
      itemType: 36,
      leftRight: 10,
      span: 15,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'icon_small_4',
      itemType: 14,
      leftRight: 10,
      span: 15,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'icon_round_4',
      itemType: 15,
      leftRight: 10,
      span: 15,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'icon_round_small_4',
      itemType: 16,
      leftRight: 10,
      span: 15,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'icon_5',
      itemType: 49,
      leftRight: 10,
      span: 12,
      landSpan: 12,
    ),
    HikerColTypeSpec(
      code: 'icon_5_no_crop',
      itemType: 58,
      leftRight: 10,
      span: 12,
      landSpan: 12,
    ),
    HikerColTypeSpec(
      code: 'long_text',
      itemType: 22,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'rich_text',
      itemType: 24,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'avatar',
      itemType: 28,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'text_icon',
      itemType: 50,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'x5_webview_single',
      itemType: 34,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'video',
      itemType: 56,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'header',
      itemType: 2,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'footer',
      itemType: 3,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'line',
      itemType: 23,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'line_blank',
      itemType: 26,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'blank_block',
      itemType: 29,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'big_blank_block',
      itemType: 31,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'flex_button',
      itemType: 37,
      leftRight: 2,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'scroll_button',
      itemType: 38,
      leftRight: 2,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'card_pic_2',
      itemType: 39,
      leftRight: 15,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'card_pic_3',
      itemType: 48,
      leftRight: 15,
      span: 20,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'card_pic_3_center',
      itemType: 52,
      leftRight: 15,
      span: 20,
      landSpan: 10,
    ),
    HikerColTypeSpec(
      code: 'card_pic_1',
      itemType: 42,
      leftRight: 15,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'card_pic_2_2',
      itemType: 40,
      leftRight: 15,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'card_pic_2_2_left',
      itemType: 41,
      leftRight: 15,
      span: 30,
      landSpan: 15,
    ),
    HikerColTypeSpec(
      code: 'input',
      itemType: 43,
      leftRight: 12,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'big_big_blank_block',
      itemType: 46,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
    HikerColTypeSpec(
      code: 'icon_1_left_pic',
      itemType: 57,
      leftRight: 0,
      span: 60,
      landSpan: 60,
    ),
  ];

  static final Map<String, HikerColTypeSpec> _byCode = {
    for (final spec in specs) spec.code: spec,
  };

  static List<String> get all => [
    for (final spec in specs) spec.code,
  ];

  static List<String> get exported => [
    for (final spec in specs)
      if (spec.code != 'header' && spec.code != 'footer') spec.code,
  ];

  static bool contains(String value) => _byCode.containsKey(value);

  static HikerColTypeSpec spec(String value) =>
      _byCode[value] ?? _byCode['movie_3']!;

  static String normalize(HikerItem item, {String fallback = 'movie_3'}) {
    if (item.pic == '*') return 'text_1';
    final configured = item.colType;
    if (contains(configured)) return configured;
    return contains(fallback) ? fallback : 'movie_3';
  }

  static int span(String type, {required bool landscape}) {
    final value = spec(type);
    return landscape ? value.landSpan : value.span;
  }

  static int leftRight(String type) => spec(type).leftRight;
}
