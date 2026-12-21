import 'dart:convert';

enum HikerHomeSettingKind { text, boolean, integer }

class HikerHomeSettingDefinition {
  const HikerHomeSettingDefinition({
    required this.key,
    required this.title,
    required this.defaultValue,
    this.kind = HikerHomeSettingKind.text,
    this.hidden = false,
  });

  final String key;
  final String title;
  final Object defaultValue;
  final HikerHomeSettingKind kind;
  final bool hidden;
}

class HikerHomeModule {
  const HikerHomeModule({
    this.name = '',
    this.title = '',
    this.url = '',
    this.icon = '',
    this.desc = '',
    this.type = 'icon_small_4',
    this.code = '',
    this.notes = '',
    this.pattern = 0,
    this.status = true,
    this.foldStatus = true,
    this.mark = '',
    this.children = const <HikerHomeModule>[],
    this.extra = const <String, dynamic>{},
  });

  final String name;
  final String title;
  final String url;
  final String icon;
  final String desc;
  final String type;
  final String code;
  final String notes;
  final int pattern;
  final bool status;
  final bool foldStatus;
  final String mark;
  final List<HikerHomeModule> children;
  final Map<String, dynamic> extra;

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    if (title.trim().isNotEmpty) return title.trim();
    if (notes.trim().isNotEmpty) return notes.trim();
    return pattern == 2 ? '代码模块' : type;
  }

  bool get usesRecentRules {
    if (url.trim() == 'hiker://recentRules') return true;
    // 只有直接返回 getLastRules 结果的简单模块才映射为“最近访问”。
    // 自定义按钮的点击脚本也可能在长函数里引用 getLastRules，不能把
    // 整个按钮误判成最近访问栏（例如“常用”按钮）。
    final source = code.trim();
    if (source.isEmpty) return false;
    return RegExp(
      r'^(?:(?:var|let|const)\s+([A-Za-z_$][\w$]*)\s*=\s*)?'
      r'(?:return\s+)?getLastRules\s*\([^)]*\)\s*;?'
      r'(?:\s*\1\s*;?)?$',
      dotAll: true,
    ).hasMatch(source);
  }

  HikerHomeModule copyWith({
    String? name,
    String? title,
    String? url,
    String? icon,
    String? desc,
    String? type,
    String? code,
    String? notes,
    int? pattern,
    bool? status,
    bool? foldStatus,
    String? mark,
    List<HikerHomeModule>? children,
    Map<String, dynamic>? extra,
  }) {
    return HikerHomeModule(
      name: name ?? this.name,
      title: title ?? this.title,
      url: url ?? this.url,
      icon: icon ?? this.icon,
      desc: desc ?? this.desc,
      type: type ?? this.type,
      code: code ?? this.code,
      notes: notes ?? this.notes,
      pattern: pattern ?? this.pattern,
      status: status ?? this.status,
      foldStatus: foldStatus ?? this.foldStatus,
      mark: mark ?? this.mark,
      children: children ?? this.children,
      extra: extra ?? this.extra,
    );
  }

  List<HikerHomeModule> flattenEnabled() {
    if (!status) return const <HikerHomeModule>[];
    if (pattern != 3) return <HikerHomeModule>[this];
    if (!foldStatus || children.isEmpty) return const <HikerHomeModule>[];
    return <HikerHomeModule>[
      for (final child in children) ...child.flattenEnabled(),
    ];
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'name': name,
    'title': title,
    'url': url,
    'icon': icon,
    'desc': desc,
    'type': type,
    'code': code,
    'notes': notes,
    'pattern': pattern,
    'status': status,
    if (pattern == 3) ...{
      'fold_status': foldStatus,
      'mark': mark,
    },
    if (children.isNotEmpty)
      'list': children.map((item) => item.toMap()).toList(growable: false),
  };

  /// 883 `export()` 会删掉等于 `bookTemplate` 默认值的字段。
  Map<String, dynamic> toHikerShareMap() {
    final result = <String, dynamic>{
      ...extra,
      'title': title,
      'url': url,
      'icon': icon,
      'code': code,
      'desc': desc,
      'name': name,
      'type': type,
      'status': status,
      'pattern': pattern,
      if (pattern == 3) ...{
        'fold_status': foldStatus,
        'mark': mark,
      },
      if (children.isNotEmpty)
        'list': children
            .map((item) => item.toHikerShareMap())
            .toList(growable: false),
    };
    const defaults = <String, Object>{
      'title': '',
      'url': '',
      'icon': '',
      'code': '',
      'desc': '',
      'name': '',
      'type': 'icon_small_4',
      'status': true,
      'pattern': 0,
    };
    result.removeWhere(
      (key, value) => defaults.containsKey(key) && value == defaults[key],
    );
    return result;
  }

  /// 单项口令保留完整字段，与 883 `JSON.stringify(item)` 一致。
  Map<String, dynamic> toHikerSingleShareMap() => toMap();

  factory HikerHomeModule.fromMap(Object? value) {
    final map = value is Map
        ? value.map((key, value) => MapEntry(key.toString(), value))
        : const <String, dynamic>{};
    final known = <String>{
      'name',
      'title',
      'url',
      'icon',
      'pic_url',
      'desc',
      'type',
      'col_type',
      'code',
      'notes',
      'pattern',
      'status',
      'fold_status',
      'mark',
      'list',
    };
    final childrenValue = map['list'];
    return HikerHomeModule(
      name: map['name']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      url: map['url']?.toString() ?? '',
      icon: (map['icon'] ?? map['pic_url'])?.toString() ?? '',
      desc: map['desc']?.toString() ?? '',
      type: (map['type'] ?? map['col_type'] ?? 'icon_small_4').toString(),
      code: map['code']?.toString() ?? '',
      notes: map['notes']?.toString() ?? '',
      pattern: _toInt(map['pattern']),
      status: map['status'] != false,
      foldStatus: map['fold_status'] != false,
      mark: map['mark']?.toString() ?? '',
      children: childrenValue is List
          ? childrenValue.map(HikerHomeModule.fromMap).toList(growable: false)
          : const <HikerHomeModule>[],
      extra: <String, dynamic>{
        for (final entry in map.entries)
          if (!known.contains(entry.key)) entry.key: entry.value,
      },
    );
  }

  static int _toInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class HikerHomeTheme {
  const HikerHomeTheme({
    required this.id,
    required this.name,
    required this.modules,
    this.settings = const <String, dynamic>{},
    this.builtIn = false,
    this.orderIndex = 0,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final List<HikerHomeModule> modules;
  final Map<String, dynamic> settings;
  final bool builtIn;
  final int orderIndex;
  final DateTime updatedAt;

  static const String defaultThemeId = 'builtin_default';
  static const List<HikerHomeSettingDefinition> settingDefinitions = [
    HikerHomeSettingDefinition(
      key: 'myYiYan',
      title: '本地一言',
      defaultValue:
          '长风破浪会有时，直挂云帆济沧海。||人生得意须尽欢，莫使金樽空对月。||'
          '书山有路勤为径，学海无涯苦作舟。||唯有长江水，无语东流。||'
          '莫愁前路无知己，天下谁人不识君。',
    ),
    HikerHomeSettingDefinition(
      key: 'topPic',
      title: 'Logo 链接',
      defaultValue: 'hiker://images/logo',
    ),
    HikerHomeSettingDefinition(
      key: 'avatarPic',
      title: '头像链接',
      defaultValue: '',
    ),
    HikerHomeSettingDefinition(
      key: 'hitokotoSwitch',
      title: 'Logo 一言开关',
      defaultValue: true,
      kind: HikerHomeSettingKind.boolean,
    ),
    HikerHomeSettingDefinition(
      key: 'logoType',
      title: 'Logo 样式',
      defaultValue: 'pic_1_card',
    ),
    HikerHomeSettingDefinition(
      key: 'maxHomeCount',
      title: '常用小程序加载数',
      defaultValue: 12,
      kind: HikerHomeSettingKind.integer,
    ),
    HikerHomeSettingDefinition(
      key: 'myVariables',
      title: '自定义常量',
      defaultValue: '',
    ),
    HikerHomeSettingDefinition(
      key: 'setting',
      title: '设置路径',
      defaultValue: '',
      hidden: true,
    ),
    HikerHomeSettingDefinition(
      key: 'DATE',
      title: '系统时间戳',
      defaultValue: 0,
      kind: HikerHomeSettingKind.integer,
      hidden: true,
    ),
  ];
  static final Map<String, HikerHomeSettingDefinition> settingDefinitionMap = {
    for (final item in settingDefinitions) item.key: item,
  };

  static Map<String, dynamic> defaultSettings() => <String, dynamic>{
    for (final item in settingDefinitions)
      if (!item.hidden) item.key: item.defaultValue,
  };

  HikerHomeTheme copyWith({
    String? id,
    String? name,
    List<HikerHomeModule>? modules,
    Map<String, dynamic>? settings,
    bool? builtIn,
    int? orderIndex,
    DateTime? updatedAt,
  }) {
    return HikerHomeTheme(
      id: id ?? this.id,
      name: name ?? this.name,
      modules: modules ?? this.modules,
      settings: settings ?? this.settings,
      builtIn: builtIn ?? this.builtIn,
      orderIndex: orderIndex ?? this.orderIndex,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'name': name,
    'modules': modules.map((module) => module.toMap()).toList(growable: false),
    'settings': settings,
    'builtIn': builtIn,
    'orderIndex': orderIndex,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  Object? valueOfSetting(String key) {
    final definition = settingDefinitionMap[key];
    final raw = settings[key];
    if (raw == null) return definition?.defaultValue;
    return _normalizeSettingValue(definition, raw);
  }

  bool settingEnabled(String key) {
    final value = valueOfSetting(key);
    if (value is bool) return value;
    return value?.toString().toLowerCase() == 'true';
  }

  int settingInt(String key, {required int fallback}) {
    final value = valueOfSetting(key);
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  Map<String, dynamic> get visibleSettings => <String, dynamic>{
    for (final definition in settingDefinitions)
      if (!definition.hidden) definition.key: valueOfSetting(definition.key),
  };

  Map<String, dynamic> toHikerShareData({bool enabledOnly = false}) =>
      <String, dynamic>{
        'Date': _formatDate(updatedAt),
        'Name': name,
        'BookmarksList': modules
            .where((module) => !enabledOnly || module.status)
            .map((module) => module.toHikerShareMap())
            .toList(growable: false),
        'SettingConfig': visibleSettings,
      };

  String toHikerShareText({bool enabledOnly = false, String? shareName}) {
    final data = toHikerShareData(enabledOnly: enabledOnly);
    final displayName = shareName?.trim() ?? name;
    data['Name'] = displayName;
    final encoded = base64Encode(utf8.encode(jsonEncode(data)));
    return '海阔视界，我的主页「$displayName」主题￥my_home_theme￥$encoded';
  }

  String exportModuleText(HikerHomeModule module) {
    final itemName = module.name.trim();
    final encoded = base64Encode(utf8.encode(jsonEncode(module.toMap())));
    return '海阔视界，我的主页「$itemName」元素￥my_home_single￥$encoded';
  }

  static String? validateModuleName(
    String raw, {
    Iterable<HikerHomeModule> roots = const <HikerHomeModule>[],
    String? replacingName,
  }) {
    final name = raw.trim();
    if (name.isEmpty) return 'ID 名称不能为空';
    if (name.length > 25) return 'ID 名称不能超过 25 个字符';
    if (!RegExp(r'^[A-Za-z0-9_\u4e00-\u9fa5]+$').hasMatch(name)) {
      return 'ID 名称只能包含中文、英文、数字和下划线';
    }
    bool contains(Iterable<HikerHomeModule> items) {
      for (final item in items) {
        if (item.name == name && item.name != replacingName) return true;
        if (item.pattern == 3 && contains(item.children)) return true;
      }
      return false;
    }

    return contains(roots) ? 'ID 名称已存在：$name' : null;
  }

  static bool isGroup(HikerHomeModule item) => item.pattern == 3;

  static HikerHomeModule normalizeModule(HikerHomeModule item) {
    final template = item.pattern == 2
        ? <String, dynamic>{
            'title': '',
            'code': '',
            'status': true,
            'pattern': 2,
          }
        : <String, dynamic>{
            'title': '',
            'url': '',
            'icon': '',
            'desc': '',
            'name': '',
            'type': 'icon_small_4',
            'status': true,
            'pattern': 0,
          };
    final map = item.toMap();
    for (final entry in template.entries) {
      map[entry.key] ??= entry.value;
    }
    return HikerHomeModule.fromMap(map);
  }

  static HikerHomeTheme empty({
    required String id,
    required String name,
    int orderIndex = 0,
  }) {
    final now = DateTime.now();
    return HikerHomeTheme(
      id: id,
      name: name,
      modules: const <HikerHomeModule>[],
      settings: defaultSettings(),
      orderIndex: orderIndex,
      updatedAt: now,
    );
  }

  static HikerHomeTheme? tryParse(Object? value) {
    if (value is! Map) return null;
    final map = value.map((key, value) => MapEntry(key.toString(), value));
    final name = (map['name'] ?? map['Name'])?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    final id = (map['id']?.toString().trim().isNotEmpty ?? false)
        ? map['id'].toString()
        : 'theme_${DateTime.now().microsecondsSinceEpoch}';
    final rawModules = map['modules'] ?? map['BookmarksList'];
    final modules = _decodeJsonValue(rawModules);
    final rawSettings = map['settings'] ?? map['SettingConfig'];
    final settings = _decodeJsonValue(rawSettings);
    final timestamp = map['updatedAt'];
    final normalizedSettings = <String, dynamic>{
      ...defaultSettings(),
      if (settings is Map)
        for (final entry in settings.entries) entry.key.toString(): entry.value,
    };
    if (normalizedSettings['recentCount'] != null &&
        settings is Map &&
        !settings.containsKey('maxHomeCount')) {
      normalizedSettings['maxHomeCount'] = normalizedSettings['recentCount'];
    }
    normalizedSettings.remove('recentCount');
    return HikerHomeTheme(
      id: id,
      name: name,
      modules: modules is List
          ? modules
                .map(HikerHomeModule.fromMap)
                .map(normalizeModule)
                .toList(growable: false)
          : const <HikerHomeModule>[],
      settings: <String, dynamic>{
        for (final entry in normalizedSettings.entries)
          entry.key: _normalizeSettingValue(
            settingDefinitionMap[entry.key],
            entry.value,
          ),
      },
      builtIn: map['builtIn'] == true || id == defaultThemeId,
      orderIndex: map['orderIndex'] is num
          ? (map['orderIndex'] as num).toInt()
          : 0,
      updatedAt: timestamp is num
          ? DateTime.fromMillisecondsSinceEpoch(timestamp.toInt())
          : DateTime.tryParse(timestamp?.toString() ?? '') ?? DateTime.now(),
    );
  }

  static HikerHomeTheme builtInDefault() {
    return HikerHomeTheme(
      id: defaultThemeId,
      name: '默认主题',
      builtIn: true,
      orderIndex: 0,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
      settings: <String, dynamic>{
        ...defaultSettings(),
        'topPic': 'hiker://images/home_pic2',
      },
      modules: const <HikerHomeModule>[
        HikerHomeModule(
          name: '海报',
          title: '我的主页',
          url: 'hiker://empty',
          icon: '@js:logoPic',
          desc: '0',
          type: 'card_pic_1',
        ),
        HikerHomeModule(
          name: '收藏',
          title: '收藏',
          url: 'hiker://collection',
          icon: 'hiker://images/collection',
          type: 'icon_5',
        ),
        HikerHomeModule(
          name: '历史',
          title: '历史',
          url: 'hiker://history',
          icon: 'hiker://images/home_history2',
          type: 'icon_5',
        ),
        HikerHomeModule(
          name: '下载',
          title: '下载',
          url: 'hiker://download',
          icon: 'hiker://images/home_download',
          type: 'icon_5',
        ),
        HikerHomeModule(
          name: '主页设置',
          title: '主题',
          url: 'hiker://homeTheme',
          icon: 'hiker://images/home_setting',
          type: 'icon_5',
        ),
        HikerHomeModule(
          name: 'line_blank',
          notes: 'line_blank',
          type: 'line_blank',
        ),
        HikerHomeModule(
          name: '搜索框',
          title: '',
          url: 'hiker://search',
          icon: 'hiker://images/search',
          type: 'icon_1_search',
        ),
        HikerHomeModule(
          name: '常用小程序',
          pattern: 2,
          type: 'scroll_button',
          code: 'var rules=getLastRules(12); rules',
        ),
        HikerHomeModule(
          name: '收藏卡片',
          title:
              "@js:'““””我的收藏\\n\\n\\<small>'+collection.length+'条珍藏</small>'",
          url: 'hiker://collection',
          icon: '@js:colPicUrl',
          desc: '25',
          type: 'card_pic_2',
        ),
        HikerHomeModule(
          name: '小程序卡片',
          title: "@js:'小程序（'+getRuleCount()+'）'",
          url: 'hiker://home',
          icon: 'hiker://images/home_pic1',
          desc: '0',
          type: 'card_pic_2_2',
        ),
        HikerHomeModule(
          name: '影视首页',
          title: '影视首页',
          url: 'hiker://app@home',
          icon: 'hiker://images/home_pic1',
          desc: '聚合内容',
          type: 'card_pic_2_2',
        ),
        HikerHomeModule(
          name: '本地文件',
          title: '本地文件',
          url: 'hiker://app@localFile',
          icon: 'hiker://images/home_pic2',
          desc: '本地媒体与目录',
          type: 'card_pic_2',
        ),
        HikerHomeModule(
          name: '直播',
          title: '直播',
          url: 'hiker://app@live',
          icon: 'hiker://images/home_pic3',
          desc: '电视与直播频道',
          type: 'card_pic_2_2_left',
        ),
        HikerHomeModule(
          name: '浏览',
          title: '浏览',
          url: 'hiker://app@browser',
          icon: 'hiker://images/home_late',
          desc: '内置浏览器',
          type: 'card_pic_2_2_left',
        ),
      ],
    );
  }

  static String _formatDate(DateTime value) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }

  static Object? _decodeJsonValue(Object? value) {
    if (value is String) {
      final source = value.trim();
      if (source.startsWith('[') || source.startsWith('{')) {
        try {
          return jsonDecode(source);
        } on FormatException {
          return value;
        }
      }
    }
    return value;
  }

  static Object? _normalizeSettingValue(
    HikerHomeSettingDefinition? definition,
    Object? value,
  ) {
    switch (definition?.kind) {
      case HikerHomeSettingKind.boolean:
        if (value is bool) return value;
        if (value is num) return value != 0;
        return value?.toString().trim().toLowerCase() == 'true';
      case HikerHomeSettingKind.integer:
        if (value is int) return value;
        if (value is num) return value.toInt();
        return int.tryParse(value?.toString() ?? '');
      case HikerHomeSettingKind.text:
      case null:
        return value;
    }
  }
}
