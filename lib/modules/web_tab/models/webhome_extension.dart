import 'package:crypto/crypto.dart';
import 'dart:convert';

enum WebHomeRunAt {
  documentStart,
  documentEnd,
  documentIdle;

  static WebHomeRunAt parse(String? value) {
    switch (value) {
      case 'document-start':
        return WebHomeRunAt.documentStart;
      case 'document-idle':
        return WebHomeRunAt.documentIdle;
      default:
        return WebHomeRunAt.documentEnd;
    }
  }

  String get wireName => switch (this) {
    WebHomeRunAt.documentStart => 'document-start',
    WebHomeRunAt.documentEnd => 'document-end',
    WebHomeRunAt.documentIdle => 'document-idle',
  };

  int get order => index;
}

enum WebHomeExtensionLayer {
  global,
  site,
  user,
}

enum WebHomeExtensionState {
  unmatched,
  disabled,
  matched,
  skipped,
  ready,
  injected,
}

class WebHomeExtensionSpec {
  final String id;
  final String name;
  final String version;
  final WebHomeRunAt runAt;
  final List<String> cspKeyRegex;
  final List<String> excludeCspKeyRegex;
  final List<String> depends;
  final List<String> js;
  final String code;
  final String? updateUrl;
  final bool defaultEnabled;
  final WebHomeExtensionLayer layer;
  final int order;
  final String? sourceBase;

  const WebHomeExtensionSpec({
    required this.id,
    required this.name,
    required this.version,
    required this.runAt,
    required this.cspKeyRegex,
    required this.excludeCspKeyRegex,
    required this.depends,
    required this.js,
    required this.code,
    required this.updateUrl,
    required this.defaultEnabled,
    required this.layer,
    required this.order,
    required this.sourceBase,
  });

  WebHomeExtensionSpec copyWith({
    String? id,
    String? name,
    String? version,
    WebHomeRunAt? runAt,
    List<String>? cspKeyRegex,
    List<String>? excludeCspKeyRegex,
    List<String>? depends,
    List<String>? js,
    String? code,
    String? updateUrl,
    bool? defaultEnabled,
    WebHomeExtensionLayer? layer,
    int? order,
    String? sourceBase,
  }) {
    return WebHomeExtensionSpec(
      id: id ?? this.id,
      name: name ?? this.name,
      version: version ?? this.version,
      runAt: runAt ?? this.runAt,
      cspKeyRegex: cspKeyRegex ?? this.cspKeyRegex,
      excludeCspKeyRegex: excludeCspKeyRegex ?? this.excludeCspKeyRegex,
      depends: depends ?? this.depends,
      js: js ?? this.js,
      code: code ?? this.code,
      updateUrl: updateUrl ?? this.updateUrl,
      defaultEnabled: defaultEnabled ?? this.defaultEnabled,
      layer: layer ?? this.layer,
      order: order ?? this.order,
      sourceBase: sourceBase ?? this.sourceBase,
    );
  }

  bool get hasCode => code.trim().isNotEmpty || js.isNotEmpty;

  List<String> get invalidRegexPatterns {
    final invalid = <String>[];
    for (final pattern in [...cspKeyRegex, ...excludeCspKeyRegex]) {
      try {
        RegExp(pattern);
      } catch (_) {
        invalid.add(pattern);
      }
    }
    return invalid;
  }

  bool matches(String sourceKey) {
    if (sourceKey.isEmpty) return false;
    for (final pattern in excludeCspKeyRegex) {
      if (_matchesRegex(pattern, sourceKey)) return false;
    }
    if (cspKeyRegex.isEmpty) return layer != WebHomeExtensionLayer.global;
    for (final pattern in cspKeyRegex) {
      if (_matchesRegex(pattern, sourceKey)) return true;
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (version.isNotEmpty) 'version': version,
    'runAt': runAt.wireName,
    if (cspKeyRegex.isNotEmpty) 'cspKeyRegex': cspKeyRegex,
    if (excludeCspKeyRegex.isNotEmpty) 'excludeCspKeyRegex': excludeCspKeyRegex,
    if (depends.isNotEmpty) 'depends': depends,
    if (js.isNotEmpty) 'js': js,
    if (code.isNotEmpty) 'code': code,
    if (updateUrl != null) 'updateUrl': updateUrl,
    'enabled': defaultEnabled,
    'layer': layer.name,
  };

  static bool _matchesRegex(String pattern, String input) {
    try {
      return RegExp(pattern).hasMatch(input);
    } catch (_) {
      return false;
    }
  }
}

class WebHomePreparedExtension {
  final WebHomeExtensionSpec spec;
  final String entryCode;
  final WebHomeExtensionState state;
  final String? reason;

  const WebHomePreparedExtension({
    required this.spec,
    this.entryCode = '',
    this.state = WebHomeExtensionState.ready,
    this.reason,
  });

  WebHomePreparedExtension copyWith({
    String? entryCode,
    WebHomeExtensionState? state,
    String? reason,
  }) {
    return WebHomePreparedExtension(
      spec: spec,
      entryCode: entryCode ?? this.entryCode,
      state: state ?? this.state,
      reason: reason ?? this.reason,
    );
  }
}

class WebHomePatternSelection {
  final Set<String> siteKeys;
  final List<String> customPatterns;

  const WebHomePatternSelection({
    required this.siteKeys,
    required this.customPatterns,
  });
}

WebHomePatternSelection splitWebHomeSitePatterns({
  required dynamic rawPatterns,
  required Iterable<String> siteKeys,
}) {
  final patterns = rawPatterns is List
      ? rawPatterns
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
      : [
          if (rawPatterns?.toString().trim().isNotEmpty == true)
            rawPatterns.toString().trim(),
        ];
  final sitePatternToKey = <String, String>{
    for (final key in siteKeys)
      if (key.trim().isNotEmpty) '^${RegExp.escape(key.trim())}\$': key.trim(),
  };
  final selectedKeys = <String>{};
  final customPatterns = <String>[];
  for (final pattern in patterns) {
    final siteKey = sitePatternToKey[pattern];
    if (siteKey == null) {
      customPatterns.add(pattern);
    } else {
      selectedKeys.add(siteKey);
    }
  }
  return WebHomePatternSelection(
    siteKeys: selectedKeys,
    customPatterns: customPatterns,
  );
}

abstract final class WebHomeExtensionParser {
  static List<WebHomeExtensionSpec> parseMany(
    dynamic raw, {
    required WebHomeExtensionLayer layer,
    required bool defaultEnabled,
    String? sourceBase,
    int orderBase = 0,
  }) {
    final result = <WebHomeExtensionSpec>[];
    if (raw == null) return result;
    final items = raw is List ? raw : [raw];
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is String) {
        final value = item.trim();
        if (value.isEmpty) continue;
        result.add(
          WebHomeExtensionSpec(
            id: 'remote_${_hash(value)}',
            name: _fileName(value),
            version: '',
            runAt: WebHomeRunAt.documentEnd,
            cspKeyRegex: const [],
            excludeCspKeyRegex: const [],
            depends: const [],
            js: [value],
            code: '',
            updateUrl: null,
            defaultEnabled: defaultEnabled,
            layer: layer,
            order: orderBase + i,
            sourceBase: sourceBase,
          ),
        );
      } else if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final scopedBase =
            map['sourceBase']?.toString().trim().isNotEmpty == true
            ? map['sourceBase'].toString().trim()
            : sourceBase;
        final nested = map['extensions'];
        if (nested != null) {
          final containerEnabled = _enabledValue(
            map,
            fallback: defaultEnabled,
          );
          result.addAll(
            parseMany(
              nested,
              layer: layer,
              defaultEnabled: containerEnabled,
              sourceBase: scopedBase,
              orderBase: orderBase + i,
            ),
          );
          continue;
        }
        final parsed = fromMap(
          map,
          layer: layer,
          defaultEnabled: defaultEnabled,
          sourceBase: scopedBase,
          order: orderBase + i,
        );
        if (parsed != null) result.add(parsed);
      }
    }
    return result;
  }

  static WebHomeExtensionSpec? fromMap(
    Map<String, dynamic> map, {
    required WebHomeExtensionLayer layer,
    required bool defaultEnabled,
    required int order,
    String? sourceBase,
  }) {
    final js = _stringList(map['js']);
    final code = map['code']?.toString() ?? '';
    final pointer =
        map['manifestUrl'] ?? map['manifest'] ?? map['sourceUrl'] ?? map['url'];
    if (js.isEmpty && code.trim().isEmpty && pointer == null) return null;
    final base = sourceBase;
    final idRaw = map['id']?.toString().trim() ?? '';
    final fallbackId =
        '${layer.name}_${_hash('${base ?? ''}:$order:${js.join(',')}')}';
    final id = idRaw.isEmpty ? fallbackId : idRaw;
    return WebHomeExtensionSpec(
      id: id,
      name: map['name']?.toString().trim().isNotEmpty == true
          ? map['name'].toString().trim()
          : id,
      version: map['version']?.toString() ?? '',
      runAt: WebHomeRunAt.parse(map['runAt']?.toString()),
      cspKeyRegex: _stringList(map['cspKeyRegex']),
      excludeCspKeyRegex: _stringList(map['excludeCspKeyRegex']),
      depends: _stringList(map['depends']),
      js: pointer != null ? [pointer.toString()] : js,
      code: code,
      updateUrl: map['updateUrl']?.toString(),
      defaultEnabled: _enabledValue(map, fallback: defaultEnabled),
      layer: layer,
      order: order,
      sourceBase: base,
    );
  }

  static List<String> _stringList(dynamic value) {
    if (value == null) return const [];
    if (value is List) {
      return value
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }
    final text = value.toString().trim();
    return text.isEmpty ? const [] : [text];
  }

  static bool _enabledValue(
    Map<String, dynamic> map, {
    required bool fallback,
  }) {
    final disabled = map['disabled'];
    if (disabled is bool) return !disabled;
    if (disabled == 1 || disabled == '1' || disabled == 'true') return false;
    if (disabled == 0 || disabled == '0' || disabled == 'false') return true;
    final enabled = map['enabled'];
    if (enabled is bool) return enabled;
    if (enabled == 1 || enabled == '1' || enabled == 'true') return true;
    if (enabled == 0 || enabled == '0' || enabled == 'false') return false;
    return fallback;
  }

  static String _hash(String value) =>
      md5.convert(utf8.encode(value)).toString();

  static String _fileName(String value) {
    final uri = Uri.tryParse(value);
    final path = uri?.path ?? value;
    final name = path.split('/').where((e) => e.isNotEmpty).lastOrNull;
    return name ?? value;
  }
}

extension _LastOrNull<T> on Iterable<T> {
  T? get lastOrNull {
    if (isEmpty) return null;
    return last;
  }
}
