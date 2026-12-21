import 'dart:convert';

import 'package:crypto/crypto.dart';

enum HikerContentRecordKind {
  detailList('二级列表'),
  webView('网页浏览'),
  videoUrl('视频链接');

  const HikerContentRecordKind(this.hikerType);

  final String hikerType;

  static HikerContentRecordKind fromValue(Object? value) {
    final raw = value?.toString().trim() ?? '';
    for (final kind in values) {
      if (kind.name == raw ||
          kind.hikerType == raw ||
          kind.name.toLowerCase() == raw.toLowerCase()) {
        return kind;
      }
    }
    if (raw.toLowerCase().contains('video') || raw.contains('视频')) {
      return videoUrl;
    }
    if (raw.toLowerCase().contains('web') || raw.contains('网页')) {
      return webView;
    }
    return detailList;
  }
}

/// 海阔内容级历史/收藏记录。
///
/// 每条记录都携带来源小程序快照，既能全局展示，也能按 `rule`/`group`
/// 过滤。它与规则级收藏（[HikerRuleStore.favoritesBox]）完全独立。
class HikerContentRecord {
  const HikerContentRecord({
    required this.ruleTitle,
    required this.kind,
    required this.url,
    required this.title,
    this.ruleGroup = '',
    this.ruleBaseUrl = '',
    this.ruleSnapshot = const <String, dynamic>{},
    this.picUrl = '',
    this.group = '',
    this.params = const <String, dynamic>{},
    this.videoUrl = '',
    this.extraData = const <String, dynamic>{},
    required this.createdAt,
    required this.updatedAt,
    this.lastViewedAt,
  });

  final String ruleTitle;
  final String ruleGroup;
  final String ruleBaseUrl;
  final Map<String, dynamic> ruleSnapshot;
  final HikerContentRecordKind kind;
  final String url;
  final String title;
  final String picUrl;
  final String group;
  final Map<String, dynamic> params;
  final String videoUrl;
  final Map<String, dynamic> extraData;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastViewedAt;

  static final RegExp _refreshOnlyAction = RegExp(
    r'''refreshPage\s*\([^)]*\)[\s\S]*?return\s*['"]hiker://empty['"]''',
    caseSensitive: false,
  );

  /// 仅刷新当前页的线路切换等动作依赖原页面内存状态，不能作为独立内容记录恢复。
  static bool isNonRestorableActionUrl(String value) {
    final trimmed = value.trim();
    final lower = trimmed.toLowerCase();
    if (!lower.contains('@lazyrule=') && !lower.contains('@rule=')) {
      return false;
    }
    return _refreshOnlyAction.hasMatch(trimmed);
  }

  String get displayTitle => title.trim().isEmpty ? url : title.trim();
  String get displayRuleTitle =>
      ruleTitle.trim().isEmpty ? '未知小程序' : ruleTitle.trim();
  String get displayGroup =>
      group.trim().isEmpty ? ruleGroup.trim() : group.trim();
  String get ruleIcon => ruleSnapshot['icon']?.toString().trim() ?? '';

  /// 早期记录创建时尚未保存列表项封面；动态详情脚本的调用参数里仍保留了
  /// 封面地址时，用它补足卡片封面，不改写原始记录。
  String get displayCoverUrl {
    final explicit = picUrl.trim();
    if (explicit.isNotEmpty) return explicit;
    final source = url.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
    for (final match in RegExp(
      r'''(?:https?:)?//[^"'\s<>]+''',
    ).allMatches(source)) {
      final candidate = match.group(0)!.replaceFirst(RegExp(r'[),;]+$'), '');
      if (RegExp(
        r'\.(?:jpe?g|png|webp|gif|avif)(?:[?#@]|$)',
        caseSensitive: false,
      ).hasMatch(candidate)) {
        return candidate.startsWith('//') ? 'https:$candidate' : candidate;
      }
    }
    return '';
  }

  /// 旧版本的收藏记录只保存了去掉页面标识的地址，重新进入沉浸式详情时
  /// 会丢失右上角退出与沉浸布局。若规则快照中能确认同一条链接的原始标识，
  /// 恢复这些布局标识，同时保留 `@rule` / `@lazyRule` 代码。
  String get restorableUrl => restoreLayoutUrl(url, ruleSnapshot);

  static String restoreLayoutUrl(
    String sourceUrl,
    Map<String, dynamic> ruleSnapshot,
  ) {
    final rawUrl = sourceUrl.trim();
    if (rawUrl.isEmpty ||
        RegExp(
          r'#(?:immersiveTheme|fullTheme|readTheme|gameTheme)#',
        ).hasMatch(rawUrl)) {
      return rawUrl;
    }
    final ruleIndex = rawUrl.indexOf('@rule=');
    final lazyIndex = rawUrl.indexOf('@lazyRule=');
    final markerIndex = switch ((ruleIndex, lazyIndex)) {
      (-1, -1) => -1,
      (-1, _) => lazyIndex,
      (_, -1) => ruleIndex,
      _ => ruleIndex < lazyIndex ? ruleIndex : lazyIndex,
    };
    if (markerIndex < 0) return rawUrl;
    final suffix = rawUrl.substring(markerIndex);
    const layoutTags = <String>{
      '#immersiveTheme#',
      '#fullTheme#',
      '#readTheme#',
      '#gameTheme#',
      '#autoCache#',
    };
    final contiguousTags = RegExp(r'''((?:#[^#\s"'`<>]+#)+)$''');
    for (final snapshotSource in _snapshotStrings(ruleSnapshot)) {
      var searchFrom = 0;
      while (true) {
        final matchIndex = snapshotSource.indexOf(suffix, searchFrom);
        if (matchIndex < 0) break;
        final prefixStart = matchIndex > 512 ? matchIndex - 512 : 0;
        final prefix = snapshotSource.substring(prefixStart, matchIndex);
        final tagMatch = contiguousTags.firstMatch(prefix);
        if (tagMatch != null) {
          final tags = RegExp(
            r'#[^#]+#',
          ).allMatches(tagMatch.group(1)!).map((match) => match.group(0)!);
          final layout = tags.where(layoutTags.contains).toList();
          if (layout.isNotEmpty) {
            return '${rawUrl.substring(0, markerIndex)}'
                '${layout.join()}'
                '$suffix';
          }
        }
        searchFrom = matchIndex + suffix.length;
      }
    }
    return rawUrl;
  }

  static Iterable<String> _snapshotStrings(
    Object? value, [
    int depth = 0,
  ]) sync* {
    if (depth > 6) return;
    if (value is String) {
      yield value;
      final trimmed = value.trim();
      if ((trimmed.startsWith('[') && trimmed.endsWith(']')) ||
          (trimmed.startsWith('{') && trimmed.endsWith('}'))) {
        try {
          yield* _snapshotStrings(jsonDecode(trimmed), depth + 1);
        } on FormatException {
          // 规则脚本可能同样以 { 开头，但不是 JSON。
        }
      }
      return;
    }
    if (value is Map) {
      for (final entry in value.values) {
        yield* _snapshotStrings(entry, depth + 1);
      }
      return;
    }
    if (value is List) {
      for (final entry in value) {
        yield* _snapshotStrings(entry, depth + 1);
      }
    }
  }

  /// 同一个规则内去重；避免相同 URL 在不同小程序之间互相覆盖。
  String get identity {
    final normalizedUrl = url.trim();
    final suffix = kind == HikerContentRecordKind.detailList
        ? '\u001f${title.trim()}'
        : '';
    return '$ruleTitle\u001f${kind.name}\u001f$normalizedUrl$suffix';
  }

  /// Hive 字符串键最长 255，使用固定长度摘要保存长 URL 和 @rule 代码。
  String get storageKey => md5.convert(utf8.encode(identity)).toString();

  HikerContentRecord copyWith({
    String? ruleTitle,
    String? ruleGroup,
    String? ruleBaseUrl,
    Map<String, dynamic>? ruleSnapshot,
    HikerContentRecordKind? kind,
    String? url,
    String? title,
    String? picUrl,
    String? group,
    Map<String, dynamic>? params,
    String? videoUrl,
    Map<String, dynamic>? extraData,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastViewedAt,
  }) {
    return HikerContentRecord(
      ruleTitle: ruleTitle ?? this.ruleTitle,
      ruleGroup: ruleGroup ?? this.ruleGroup,
      ruleBaseUrl: ruleBaseUrl ?? this.ruleBaseUrl,
      ruleSnapshot: ruleSnapshot ?? this.ruleSnapshot,
      kind: kind ?? this.kind,
      url: url ?? this.url,
      title: title ?? this.title,
      picUrl: picUrl ?? this.picUrl,
      group: group ?? this.group,
      params: params ?? this.params,
      videoUrl: videoUrl ?? this.videoUrl,
      extraData: extraData ?? this.extraData,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastViewedAt: lastViewedAt ?? this.lastViewedAt,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'ruleTitle': ruleTitle,
    'ruleGroup': ruleGroup,
    'ruleBaseUrl': ruleBaseUrl,
    'ruleSnapshot': ruleSnapshot,
    'kind': kind.name,
    'url': url,
    'title': title,
    'picUrl': picUrl,
    'group': group,
    'params': params,
    'videoUrl': videoUrl,
    'extraData': extraData,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'lastViewedAt': lastViewedAt?.millisecondsSinceEpoch,
  };

  /// 兼容海阔默认主页 `fetch("hiker://collection")` 使用的字段。
  Map<String, dynamic> toHikerJson() => <String, dynamic>{
    'CUrl': url,
    'MTitle': title,
    'MITitle': kind.hikerType,
    'picUrl': picUrl,
    'group': group,
    'time': updatedAt.millisecondsSinceEpoch,
    'params': jsonEncode(params),
    'ruleTitle': ruleTitle,
    'ruleBaseUrl': ruleBaseUrl,
    'videoUrl': videoUrl,
  };

  static HikerContentRecord? tryParse(Object? value) {
    if (value is! Map) return null;
    final map = value.map((key, value) => MapEntry(key.toString(), value));
    final ruleTitle = map['ruleTitle']?.toString().trim() ?? '';
    final url = map['url']?.toString().trim() ?? '';
    if (ruleTitle.isEmpty || url.isEmpty) return null;
    final now = DateTime.now();
    return HikerContentRecord(
      ruleTitle: ruleTitle,
      ruleGroup: map['ruleGroup']?.toString() ?? '',
      ruleBaseUrl: map['ruleBaseUrl']?.toString() ?? '',
      ruleSnapshot: _map(map['ruleSnapshot']),
      kind: HikerContentRecordKind.fromValue(map['kind']),
      url: url,
      title: map['title']?.toString() ?? '',
      picUrl: map['picUrl']?.toString() ?? '',
      group: map['group']?.toString() ?? '',
      params: _map(map['params']),
      videoUrl: map['videoUrl']?.toString() ?? '',
      extraData: _map(map['extraData']),
      createdAt: _date(map['createdAt'], now),
      updatedAt: _date(map['updatedAt'], now),
      lastViewedAt: _dateOrNull(map['lastViewedAt']),
    );
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map) return const <String, dynamic>{};
    return value.map((key, value) => MapEntry(key.toString(), value));
  }

  static DateTime _date(Object? value, DateTime fallback) {
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return DateTime.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static DateTime? _dateOrNull(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return DateTime.tryParse(value.toString());
  }
}
