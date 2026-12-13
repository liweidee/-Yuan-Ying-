import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

class HikerRuleDraft {
  const HikerRuleDraft({
    required this.raw,
    this.originalTitle,
    this.isNew = false,
    this.pagesNormalized = false,
  });

  final Map<String, dynamic> raw;
  final String? originalTitle;
  final bool isNew;
  final bool pagesNormalized;

  factory HikerRuleDraft.blank({
    String group = '',
    String author = '',
  }) {
    return HikerRuleDraft(
      isNew: true,
      pagesNormalized: true,
      raw: {
        'title': '',
        'type': 'video',
        'author': author,
        'version': 1,
        'group': group,
        'icon': '',
        'url': '',
        'col_type': 'movie_3',
        'class_name': '',
        'class_url': '',
        'area_name': '',
        'area_url': '',
        'year_name': '',
        'year_url': '',
        'sort_name': '',
        'sort_url': '',
        'find_rule': '',
        'search_url': '',
        'searchFind': '',
        'detail_col_type': '',
        'detail_find_rule': '',
        'sdetail_col_type': '',
        'sdetail_find_rule': '',
        'last_chapter_rule': '',
        'ua': 'auto',
        'preRule': '',
        'proxy': '',
        'pages': '[]',
      },
    );
  }

  factory HikerRuleDraft.fromRule(HikerRule rule) {
    return HikerRuleDraft(
      originalTitle: rule.title,
      raw: Map<String, dynamic>.from(rule.raw),
    );
  }

  String get title => text('title');
  int get version => integer('version');
  String get type => text('type', 'video');
  String get colType => text('col_type', 'movie_3');
  String get group => text('group');
  String get icon => text('icon');
  String get author => text('author');

  List<HikerPageRule> get pages {
    final value = raw['pages'];
    if (value is List) return HikerPageRule.parseMany(value);
    if (value is! String || value.trim().isEmpty) return const [];
    try {
      return HikerPageRule.parseMany(jsonDecode(value));
    } on FormatException {
      return const [];
    }
  }

  String text(String key, [String fallback = '']) {
    return raw[key]?.toString() ?? fallback;
  }

  int integer(String key, [int fallback = 0]) {
    final value = raw[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  HikerRuleDraft copyWithFields(Map<String, Object?> values) {
    return HikerRuleDraft(
      originalTitle: originalTitle,
      isNew: isNew,
      pagesNormalized: pagesNormalized,
      raw: {
        ...raw,
        for (final entry in values.entries)
          if (entry.value != null) entry.key: entry.value,
      },
    );
  }

  HikerRuleDraft withVersion(int value) => copyWithFields({'version': value});

  HikerRuleDraft withPages(List<HikerPageRule> value) {
    return HikerRuleDraft(
      originalTitle: originalTitle,
      isNew: isNew,
      pagesNormalized: true,
      raw: {
        ...raw,
        'pages': jsonEncode([
          for (final page in value) page.toJson(),
        ]),
      },
    );
  }

  HikerRule toRule() {
    return HikerRule(
      raw: {
        ...raw,
        'title': title.trim(),
        'type': type.trim(),
        'version': version <= 0 ? 1 : version,
        'col_type': colType.trim(),
        if (pagesNormalized)
          'pages': jsonEncode([
            for (final page in pages) page.toJson(),
          ]),
      },
    );
  }
}

class HikerRuleValidationResult {
  const HikerRuleValidationResult(this.errors);

  final Map<String, String> errors;

  bool get valid => errors.isEmpty;
  String get firstMessage => errors.values.firstOrNull ?? '';
}

extension _FirstValidationError on Iterable<String> {
  String? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

abstract final class HikerRuleValidator {
  static final _invalidTitle = RegExp(r'[\\/:*?"<>|]');

  static HikerRuleValidationResult validate(HikerRuleDraft draft) {
    final errors = <String, String>{};
    final title = draft.title.trim();
    if (title.isEmpty) {
      errors['title'] = '小程序名称不能为空';
    } else if (_invalidTitle.hasMatch(title)) {
      errors['title'] = r'小程序名称不能包含 / : * ? " < > |';
    }
    _validatePairs(
      errors,
      draft,
      nameKey: 'class_name',
      urlKey: 'class_url',
      label: '分类',
    );
    _validatePairs(
      errors,
      draft,
      nameKey: 'area_name',
      urlKey: 'area_url',
      label: '地区',
    );
    _validatePairs(
      errors,
      draft,
      nameKey: 'year_name',
      urlKey: 'year_url',
      label: '年代',
    );
    _validatePairs(
      errors,
      draft,
      nameKey: 'sort_name',
      urlKey: 'sort_url',
      label: '排序',
    );
    final paths = <String>{};
    for (final page in draft.pages) {
      final path = page.path.trim();
      if (path.isEmpty) {
        errors['pages'] = '子页面 path 不能为空';
        break;
      }
      if (!paths.add(path)) {
        errors['pages'] = '子页面 path 重复：$path';
        break;
      }
      if (page.rule.trim().isEmpty) {
        errors['pages'] = '子页面「${page.name.isEmpty ? path : page.name}」缺少规则';
        break;
      }
    }
    return HikerRuleValidationResult(errors);
  }

  static void _validatePairs(
    Map<String, String> errors,
    HikerRuleDraft draft, {
    required String nameKey,
    required String urlKey,
    required String label,
  }) {
    final names = draft.text(nameKey).replaceAll('&amp;', '&');
    final urls = draft.text(urlKey).replaceAll('&amp;', '&');
    if (names.trim().isEmpty && urls.trim().isEmpty) return;
    if (names.split('&').length != urls.split('&').length) {
      errors[nameKey] = '$label名称和替换词数量必须一致';
      errors[urlKey] = '$label名称和替换词数量必须一致';
    }
  }
}
