import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/models/web_source_meta.dart';

enum WebTabRuntimeKind {
  legacyHtml,
  legacyWebJson,
  remoteUrl,
  webHome,
}

enum WebHomeChromeMode {
  normal,
  edge,
  immersive;

  static WebHomeChromeMode parse(String? value) {
    switch (value) {
      case 'edge':
        return WebHomeChromeMode.edge;
      case 'immersive':
        return WebHomeChromeMode.immersive;
      default:
        return WebHomeChromeMode.normal;
    }
  }
}

bool shouldShowWebTabTopBar({required bool fullscreen}) {
  return !fullscreen;
}

class WebHomeSite {
  final String key;
  final String name;
  final String homePage;
  final Map<String, dynamic> header;
  final WebHomeChromeMode chromeMode;
  final List<dynamic> extensions;
  final WebTabRuntimeKind runtimeKind;
  final String? legacyCompanionPath;
  final Map<String, dynamic> raw;

  const WebHomeSite({
    required this.key,
    required this.name,
    required this.homePage,
    required this.header,
    required this.chromeMode,
    required this.extensions,
    required this.runtimeKind,
    required this.raw,
    this.legacyCompanionPath,
  });

  static Future<WebHomeSite?> fromItem(ManualSourceItem item) async {
    var raw = Map<String, dynamic>.from(item.runtimeSite ?? const {});
    final aliases = [
      raw['homePage'],
      raw['home_page'],
      raw['webHome'],
      raw['web_home'],
      raw['api'],
    ];
    var homePage = aliases
        .map((e) => e?.toString().trim() ?? '')
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    final path = item.path;
    final lower = path.toLowerCase();
    var kind = WebTabRuntimeKind.remoteUrl;
    String? companion;

    if (lower.endsWith('.html')) {
      kind = WebTabRuntimeKind.legacyHtml;
      homePage = Uri.file(path).toString();
      companion = _replaceExtension(path, '.js');
    } else if (lower.endsWith('.web.json')) {
      kind = WebTabRuntimeKind.legacyWebJson;
      try {
        final meta = WebSourceMeta.parse(await File(path).readAsString());
        if (meta != null) {
          raw = {...meta.raw, ...raw};
          homePage = meta.homePage;
        } else {
          homePage = '';
        }
      } catch (_) {
        homePage = '';
      }
      if (homePage.isEmpty) return null;
      companion = _replaceExtension(path, '.js');
    } else if (item.online) {
      kind = WebTabRuntimeKind.webHome;
    } else {
      kind = WebTabRuntimeKind.remoteUrl;
    }

    if (homePage.isNotEmpty) {
      if (kind == WebTabRuntimeKind.remoteUrl ||
          kind == WebTabRuntimeKind.webHome) {
        kind = WebTabRuntimeKind.webHome;
      }
    } else {
      homePage = path;
    }
    homePage = normalizeWebHomeUrl(homePage);
    if (homePage.isEmpty) return null;
    final uri = Uri.tryParse(homePage);
    if (uri == null ||
        (uri.scheme != 'http' &&
            uri.scheme != 'https' &&
            uri.scheme != 'file')) {
      return null;
    }
    if ((uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isEmpty) {
      return null;
    }

    final chromeRaw = raw['webHomeChrome'];
    final chromeValue = chromeRaw is Map
        ? chromeRaw['mode']?.toString()
        : chromeRaw?.toString();
    final chrome = WebHomeChromeMode.parse(
      chromeValue ?? raw['chromeMode']?.toString(),
    );
    final extensions = raw['extensions'];
    final headerRaw = raw['header'] ?? raw['headers'];
    final configuredKey = raw['key']?.toString().trim() ?? '';
    final sourceKey = configuredKey.isNotEmpty
        ? configuredKey
        : item.webHomeKey;

    return WebHomeSite(
      key: sourceKey,
      name: item.displayName,
      homePage: homePage,
      chromeMode: chrome,
      extensions: extensions is List
          ? extensions
          : (extensions == null ? const [] : [extensions]),
      header: headerRaw is Map
          ? Map<String, dynamic>.from(headerRaw)
          : const {},
      runtimeKind: kind,
      legacyCompanionPath: companion,
      raw: {
        ...raw,
        'key': sourceKey,
        'name': item.displayName,
        'homePage': homePage,
        'type': raw['type'] ?? 3,
        'api': raw['api'] ?? 'csp_Builtin',
      },
    );
  }

  String get serialized => jsonEncode(raw);

  static String normalizeWebHomeUrl(String value) {
    var result = value.trim();
    while (result.toLowerCase().startsWith('web://')) {
      result = result.substring('web://'.length).trim();
    }
    if (result.isNotEmpty && !result.contains('://')) {
      result = 'https://$result';
    }
    return result;
  }

  static String? _replaceExtension(String path, String extension) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.web.json')) {
      return '${path.substring(0, path.length - '.web.json'.length)}$extension';
    }
    if (lower.endsWith('.html')) {
      return '${path.substring(0, path.length - '.html'.length)}$extension';
    }
    final name = p.basename(path);
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return null;
    return '${path.substring(0, path.length - (name.length - dot))}$extension';
  }
}
