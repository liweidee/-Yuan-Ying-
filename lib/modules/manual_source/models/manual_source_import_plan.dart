import 'dart:convert';

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';

enum ManualImportConflictMode {
  merge,
  skip,
}

class ManualSourceImportCandidate {
  final int index;
  final ManualSourceType type;
  final String key;
  final String name;
  final String entryUri;
  final String ext;
  final int searchable;
  final int filterable;
  final int quickSearch;
  final bool disabled;
  final Map<String, dynamic> site;
  final String? existingId;

  const ManualSourceImportCandidate({
    required this.index,
    required this.type,
    required this.key,
    required this.name,
    required this.entryUri,
    required this.ext,
    required this.searchable,
    required this.filterable,
    required this.quickSearch,
    required this.disabled,
    required this.site,
    this.existingId,
  });

  bool get hasExisting => existingId != null;
}

class ManualSourceImportIssue {
  final int index;
  final String name;
  final String reason;

  const ManualSourceImportIssue({
    required this.index,
    required this.name,
    required this.reason,
  });
}

class ManualSourceImportPlan {
  final List<ManualSourceImportCandidate> candidates;
  final List<ManualSourceImportIssue> issues;
  final List<Map<String, dynamic>> globalExtensions;
  final int total;

  const ManualSourceImportPlan({
    required this.candidates,
    required this.issues,
    this.globalExtensions = const [],
    required this.total,
  });

  int get newCount => candidates.where((e) => e.existingId == null).length;
  int get existingCount => candidates.where((e) => e.existingId != null).length;
}

class ManualSourceImportCommitResult {
  final int added;
  final int updated;
  final int skipped;

  const ManualSourceImportCommitResult({
    required this.added,
    required this.updated,
    required this.skipped,
  });

  int get affected => added + updated;
}

abstract final class ManualSourceImportParser {
  static const int maxSourceCount = 10000;

  static ManualSourceImportPlan prepare(
    String content,
    List<ManualSourceItem> existingItems,
  ) {
    final decoded = jsonDecode(content);
    final List<dynamic> rawSites;
    final globalExtensions = <Map<String, dynamic>>[];
    if (decoded is Map) {
      final sites = decoded['sites'];
      if (sites is! List) {
        throw const FormatException('配置缺少 sites 数组');
      }
      rawSites = sites;
      final rawGlobal = decoded['webHomeExtensions'];
      if (rawGlobal is List) {
        globalExtensions.addAll(
          rawGlobal.whereType<Map>().map(Map<String, dynamic>.from),
        );
      }
    } else if (decoded is List) {
      rawSites = decoded;
    } else {
      throw const FormatException('配置必须是对象或数组');
    }

    if (rawSites.length > maxSourceCount) {
      throw const FormatException('源数量超过上限 $maxSourceCount');
    }

    final existingByKey = <String, ManualSourceItem>{
      for (final item in existingItems)
        if (item.sourceKey != null && item.sourceKey!.isNotEmpty)
          item.sourceKey!: item,
    };
    final seenKeys = <String>{};
    final candidates = <ManualSourceImportCandidate>[];
    final issues = <ManualSourceImportIssue>[];

    for (int i = 0; i < rawSites.length; i++) {
      final raw = rawSites[i];
      if (raw is! Map) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: '第 ${i + 1} 项',
            reason: '不是对象',
          ),
        );
        continue;
      }
      final site = Map<String, dynamic>.from(raw);
      final sourceType = (site['sourceType'] ?? site['_sourceType'] ?? '')
          .toString()
          .trim();
      final name = site['name']?.toString().trim() ?? '';
      String key = site['key']?.toString().trim() ?? '';
      final originalKey = key;
      final api = site['api']?.toString().trim() ?? '';
      final ext = site['ext']?.toString().trim() ?? '';
      var homePage =
          [
                site['homePage'],
                site['home_page'],
                site['webHome'],
                site['web_home'],
              ]
              .map((e) => e?.toString().trim() ?? '')
              .firstWhere(
                (e) => e.isNotEmpty,
                orElse: () => '',
              );
      while (homePage.toLowerCase().startsWith('web://')) {
        homePage = homePage.substring('web://'.length).trim();
      }
      if (homePage.isNotEmpty && !homePage.contains('://')) {
        homePage = 'https://$homePage';
      }

      if (name.isEmpty) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: key.isEmpty ? '第 ${i + 1} 项' : key,
            reason: '缺少名称',
          ),
        );
        continue;
      }
      if (sourceType.toLowerCase().endsWith('-local')) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: name,
            reason: '本地文件源需通过“文件导入”恢复',
          ),
        );
        continue;
      }
      final explicitKind = site['manualKind']?.toString() ?? '';
      ManualSourceType? explicitType;
      for (final candidateType in ManualSourceType.values) {
        if (candidateType.name == explicitKind) {
          explicitType = candidateType;
          break;
        }
      }
      final lowerApi = api.toLowerCase();
      final type =
          explicitType ??
          ((homePage.isNotEmpty &&
                  (sourceType.toLowerCase() == 'web' ||
                      lowerApi == 'csp_builtin' ||
                      (sourceType.isEmpty && api.isEmpty)))
              ? ManualSourceType.html
              : _inferType(sourceType, key, api, ext));
      if (type == null) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: name,
            reason: '无法识别源类型 ${sourceType.isEmpty ? "(空)" : sourceType}',
          ),
        );
        continue;
      }
      final entryUri = type == ManualSourceType.html && homePage.isNotEmpty
          ? homePage
          : _entryUri(type, api, ext);
      final localReference = switch (type) {
        ManualSourceType.dr2 ||
        ManualSourceType.dr3 ||
        ManualSourceType.xbpq ||
        ManualSourceType.xyq => entryUri,
        _ => api,
      };
      if (_isLocalPath(localReference)) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: name,
            reason: '本地路径不可跨设备导入',
          ),
        );
        continue;
      }
      if (!_isOnlineEntry(type, api, ext, entryUri)) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: name,
            reason: entryUri.isEmpty ? '缺少在线接口地址' : '不是可用的在线地址',
          ),
        );
        continue;
      }

      if (key.isEmpty) {
        key = _generateImportKey(type, name);
      }
      if (type == ManualSourceType.js && !key.startsWith('catvod_')) {
        key = 'catvod_$key';
      }
      if (!seenKeys.add(key)) {
        issues.add(
          ManualSourceImportIssue(
            index: i,
            name: name,
            reason: '导入文件内 key 重复: $key',
          ),
        );
        continue;
      }

      final runtimeSite = <String, dynamic>{
        ...site,
        'key': key,
        'name': name,
        'type': _runtimeType(type),
        'lang': _runtimeLang(type),
      };
      if (originalKey.isNotEmpty && originalKey != key) {
        runtimeSite['originalKey'] = originalKey;
      }
      if (type == ManualSourceType.html) {
        runtimeSite['api'] = _normalizeWebAddress(
          homePage.isNotEmpty ? homePage : api,
        );
        runtimeSite['homePage'] = homePage.isNotEmpty
            ? homePage
            : _normalizeWebAddress(entryUri).substring('web://'.length);
      }
      var normalizedExt = ext;
      switch (type) {
        case ManualSourceType.dr2:
          runtimeSite['api'] = 'assets://js/lib/drpy2/drpy2.min.js';
          normalizedExt = entryUri;
          runtimeSite['ext'] = entryUri;
          break;
        case ManualSourceType.dr3:
          runtimeSite['api'] = 'assets://js/lib/drpy3/drpy3-qjs.bundle.js';
          normalizedExt = entryUri;
          runtimeSite['ext'] = entryUri;
          break;
        case ManualSourceType.xbpq:
          if (!api.toLowerCase().startsWith('csp_')) {
            runtimeSite['api'] = 'csp_XBPQ';
          }
          normalizedExt = entryUri;
          runtimeSite['ext'] = entryUri;
          break;
        case ManualSourceType.xyq:
          if (!api.toLowerCase().startsWith('csp_')) {
            runtimeSite['api'] = 'csp_XYQHiker';
          }
          normalizedExt = entryUri;
          runtimeSite['ext'] = entryUri;
          break;
        case ManualSourceType.py:
        case ManualSourceType.js:
        case ManualSourceType.html:
        case ManualSourceType.t4:
          break;
      }
      candidates.add(
        ManualSourceImportCandidate(
          index: i,
          type: type,
          key: key,
          name: name,
          entryUri: type == ManualSourceType.html
              ? _normalizeWebAddress(entryUri)
              : entryUri,
          ext: normalizedExt,
          searchable: _flag(site['searchable']),
          filterable: _flag(site['filterable']),
          quickSearch: _flag(site['quickSearch']),
          disabled: site['disabled'] == true,
          site: runtimeSite,
          existingId: existingByKey[key]?.id,
        ),
      );
    }

    return ManualSourceImportPlan(
      candidates: candidates,
      issues: issues,
      globalExtensions: globalExtensions,
      total: rawSites.length,
    );
  }

  static ManualSourceType? _inferType(
    String sourceType,
    String key,
    String api,
    String ext,
  ) {
    final st = sourceType.toLowerCase();
    if (st == 't4') return ManualSourceType.t4;
    if (st == 'py-online') return ManualSourceType.py;
    if (st == 'web') return ManualSourceType.html;
    if (st == 'jar-online') {
      if (api.toLowerCase() == 'csp_xyqhiker' ||
          key.toLowerCase().startsWith('xyq')) {
        return ManualSourceType.xyq;
      }
      return ManualSourceType.xbpq;
    }
    if (st == 'qjs-online') {
      final combined = '${api.toLowerCase()} ${ext.toLowerCase()}';
      if (combined.contains('drpy2')) return ManualSourceType.dr2;
      if (combined.contains('drpy3') || key.toLowerCase().startsWith('drpy3')) {
        return ManualSourceType.dr3;
      }
      return ManualSourceType.js;
    }

    final lowerApi = api.toLowerCase();
    if (lowerApi.contains('drpy2')) return ManualSourceType.dr2;
    if (lowerApi.contains('drpy3') || key.toLowerCase().startsWith('drpy3')) {
      return ManualSourceType.dr3;
    }
    if (lowerApi.startsWith('web://')) return ManualSourceType.html;
    if (lowerApi.startsWith('http://') || lowerApi.startsWith('https://')) {
      if (key.startsWith('catvod_') || lowerApi.endsWith('.js')) {
        return ManualSourceType.js;
      }
      if (lowerApi.endsWith('.py') || lowerApi.contains('.py?')) {
        return ManualSourceType.py;
      }
      if (lowerApi == 'csp_xbpq') return ManualSourceType.xbpq;
      if (lowerApi == 'csp_xyqhiker') return ManualSourceType.xyq;
      if (!lowerApi.contains('/api/')) return ManualSourceType.js;
    }
    if (lowerApi == 'csp_xbpq') return ManualSourceType.xbpq;
    if (lowerApi == 'csp_xyqhiker') return ManualSourceType.xyq;
    if (lowerApi.startsWith('http')) return ManualSourceType.t4;
    return null;
  }

  static String _entryUri(
    ManualSourceType type,
    String api,
    String ext,
  ) {
    if (type == ManualSourceType.dr2 ||
        type == ManualSourceType.dr3 ||
        type == ManualSourceType.xbpq ||
        type == ManualSourceType.xyq) {
      if (ext.isNotEmpty) return ext;
      final lowerApi = api.toLowerCase();
      if (type == ManualSourceType.dr2 && lowerApi.contains('drpy2.min.js')) {
        return '';
      }
      if (type == ManualSourceType.dr3 &&
          (lowerApi.contains('drpy3.min.js') ||
              lowerApi.contains('drpy3-qjs'))) {
        return '';
      }
      return api;
    }
    return api;
  }

  static bool _isOnlineEntry(
    ManualSourceType type,
    String api,
    String ext,
    String entryUri,
  ) {
    if (type == ManualSourceType.html) {
      final value = _normalizeWebAddress(entryUri);
      return _isHttpUrl(value.substring('web://'.length));
    }
    if (type == ManualSourceType.xbpq ||
        type == ManualSourceType.xyq ||
        type == ManualSourceType.dr2 ||
        type == ManualSourceType.dr3) {
      return _isHttpUrl(entryUri);
    }
    return _isHttpUrl(api);
  }

  static bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static bool _isLocalPath(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('file://') ||
        lower.startsWith('assets://') ||
        lower.startsWith('drpy2://') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value);
  }

  static String _normalizeWebAddress(String value) {
    var target = value.trim();
    while (target.toLowerCase().startsWith('web://')) {
      target = target.substring('web://'.length).trim();
    }
    if (target.isNotEmpty && !target.contains('://')) {
      target = 'https://$target';
    }
    return 'web://$target';
  }

  static String _generateImportKey(ManualSourceType type, String name) {
    final base = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^a-z0-9_\u4e00-\u9fff-]'), '');
    final prefix = switch (type) {
      ManualSourceType.js => 'catvod',
      ManualSourceType.py => 'hipy',
      ManualSourceType.t4 => 'manual_t4',
      ManualSourceType.html => 'manual_web',
      _ => 'manual_${type.name}',
    };
    return '${prefix}_${base.isEmpty ? 'source' : base}';
  }

  static int _flag(dynamic value) {
    if (value == true || value == 1 || value == '1') return 1;
    return 0;
  }

  static int _runtimeType(ManualSourceType type) {
    return type == ManualSourceType.t4 || type == ManualSourceType.html ? 4 : 3;
  }

  static String _runtimeLang(ManualSourceType type) {
    return switch (type) {
      ManualSourceType.t4 => 't4',
      ManualSourceType.py => 'hipy',
      ManualSourceType.dr2 => 'dr2',
      ManualSourceType.dr3 => 'dr3',
      ManualSourceType.js => 'js',
      ManualSourceType.xbpq => 'xbpq',
      ManualSourceType.xyq => 'xyq',
      ManualSourceType.html => 'html',
    };
  }
}
