import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';

class HikerRule {
  const HikerRule({required this.raw});

  final Map<String, dynamic> raw;

  static HikerRule? tryParse(Object? value) {
    if (value is! Map) return null;
    final raw = value.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    if (_string(raw['title']).trim().isEmpty) return null;
    return HikerRule(raw: raw);
  }

  static HikerRule? tryParseJsonText(String text) {
    try {
      return tryParse(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  static List<HikerRule> parseJsonRules(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is List) {
        return [
          for (final entry in decoded) ?tryParse(entry),
        ];
      }
      final rule = tryParse(decoded);
      return rule == null ? const [] : [rule];
    } on FormatException {
      return const [];
    }
  }

  String get title => _string(raw['title']);
  String get author => _string(raw['author']);
  int get version => _int(raw['version']);
  String get url => _string(raw['url']);
  String get type => _string(raw['type']);
  String get colType => _string(raw['col_type']);
  String get className => _string(raw['class_name']);
  String get classUrl => _string(raw['class_url']);
  String get areaName => _string(raw['area_name']);
  String get areaUrl => _string(raw['area_url']);
  String get sortName => _string(raw['sort_name']);
  String get sortUrl => _string(raw['sort_url']);
  String get yearName => _string(raw['year_name']);
  String get yearUrl => _string(raw['year_url']);
  String get findRule => _string(raw['find_rule']);
  String get chapterFind => _string(raw['chapter_find']);
  String get movieFind => _string(raw['movie_find']);
  String get searchFind => _string(raw['searchFind']);
  String get searchUrl => _string(raw['search_url']);
  String get titleColor => _string(raw['titleColor']);
  String get group => _string(raw['group']);
  String get detailColType => _string(raw['detail_col_type']);
  String get detailFindRule => _string(raw['detail_find_rule']);
  String get searchDetailColType => _string(raw['sdetail_col_type']);
  String get searchDetailFindRule => _string(raw['sdetail_find_rule']);
  String get ua => _string(raw['ua']);
  String get preRule => _string(raw['preRule']);
  String get proxy => _string(raw['proxy']);
  String get icon => _string(raw['icon']);
  String get firstHeader => _string(raw['firstHeader']);
  String get lastChapterRule => _string(raw['last_chapter_rule']);
  String get params => _string(raw['params']);
  String get storage => _string(raw['storage']);
  int get gmtCreate => _int(raw['gmtCreate']);
  int get gmtModified => _int(raw['gmtModified']);
  int get lastUseTime => _int(raw['lastUseTime']);
  int get orderIndex => _int(raw['orderIndex']);
  String get pinYin => _string(raw['pinYin']);
  bool get selected => raw['selected'] == true;
  bool get batchDeleting => raw['batchDeleting'] == true;
  String get displayName => _string(raw['displayName']);
  String get displayTitle => displayName.trim().isEmpty ? title : displayName;

  Object? get pagesValue => raw['pages'];

  List<HikerPageRule> get pageList {
    final pages = _parsePages(raw['pages']);
    if (pages.isNotEmpty) return pages;
    return HikerPageRule.parseMany(raw['pageList']);
  }

  bool get hasInvalidPages {
    final pages = raw['pages'];
    if (pages == null || pages == '') return false;
    if (pages is List) {
      return pages.length > pageList.length;
    }
    if (pages is String) {
      try {
        final decoded = jsonDecode(pages);
        return decoded is! List || decoded.length > pageList.length;
      } on FormatException {
        return true;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...raw,
      if (pageList.isNotEmpty)
        'pages': jsonEncode(
          pageList.map((page) => page.toJson()).toList(growable: false),
        ),
    };
  }

  Map<String, dynamic> toShareJson() {
    const excluded = <String>{
      'storage',
      'pageList',
      'id',
      'order',
      'gmtCreate',
      'gmtModified',
      'lastUseTime',
      'displayName',
      'saved',
      'selected',
      'batchDeleting',
      'orderIndex',
    };
    return <String, dynamic>{
      for (final entry in raw.entries)
        if (!excluded.contains(entry.key)) entry.key: entry.value,
      if (pageList.isNotEmpty)
        'pages': jsonEncode(
          pageList.map((page) => page.toJson()).toList(growable: false),
        ),
    };
  }

  static List<HikerPageRule> _parsePages(Object? value) {
    if (value is List) return HikerPageRule.parseMany(value);
    if (value is! String || value.trim().isEmpty) return const [];
    try {
      return HikerPageRule.parseMany(jsonDecode(value));
    } on FormatException {
      return const [];
    }
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
