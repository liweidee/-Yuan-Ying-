import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:yuanying/modules/hiker/models/hiker_manual.dart';

class HikerManualService {
  HikerManualService({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  HikerManualCatalog? _cache;

  static const categories = <({String id, String name, String asset})>[
    (
      id: 'compatibility',
      name: '兼容说明',
      asset: 'assets/hiker/manual/help_compat.json',
    ),
    (
      id: 'skills',
      name: '使用技巧',
      asset: 'assets/hiker/manual/help_skill.json',
    ),
    (
      id: 'themes',
      name: '主题指南',
      asset: 'assets/hiker/manual/help_theme.json',
    ),
    (
      id: 'icons',
      name: '图标与图片',
      asset: 'assets/hiker/manual/help_icon.json',
    ),
    (
      id: 'rules',
      name: '常用规则',
      asset: 'assets/hiker/manual/help_rules.json',
    ),
    (
      id: 'col_types',
      name: '组件样式',
      asset: 'assets/hiker/manual/help_col_type.json',
    ),
    (
      id: 'javascript',
      name: 'JS指南',
      asset: 'assets/hiker/manual/help_js.json',
    ),
    (
      id: 'tags',
      name: '资源标识',
      asset: 'assets/hiker/manual/help_tag.json',
    ),
    (
      id: 'detail_lists',
      name: '二级列表',
      asset: 'assets/hiker/manual/help_film_list_rules.json',
    ),
    (
      id: 'web_bridge',
      name: '网页接口',
      asset: 'assets/hiker/manual/help_web_bridge.json',
    ),
    (
      id: 'auto_import',
      name: '口令标识',
      asset: 'assets/hiker/manual/help_auto_import.json',
    ),
    (
      id: 'routing',
      name: '链接跳转路由',
      asset: 'assets/hiker/manual/help_link.json',
    ),
    (
      id: 'apis',
      name: '开放API接口',
      asset: 'assets/hiker/manual/help_api.json',
    ),
  ];

  Future<HikerManualCatalog> load() async {
    final cached = _cache;
    if (cached != null) return cached;
    final loaded = await Future.wait([
      for (final category in categories)
        _loadCategory(category.id, category.name, category.asset),
    ]);
    return _cache = HikerManualCatalog(loaded);
  }

  Future<HikerManualCategory> _loadCategory(
    String id,
    String name,
    String assetPath,
  ) async {
    final raw = await _bundle.loadString(assetPath);
    final value = jsonDecode(raw);
    if (value is! Map) {
      throw const FormatException('开发者手册分类格式错误');
    }
    final records = value['records'];
    if (records is! List) {
      throw FormatException('$assetPath 缺少 records');
    }
    return HikerManualCategory(
      id: id,
      name: name,
      assetPath: assetPath,
      sections: [
        for (final record in records)
          if (record is Map)
            HikerManualSection(
              title: record['date']?.toString() ?? '',
              records: switch (record['records']) {
                final List entries => [
                  for (final entry in entries)
                    if (entry != null) entry.toString(),
                ],
                _ => const [],
              },
            ),
      ],
    );
  }
}
