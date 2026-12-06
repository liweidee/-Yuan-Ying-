import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/modules/web_tab/models/webhome_runtime_entry.dart';
import 'package:yuanying/modules/web_tab/models/webhome_site.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';

class WebHomeExtensionRegistry {
  static Future<WebHomeRuntimeEntry> prepare(WebHomeSite site) async {
    await WebHomeStore.ensureOpen();
    if (!WebHomeStore.enabled) {
      return WebHomeRuntimeEntry(
        site: site,
        loadUrl: site.homePage,
        startCode: '',
        endCode: '',
        idleCode: '',
        extensions: const [],
      );
    }
    final rawGlobal = WebHomeStore.globalExtensions;
    final rawUser = WebHomeStore.userSources;
    final allByLayer = <WebHomeExtensionSpec>[];

    for (final entry in rawGlobal) {
      allByLayer.addAll(
        await _safeExpandSource(
          entry,
          layer: WebHomeExtensionLayer.global,
          defaultEnabled: false,
          sourceBase: null,
        ),
      );
    }
    allByLayer.addAll(
      await _safeExpandSource(
        site.extensions,
        layer: WebHomeExtensionLayer.site,
        defaultEnabled: true,
        sourceBase: site.homePage,
      ),
    );
    for (final entry in rawUser) {
      allByLayer.addAll(
        await _safeExpandSource(
          entry,
          layer: WebHomeExtensionLayer.user,
          defaultEnabled: true,
          sourceBase: null,
        ),
      );
    }

    final byId = <String, WebHomeExtensionSpec>{};
    for (final spec in allByLayer) {
      byId[spec.id] = spec;
    }
    final deduped = byId.values.toList()
      ..sort((a, b) {
        final layer = a.layer.index.compareTo(b.layer.index);
        return layer != 0 ? layer : a.order.compareTo(b.order);
      });

    final states = <String, WebHomePreparedExtension>{};
    for (final spec in deduped) {
      final invalidRegex = spec.invalidRegexPatterns;
      if (invalidRegex.isNotEmpty) {
        states[spec.id] = WebHomePreparedExtension(
          spec: spec,
          state: WebHomeExtensionState.skipped,
          reason: 'cspKeyRegex 无效：${invalidRegex.join(', ')}',
        );
      } else if (!spec.matches(site.key)) {
        states[spec.id] = WebHomePreparedExtension(
          spec: spec,
          state: WebHomeExtensionState.unmatched,
        );
      } else if (!WebHomeStore.extensionEnabled(
        spec.id,
        defaultValue: spec.defaultEnabled,
      )) {
        states[spec.id] = WebHomePreparedExtension(
          spec: spec,
          state: WebHomeExtensionState.disabled,
        );
      } else {
        states[spec.id] = WebHomePreparedExtension(
          spec: spec,
          state: WebHomeExtensionState.matched,
        );
      }
    }

    final readyIds = <String>[];
    final visiting = <String>{};
    final visited = <String>{};
    bool skip(WebHomeExtensionSpec spec, String reason) {
      states[spec.id] = WebHomePreparedExtension(
        spec: spec,
        state: WebHomeExtensionState.skipped,
        reason: reason,
      );
      return false;
    }

    bool visit(WebHomeExtensionSpec spec) {
      if (visited.contains(spec.id)) {
        final state = states[spec.id]!;
        return state.state != WebHomeExtensionState.skipped;
      }
      if (!visiting.add(spec.id)) {
        states[spec.id] = WebHomePreparedExtension(
          spec: spec,
          state: WebHomeExtensionState.skipped,
          reason: '扩展依赖存在循环',
        );
        return false;
      }
      try {
        final current = states[spec.id]!;
        if (current.state != WebHomeExtensionState.matched) {
          visited.add(spec.id);
          return false;
        }
        for (final dependency in spec.depends) {
          final parsed = _Dependency.parse(dependency);
          final dependencySpec = byId[parsed.id];
          if (dependencySpec == null) {
            return skip(spec, '缺少依赖 ${parsed.id}');
          }
          final dependencyState = states[dependencySpec.id]!;
          if (dependencyState.state == WebHomeExtensionState.unmatched ||
              dependencyState.state == WebHomeExtensionState.disabled) {
            return skip(spec, '依赖 ${parsed.id} 未启用或未匹配');
          }
          if (!parsed.matches(dependencySpec.version)) {
            return skip(spec, '依赖 ${parsed.id} 版本不满足');
          }
          if (dependencySpec.runAt.order > spec.runAt.order) {
            return skip(spec, '依赖 ${parsed.id} 的注入时机更晚');
          }
          if (!visit(dependencySpec)) {
            return skip(spec, '依赖 ${parsed.id} 不可用');
          }
        }
        visited.add(spec.id);
        if (!readyIds.contains(spec.id)) readyIds.add(spec.id);
        return true;
      } finally {
        visiting.remove(spec.id);
      }
    }

    for (final spec in deduped) {
      if (states[spec.id]?.state == WebHomeExtensionState.matched) {
        visit(spec);
      }
    }

    final readySpecs = readyIds.map((id) => byId[id]!).toList();

    final prepared = <WebHomePreparedExtension>[];
    for (final spec in readySpecs) {
      try {
        prepared.add(
          states[spec.id]!.copyWith(
            entryCode: await _buildWrappedCode(spec, site),
            state: WebHomeExtensionState.ready,
          ),
        );
      } catch (e) {
        prepared.add(
          states[spec.id]!.copyWith(
            state: WebHomeExtensionState.skipped,
            reason: '扩展资源加载失败：$e',
          ),
        );
      }
    }
    final preparedIds = prepared.map((e) => e.spec.id).toSet();
    final allStates = [
      ...prepared,
      ...states.values.where((e) => !preparedIds.contains(e.spec.id)),
    ];
    final start = prepared
        .where((e) => e.spec.runAt == WebHomeRunAt.documentStart)
        .map((e) => e.entryCode)
        .join('\n');
    final end = prepared
        .where((e) => e.spec.runAt == WebHomeRunAt.documentEnd)
        .map((e) => e.entryCode)
        .join('\n');
    final idle = prepared
        .where((e) => e.spec.runAt == WebHomeRunAt.documentIdle)
        .map((e) => e.entryCode)
        .join('\n');

    return WebHomeRuntimeEntry(
      site: site,
      loadUrl: site.homePage,
      startCode: start,
      endCode: end,
      idleCode: idle,
      extensions: allStates,
    );
  }

  static Future<List<WebHomeExtensionSpec>> _safeExpandSource(
    dynamic raw, {
    required WebHomeExtensionLayer layer,
    required bool defaultEnabled,
    String? sourceBase,
  }) async {
    try {
      return await _expandSource(
        raw,
        layer: layer,
        defaultEnabled: defaultEnabled,
        sourceBase: sourceBase,
      );
    } catch (error) {
      await _logSourceError(layer, error);
      return const [];
    }
  }

  static Future<List<WebHomeExtensionSpec>> _expandSource(
    dynamic raw, {
    required WebHomeExtensionLayer layer,
    required bool defaultEnabled,
    String? sourceBase,
    int depth = 0,
  }) async {
    if (depth > 5) return const [];
    if (raw == null) return const [];
    final items = raw is List ? raw : [raw];
    final result = <WebHomeExtensionSpec>[];
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      try {
        result.addAll(
          await _expandSourceItem(
            item,
            layer: layer,
            defaultEnabled: defaultEnabled,
            sourceBase: sourceBase,
            depth: depth,
            order: i,
          ),
        );
      } catch (error) {
        await _logSourceError(layer, error);
      }
    }
    return result;
  }

  static Future<List<WebHomeExtensionSpec>> _expandSourceItem(
    dynamic item, {
    required WebHomeExtensionLayer layer,
    required bool defaultEnabled,
    String? sourceBase,
    required int depth,
    required int order,
  }) async {
    var effectiveBase = sourceBase;
    if (item is Map) {
      final map = Map<String, dynamic>.from(item);
      final itemBase = map['sourceBase']?.toString().trim().isNotEmpty == true
          ? map['sourceBase'].toString().trim()
          : sourceBase;
      effectiveBase = itemBase;
      final hasContent =
          map['js'] != null || map['code'] != null || map['extensions'] != null;
      final pointer =
          map['manifestUrl'] ??
          map['manifest'] ??
          map['sourceUrl'] ??
          map['url'];
      if (!hasContent && pointer != null) {
        final resolved = _resolveUri(pointer.toString(), itemBase);
        final content = await _loadText(resolved);
        final decoded = _decodeManifest(content);
        if (decoded != null) {
          final expanded = await _expandSource(
            decoded,
            layer: layer,
            defaultEnabled: _enabledValue(map, fallback: defaultEnabled),
            sourceBase: resolved,
            depth: depth + 1,
          );
          return _applyOverrides(expanded, map, sourceBase: resolved);
        }
        final parsed = WebHomeExtensionParser.fromMap(
          {
            ...map,
            'js': [resolved],
          },
          layer: layer,
          defaultEnabled: defaultEnabled,
          order: order,
          sourceBase: resolved,
        );
        return [?parsed];
      }
    } else if (item is String) {
      final resolved = _resolveUri(item, sourceBase);
      if (!_looksLikeScript(resolved)) {
        final content = await _loadText(resolved);
        final decoded = _decodeManifest(content);
        if (decoded != null) {
          return _expandSource(
            decoded,
            layer: layer,
            defaultEnabled: defaultEnabled,
            sourceBase: resolved,
            depth: depth + 1,
          );
        }
      }
    }
    final parsed = WebHomeExtensionParser.parseMany(
      item,
      layer: layer,
      defaultEnabled: defaultEnabled,
      sourceBase: effectiveBase,
      orderBase: (depth * 1000) + order,
    );
    if (item is Map && item['extensions'] != null) {
      final map = Map<String, dynamic>.from(item);
      return _applyOverrides(parsed, map, sourceBase: effectiveBase);
    }
    return parsed;
  }

  static dynamic _decodeManifest(String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is Map || decoded is List) return decoded;
    } on FormatException {
      return null;
    }
    return null;
  }

  static Future<void> _logSourceError(
    WebHomeExtensionLayer layer,
    Object error,
  ) async {
    try {
      await WebHomeStore.appendExtensionLog({
        'source': layer.name,
        'message': '扩展源加载失败',
        'error': error.toString(),
      });
    } catch (_) {}
  }

  static Future<String> _buildWrappedCode(
    WebHomeExtensionSpec spec,
    WebHomeSite site,
  ) async {
    final chunks = <String>[if (spec.code.trim().isNotEmpty) spec.code];
    for (final js in spec.js) {
      chunks.add(await _loadText(_resolveUri(js, spec.sourceBase)));
    }
    final body = chunks.join('\n;\n');
    if (body.trim().isEmpty) throw const FormatException('扩展内容为空');
    final meta = jsonEncode({
      'id': spec.id,
      'name': spec.name,
      'siteKey': site.key,
      'source': spec.layer.name,
      'runAt': spec.runAt.wireName,
    });
    final prefix = jsonEncode('webhome_ext_${spec.id}');
    final sourceId = spec.id.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    return '''
(function(){
  if (window.top !== window) return;
  var __fmExt = $meta;
  var __prefix = $prefix;
  var __gmStyles = {};
  window.__fmExt = true;
  function GM_log(){
    var args = [].slice.call(arguments);
    try { console.log.apply(console, ['[fm-ext]', __fmExt.id].concat(args)); } catch(e) {}
    try {
      var logged = window.fm.ext.log(String(args[0] == null ? '' : args[0]), {
        extension: __fmExt,
        args: args.slice(1)
      });
      if (logged && logged.catch) logged.catch(function(){});
    } catch(e) {}
  }
  function GM_addStyle(css){
    var key = String(css || '');
    if (__gmStyles[key]) return __gmStyles[key];
    var s = document.createElement('style');
    s.textContent = key;
    var root = document.head || document.documentElement;
    if (root) {
      root.appendChild(s);
    } else {
      document.addEventListener('DOMContentLoaded', function(){
        (document.head || document.documentElement).appendChild(s);
      }, { once: true });
    }
    __gmStyles[key] = s;
    return s;
  }
  function GM_getValue(k, d){
    return window.fm.cache.get(String(k), __prefix).then(function(v){ return v == null || v === '' ? d : v; });
  }
  function GM_setValue(k, v){ return window.fm.cache.set(String(k), String(v), __prefix); }
  function GM_deleteValue(k){ return window.fm.cache.del(String(k), __prefix); }
  function GM_xmlhttpRequest(details){
    var d = details || {};
    window.fm.req(d.url, d).then(function(r){ if (d.onload) d.onload(r); }).catch(function(e){ if (d.onerror) d.onerror(e); });
    return { abort: function(){} };
  }
  window.GM_log = GM_log;
  window.GM_addStyle = GM_addStyle;
  window.GM_getValue = GM_getValue;
  window.GM_setValue = GM_setValue;
  window.GM_deleteValue = GM_deleteValue;
  window.GM_xmlhttpRequest = GM_xmlhttpRequest;
  try {
    $body
    window.dispatchEvent(new CustomEvent('fmextload', { detail: __fmExt }));
  } catch (e) {
    try { console.error('[fm-ext]', __fmExt.id, e && e.stack || e); } catch (_) {}
    try {
      var logged = window.fm.ext.log('扩展执行失败', {
        extension: __fmExt,
        error: String(e && e.stack || e)
      });
      if (logged && logged.catch) logged.catch(function(){});
    } catch (_) {}
    window.dispatchEvent(new CustomEvent('fmexterror', { detail: { id: __fmExt.id, name: __fmExt.name, siteKey: __fmExt.siteKey, source: __fmExt.source, runAt: __fmExt.runAt, message: String(e && e.message || e) } }));
  }
})();
//# sourceURL=fm-ext-$sourceId.js
''';
  }

  static String _resolveUri(String value, String? base) {
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) return uri.toString();
    final baseUri = base == null ? null : Uri.tryParse(base);
    if (baseUri != null) return baseUri.resolve(value).toString();
    return value;
  }

  static bool _looksLikeScript(String value) {
    final lower = value.toLowerCase();
    return lower.contains('.js') ||
        lower.startsWith('file://') ||
        lower.startsWith('local://');
  }

  static Future<String> _loadText(String reference) async {
    final lower = reference.toLowerCase();
    if (lower.startsWith('file://')) {
      return File(Uri.parse(reference).toFilePath()).readAsString();
    }
    if (lower.startsWith('local://')) {
      final cacheDir = await WebHomeStore.cacheDirectory();
      final name = reference.substring('local://'.length);
      return File(p.join(cacheDir.path, name)).readAsString();
    }
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      if (File(reference).existsSync()) return File(reference).readAsString();
      throw FormatException('不支持的扩展地址：$reference');
    }
    final cacheFile = await _cacheFile(reference);
    try {
      final response = await HttpClientFactory.dio.get<String>(
        reference,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data ?? '';
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsString(body, flush: true);
      return body;
    } catch (_) {
      if (cacheFile.existsSync()) return cacheFile.readAsString();
      rethrow;
    }
  }

  static Future<File> _cacheFile(String url) async {
    final dir = await WebHomeStore.cacheDirectory();
    final key = md5.convert(utf8.encode(url)).toString();
    return File(p.join(dir.path, key));
  }

  static bool _enabledValue(
    Map<String, dynamic> map, {
    required bool fallback,
  }) {
    final disabled = map['disabled'];
    if (disabled is bool) return !disabled;
    if (disabled == 1 || disabled == '1' || disabled == 'true') return false;
    if (disabled == 0 || disabled == '0' || disabled == 'false') return true;
    final value = map['enabled'];
    if (value is bool) return value;
    if (value == 1 || value == '1' || value == 'true') return true;
    if (value == 0 || value == '0' || value == 'false') return false;
    return fallback;
  }

  static List<WebHomeExtensionSpec> _applyOverrides(
    List<WebHomeExtensionSpec> specs,
    Map<String, dynamic> source, {
    required String? sourceBase,
  }) {
    final hasEnabled = source.containsKey('enabled');
    final hasDisabled = source.containsKey('disabled');
    final enabled = _enabledValue(source, fallback: true);
    final rawCsp = source['cspKeyRegex'];
    final rawExclude = source['excludeCspKeyRegex'];
    final rawDepends = source['depends'];
    final rawRunAt = source['runAt'];
    final rawVersion = source['version'];
    if (!hasEnabled &&
        !hasDisabled &&
        rawCsp == null &&
        rawExclude == null &&
        rawDepends == null &&
        rawRunAt == null &&
        rawVersion == null) {
      return specs;
    }
    return specs.map((spec) {
      return spec.copyWith(
        version: rawVersion?.toString(),
        runAt: rawRunAt == null
            ? null
            : WebHomeRunAt.parse(rawRunAt.toString()),
        cspKeyRegex: rawCsp == null ? null : _stringList(rawCsp),
        excludeCspKeyRegex: rawExclude == null ? null : _stringList(rawExclude),
        depends: rawDepends == null ? null : _stringList(rawDepends),
        defaultEnabled: hasEnabled || hasDisabled
            ? enabled
            : spec.defaultEnabled,
        sourceBase: sourceBase ?? spec.sourceBase,
      );
    }).toList();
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
}

class _Dependency {
  final String id;
  final String? operator;
  final String? version;

  const _Dependency(this.id, this.operator, this.version);

  static _Dependency parse(String raw) {
    final match = RegExp(
      r'^([^@]+)@(>=|<=|>|<|=)?(.+)$',
    ).firstMatch(raw.trim());
    if (match == null) return _Dependency(raw.trim(), null, null);
    return _Dependency(
      match.group(1)!,
      match.group(2) ?? '=',
      match.group(3),
    );
  }

  bool matches(String actual) {
    if (version == null) return true;
    final a = _parts(actual);
    final b = _parts(version!);
    final length = a.length > b.length ? a.length : b.length;
    int comparison = 0;
    for (int i = 0; i < length; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      comparison = av.compareTo(bv);
      if (comparison != 0) break;
    }
    return switch (operator) {
      '>' => comparison > 0,
      '>=' => comparison >= 0,
      '<' => comparison < 0,
      '<=' => comparison <= 0,
      _ => comparison == 0,
    };
  }

  static List<int> _parts(String value) {
    return value
        .split(RegExp(r'[.-]'))
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
  }
}
