// lib/modules/manual_source/models/manual_source_item.dart

enum ManualSourceType {
  py,
  dr2,
  dr3,
  js,
  xbpq,
  xyq,
  t4,
  html,
  ;

  String get dirName {
    switch (this) {
      case ManualSourceType.py:
        return 'hipy';
      case ManualSourceType.dr2:
        return 'dr2';
      case ManualSourceType.dr3:
        return 'dr3';
      case ManualSourceType.js:
        return 'js';
      case ManualSourceType.html:
        return 'html';
      case ManualSourceType.xbpq:
        return 'xbpq';
      case ManualSourceType.xyq:
        return 'xyq';
      case ManualSourceType.t4:
        return '';
    }
  }

  /// 单文件选择模式下的默认扩展名
  /// （HTML 类型多选时由 edit dialog 单独指定 ['html', 'json', 'js']）
  String get ext {
    switch (this) {
      case ManualSourceType.py:
        return 'py';
      case ManualSourceType.html:
        return 'html';
      case ManualSourceType.t4:
        return '';
      case ManualSourceType.xbpq:
      case ManualSourceType.xyq:
        return 'json';
      default:
        return 'js';
    }
  }

  String get label {
    switch (this) {
      case ManualSourceType.py:
        return 'PY';
      case ManualSourceType.dr2:
        return 'DR2';
      case ManualSourceType.dr3:
        return 'DR3';
      case ManualSourceType.js:
        return 'JS';
      case ManualSourceType.html:
        return 'HTML';
      case ManualSourceType.xbpq:
        return 'XBPQ';
      case ManualSourceType.xyq:
        return 'XYQ';
      case ManualSourceType.t4:
        return 'T4';
    }
  }

  /// 仅用于添加弹窗中的类型下拉框，筛选 Tab 继续使用短名称 [label]。
  String get dialogLabel {
    switch (this) {
      case ManualSourceType.py:
        return 'PY 爬虫源';
      case ManualSourceType.dr2:
        return 'DR2 爬虫源';
      case ManualSourceType.dr3:
        return 'DR3 爬虫源';
      case ManualSourceType.js:
        return 'JS 爬虫源';
      case ManualSourceType.html:
        return 'HTML 网页源';
      case ManualSourceType.xbpq:
        return 'XBPQ 爬虫源';
      case ManualSourceType.xyq:
        return 'XYQ 爬虫源';
      case ManualSourceType.t4:
        return 'T4 接口';
    }
  }

  /// HTML 类型是否支持多文件选择
  bool get isMultiFile => this == ManualSourceType.html;

  bool get isFileBased => this != ManualSourceType.t4;

  static ManualSourceType? fromDir(String dir) {
    for (final t in ManualSourceType.values) {
      if (t.dirName == dir) return t;
    }
    return null;
  }
}

class ManualSourceItem {
  final ManualSourceType type;
  final String name;
  final String path;
  final int size;
  final DateTime modified;
  final String? storageId;
  final String? sourceKey;
  final bool online;
  final Map<String, dynamic>? runtimeSite;
  final bool disabled;
  final int searchable;
  final int filterable;
  final int quickSearch;
  final String ext;

  /// 自定义显示名（优先级高于默认 `name(label)` 格式）
  /// 用于 `.web.json` 源从 json 中读取真实名称
  final String? customDisplayName;

  ManualSourceItem({
    required this.type,
    required this.name,
    required this.path,
    required this.size,
    required this.modified,
    this.storageId,
    this.sourceKey,
    this.online = false,
    this.runtimeSite,
    this.disabled = false,
    this.searchable = 1,
    this.filterable = 1,
    this.quickSearch = 1,
    this.ext = '',
    this.customDisplayName,
  });

  String get id => storageId ?? 'manual_${type.name}_$name';

  /// 是否为应用本地文件（而不是在线 URL 或外部路径）。
  bool get isLocalFile => !online;

  /// Web Tab 直接加载远程首页，不需要读取本地文件。
  bool get isWebRemote => type == ManualSourceType.html && online;

  String get displayName => customDisplayName ?? '$name(${type.label})';

  String get webHomeKey {
    final configured = runtimeSite?['key']?.toString().trim() ?? '';
    return configured.isNotEmpty ? configured : sourceKey ?? id;
  }

  String get sizeText {
    if (online || !type.isFileBased) return '';
    if (size < 1024) return '${size}B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)}KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)}MB';
  }

  String get tagLine {
    final s = searchable == 1 ? '可搜' : '不可搜';
    final q = quickSearch == 1 ? '快搜' : '不快搜';
    final f = filterable == 1 ? '筛选' : '不筛选';
    return '$s $q $f';
  }
}

class ManualSourceMeta {
  final int searchable;
  final int filterable;
  final int quickSearch;
  final bool disabled;
  final String? name;
  final String? api;
  final String? ext;
  final String? sourceKey;
  final String? manualKind;
  final bool online;
  final Map<String, dynamic>? runtimeSite;

  const ManualSourceMeta({
    this.searchable = 1,
    this.filterable = 1,
    this.quickSearch = 1,
    this.disabled = false,
    this.name,
    this.api,
    this.ext,
    this.sourceKey,
    this.manualKind,
    this.online = false,
    this.runtimeSite,
  });

  factory ManualSourceMeta.fromJson(Map<String, dynamic> j) {
    final rawSite = j['runtimeSite'];
    return ManualSourceMeta(
      searchable: (j['searchable'] as num?)?.toInt() ?? 1,
      filterable: (j['filterable'] as num?)?.toInt() ?? 1,
      quickSearch: (j['quickSearch'] as num?)?.toInt() ?? 1,
      disabled: j['disabled'] == true,
      name: j['name']?.toString(),
      api: j['api']?.toString(),
      ext: j['ext']?.toString(),
      sourceKey: j['sourceKey']?.toString(),
      manualKind: j['manualKind']?.toString(),
      online: j['online'] == true,
      runtimeSite: rawSite is Map ? Map<String, dynamic>.from(rawSite) : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'searchable': searchable,
    'filterable': filterable,
    'quickSearch': quickSearch,
    'disabled': disabled,
    if (name != null) 'name': name,
    if (api != null) 'api': api,
    if (ext != null) 'ext': ext,
    if (sourceKey != null) 'sourceKey': sourceKey,
    if (manualKind != null) 'manualKind': manualKind,
    if (online) 'online': true,
    if (runtimeSite != null) 'runtimeSite': runtimeSite,
  };

  ManualSourceMeta copyWith({
    int? searchable,
    int? filterable,
    int? quickSearch,
    bool? disabled,
    String? name,
    String? api,
    String? ext,
    String? sourceKey,
    String? manualKind,
    bool? online,
    Map<String, dynamic>? runtimeSite,
  }) => ManualSourceMeta(
    searchable: searchable ?? this.searchable,
    filterable: filterable ?? this.filterable,
    quickSearch: quickSearch ?? this.quickSearch,
    disabled: disabled ?? this.disabled,
    name: name ?? this.name,
    api: api ?? this.api,
    ext: ext ?? this.ext,
    sourceKey: sourceKey ?? this.sourceKey,
    manualKind: manualKind ?? this.manualKind,
    online: online ?? this.online,
    runtimeSite: runtimeSite ?? this.runtimeSite,
  );
}
