import 'manual_source_item.dart';

/// 在线源添加/编辑表单的纯数据结果。
class OnlineSourceDraft {
  final ManualSourceType type;
  final String name;
  final String api;
  final String ext;
  final int searchable;
  final int filterable;
  final int quickSearch;

  const OnlineSourceDraft({
    required this.type,
    required this.name,
    required this.api,
    this.ext = '',
    this.searchable = 1,
    this.filterable = 1,
    this.quickSearch = 1,
  });

  bool get acceptsExt => type != ManualSourceType.html;

  bool get requiresExt =>
      type == ManualSourceType.dr2 ||
      type == ManualSourceType.dr3 ||
      type == ManualSourceType.xbpq ||
      type == ManualSourceType.xyq;

  bool get usesAutomaticApi =>
      type == ManualSourceType.dr2 ||
      type == ManualSourceType.dr3 ||
      type == ManualSourceType.xbpq ||
      type == ManualSourceType.xyq;

  String get automaticApi {
    if (type == ManualSourceType.dr2) {
      return 'assets://js/lib/drpy2/drpy2.min.js';
    }
    if (type == ManualSourceType.dr3) {
      return 'assets://js/lib/drpy3/drpy3-qjs.bundle.js';
    }
    if (type == ManualSourceType.xbpq) return 'csp_XBPQ';
    if (type == ManualSourceType.xyq) return 'csp_XYQHiker';
    return '';
  }

  bool get hasValidConfiguration {
    if (usesAutomaticApi) {
      return isAcceptableAddress(type, ext);
    }
    if (requiresExt) return isAcceptableAddress(type, ext);
    return isAcceptableAddress(type, api);
  }

  String get apiLabel {
    switch (type) {
      case ManualSourceType.t4:
        return 'T4 接口 URL（完整路径）';
      case ManualSourceType.py:
        return 'PY 脚本 URL（完整路径）';
      case ManualSourceType.dr2:
        return 'DR2 库文件 URL（完整路径）';
      case ManualSourceType.dr3:
        return 'DR3 库文件 URL（完整路径）';
      case ManualSourceType.js:
        return 'JS/CAT 脚本 URL（完整路径）';
      case ManualSourceType.xbpq:
        return 'XBPQ 配置 URL（完整路径）';
      case ManualSourceType.xyq:
        return 'XYQ 配置 URL（完整路径）';
      case ManualSourceType.html:
        return 'Web 网页 URL（完整路径）';
    }
  }

  String get helperText {
    if (type == ManualSourceType.html) {
      return '支持 https://example.com/ 或 web://https://example.com/';
    }
    if (type == ManualSourceType.dr2) {
      return 'API 会自动使用内置 DR2 库，请在 ext 中填写爬虫文件 URL。';
    }
    if (type == ManualSourceType.dr3) {
      return 'API 会自动使用内置 DR3 库，请在 ext 中填写爬虫文件 URL。';
    }
    if (type == ManualSourceType.xbpq || type == ManualSourceType.xyq) {
      return 'API 会自动生成，请在 ext 中填写爬虫文件 URL。';
    }
    return '支持 http:// 或 https:// 在线地址。';
  }

  static String normalizeAddress(ManualSourceType type, String raw) {
    var value = raw.trim();
    if (type != ManualSourceType.html) return value;
    while (value.toLowerCase().startsWith('web://')) {
      value = value.substring('web://'.length).trim();
    }
    if (value.isNotEmpty && !value.contains('://')) {
      value = 'https://$value';
    }
    return 'web://$value';
  }

  static bool isAcceptableAddress(ManualSourceType type, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return false;
    if (type == ManualSourceType.html) {
      var target = value;
      while (target.toLowerCase().startsWith('web://')) {
        target = target.substring('web://'.length).trim();
      }
      if (target.isNotEmpty && !target.contains('://')) {
        target = 'https://$target';
      }
      final uri = Uri.tryParse(target);
      return uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty;
    }
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// 生成交给 SourceManager / 导出适配器的规范 Site。
  Map<String, dynamic> buildRuntimeSite({
    required String key,
    Map<String, dynamic>? preserve,
  }) {
    final base = <String, dynamic>{
      if (preserve != null) ...preserve,
      'key': key,
      'name': name,
      'searchable': searchable,
      'filterable': filterable,
      'quickSearch': quickSearch,
    }..remove('ext');

    switch (type) {
      case ManualSourceType.t4:
        return {
          ...base,
          'api': api,
          if (ext.isNotEmpty) 'ext': ext,
          'type': 4,
          'lang': 't4',
        };
      case ManualSourceType.py:
        return {
          ...base,
          'api': api,
          if (ext.isNotEmpty) 'ext': ext,
          'type': 3,
          'lang': 'hipy',
        };
      case ManualSourceType.dr2:
        return {
          ...base,
          'api': automaticApi,
          if (ext.isNotEmpty) 'ext': ext,
          'type': 3,
          'lang': 'dr2',
        };
      case ManualSourceType.dr3:
        return {
          ...base,
          'api': automaticApi,
          if (ext.isNotEmpty) 'ext': ext,
          'type': 3,
          'lang': 'dr3',
        };
      case ManualSourceType.js:
        return {
          ...base,
          'api': api,
          if (ext.isNotEmpty) 'ext': ext,
          'type': 3,
          'lang': 'js',
        };
      case ManualSourceType.xbpq:
        {
          final preservedApi = preserve?['api']?.toString() ?? '';
          return {
            ...base,
            'api': preservedApi.startsWith('csp_')
                ? preservedApi
                : automaticApi,
            if (ext.isNotEmpty) 'ext': ext,
            'type': 3,
            'lang': 'xbpq',
          };
        }
      case ManualSourceType.xyq:
        {
          final preservedApi = preserve?['api']?.toString() ?? '';
          return {
            ...base,
            'api': preservedApi.startsWith('csp_')
                ? preservedApi
                : automaticApi,
            if (ext.isNotEmpty) 'ext': ext,
            'type': 3,
            'lang': 'xyq',
          };
        }
      case ManualSourceType.html:
        return {
          ...base,
          'api': normalizeAddress(type, api),
          'type': 4,
          'lang': 'html',
        };
    }
  }
}
