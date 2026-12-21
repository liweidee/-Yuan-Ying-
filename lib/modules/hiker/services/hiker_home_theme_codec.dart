import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';

class HikerHomeThemeImportException implements Exception {
  const HikerHomeThemeImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class HikerHomeThemeCodec {
  const HikerHomeThemeCodec._();

  static const String themeMarker = '￥my_home_theme￥';
  static const String singleMarker = '￥my_home_single￥';

  static bool containsCloudPaste(String source) =>
      source.contains('￥sharePaste￥');

  static bool isSingleShare(String source) =>
      source.contains(singleMarker) &&
      (!source.contains(themeMarker) ||
          source.indexOf(singleMarker) < source.indexOf(themeMarker));

  static String encodeTheme(HikerHomeTheme theme, {bool enabledOnly = false}) =>
      theme.toHikerShareText(enabledOnly: enabledOnly);

  static String encodeModule(HikerHomeModule module) {
    final encoded = base64Encode(utf8.encode(jsonEncode(module.toMap())));
    return '海阔视界，我的主页「${module.name}」元素$singleMarker$encoded';
  }

  static HikerHomeModule decodeSingleModule(String source) {
    final index = source.indexOf(singleMarker);
    if (index < 0) {
      throw const HikerHomeThemeImportException('不是海阔单项元素口令');
    }
    final encoded = source.substring(index + singleMarker.length).trim();
    final map = _decodeShareMap(encoded);
    return HikerHomeTheme.normalizeModule(HikerHomeModule.fromMap(map));
  }

  /// 支持海阔主题口令、单项口令、`NewPlanConfigFile.js` 文件和普通 JSON。
  static List<HikerHomeTheme> decode(String source) {
    final text = source.trim();
    if (text.isEmpty) {
      throw const HikerHomeThemeImportException('主题内容为空');
    }
    if (text.contains('￥sharePaste￥')) {
      throw const HikerHomeThemeImportException(
        '这是海阔云端主题口令，需要联网展开后再导入',
      );
    }
    if (text.contains(themeMarker) || text.contains(singleMarker)) {
      return <HikerHomeTheme>[
        _decodeShareText(text),
      ];
    }
    final json = _decodeJsonObject(text);
    final rawThemes = <Object?>[];
    if (json is List) {
      rawThemes.addAll(json);
    } else if (json is Map) {
      final map = json.map((key, value) => MapEntry(key.toString(), value));
      final list = map['themeList'];
      if (list is List) {
        rawThemes.addAll(list);
      } else if (map.containsKey('BookmarksList') ||
          map.containsKey('bookmarksList')) {
        rawThemes.add(<String, dynamic>{
          ...map,
          'name': (map['name'] ?? map['Name'] ?? '导入主题').toString(),
        });
      } else {
        throw const HikerHomeThemeImportException('没有识别到可导入的首页主题');
      }
    }
    final now = DateTime.now();
    final themes = <HikerHomeTheme>[];
    for (var index = 0; index < rawThemes.length; index++) {
      final value = _normalizeThemeMap(rawThemes[index]);
      final parsed = HikerHomeTheme.tryParse(value);
      if (parsed != null) {
        themes.add(
          parsed.copyWith(
            id: 'import_${now.microsecondsSinceEpoch}_$index',
            builtIn: false,
            updatedAt: now,
          ),
        );
      }
    }
    if (themes.isEmpty) {
      throw const HikerHomeThemeImportException('主题中没有可识别的模块');
    }
    return themes;
  }

  static HikerHomeTheme _decodeShareText(String text) {
    final themeIndex = text.indexOf(themeMarker);
    final singleIndex = text.indexOf(singleMarker);
    final isSingle =
        singleIndex >= 0 && (themeIndex < 0 || singleIndex < themeIndex);
    final marker = isSingle ? singleMarker : themeMarker;
    final encoded = text.substring(text.indexOf(marker) + marker.length).trim();
    final map = _decodeShareMap(encoded);
    final now = DateTime.now();
    if (isSingle) {
      final module = <String, dynamic>{
        'status': true,
        'pattern': map['pattern'] ?? 0,
        'type': map['type'] ?? 'icon_small_4',
        ...map,
      };
      return HikerHomeTheme(
        id: 'import_${now.microsecondsSinceEpoch}',
        name: (map['title'] ?? map['name'] ?? '导入元素').toString(),
        modules: <HikerHomeModule>[HikerHomeModule.fromMap(module)],
        updatedAt: now,
      );
    }
    final normalized = _normalizeThemeMap(map);
    final theme = HikerHomeTheme.tryParse(normalized);
    if (theme == null) {
      throw const HikerHomeThemeImportException('海阔主题内容格式不正确');
    }
    return theme.copyWith(
      id: 'import_${now.microsecondsSinceEpoch}',
      builtIn: false,
    );
  }

  static Map<String, dynamic> _decodeShareMap(String encoded) {
    if (encoded.isEmpty) {
      throw const HikerHomeThemeImportException('口令缺少内容');
    }
    try {
      final normalized = base64.normalize(
        encoded.replaceAll(RegExp(r'\s+'), ''),
      );
      final decoded = jsonDecode(utf8.decode(base64Decode(normalized)));
      if (decoded is! Map) {
        throw const HikerHomeThemeImportException('海阔口令内容格式不正确');
      }
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    } on HikerHomeThemeImportException {
      rethrow;
    } on Object catch (error) {
      throw HikerHomeThemeImportException('口令解析失败：$error');
    }
  }

  static Map<String, dynamic> _normalizeThemeMap(Object? value) {
    if (value is! Map) {
      throw const HikerHomeThemeImportException('主题结构不是对象');
    }
    final map = value.map((key, value) => MapEntry(key.toString(), value));
    return <String, dynamic>{
      ...map,
      'name': (map['name'] ?? map['Name'] ?? '导入主题').toString(),
      'modules': _decodeIfJsonString(
        map['modules'] ?? map['BookmarksList'] ?? map['bookmarksList'],
      ),
      'settings': _decodeIfJsonString(
        map['settings'] ?? map['SettingConfig'] ?? map['settingConfig'],
      ),
    };
  }

  static Object? _decodeIfJsonString(Object? value) {
    if (value is! String) return value;
    final text = value.trim();
    if (!text.startsWith('[') && !text.startsWith('{')) return value;
    try {
      return jsonDecode(text);
    } on FormatException {
      return value;
    }
  }

  static Object? _decodeJsonObject(String text) {
    var source = text.trim();
    if (!source.startsWith('{') && !source.startsWith('[')) {
      final firstObject = source.indexOf('{');
      final firstArray = source.indexOf('[');
      final candidates = <int>[
        if (firstObject >= 0) firstObject,
        if (firstArray >= 0) firstArray,
      ]..sort();
      if (candidates.isEmpty) {
        throw const HikerHomeThemeImportException('未识别到主题 JSON 内容');
      }
      final start = candidates.first;
      final endObject = source.lastIndexOf('}');
      final endArray = source.lastIndexOf(']');
      final end = endObject > endArray ? endObject : endArray;
      if (end >= start) source = source.substring(start, end + 1);
    }
    try {
      return jsonDecode(source);
    } on FormatException catch (error) {
      throw HikerHomeThemeImportException('主题文件不是有效 JSON：${error.message}');
    }
  }
}
