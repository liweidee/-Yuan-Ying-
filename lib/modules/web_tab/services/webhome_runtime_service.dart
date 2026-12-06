import 'dart:io';

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/modules/web_tab/models/webhome_runtime_entry.dart';
import 'package:yuanying/modules/web_tab/models/webhome_site.dart';
import 'package:yuanying/modules/web_tab/services/webhome_extension_registry.dart';

abstract final class WebHomeRuntimeService {
  static Future<WebHomeRuntimeEntry?> prepare(ManualSourceItem item) async {
    final site = await WebHomeSite.fromItem(item);
    if (site == null || site.homePage.isEmpty) return null;

    final entry = await WebHomeExtensionRegistry.prepare(site);
    final legacyCode = await _loadLegacyCompanion(site);
    if (legacyCode == null || legacyCode.trim().isEmpty) return entry;

    final legacy = WebHomePreparedExtension(
      spec: WebHomeExtensionSpec(
        id: 'legacy:${site.key}',
        name: '${site.name} companion',
        version: '',
        runAt: WebHomeRunAt.documentEnd,
        cspKeyRegex: [RegExp.escape(site.key)],
        excludeCspKeyRegex: const [],
        depends: const [],
        js: const [],
        code: legacyCode,
        updateUrl: null,
        defaultEnabled: true,
        layer: WebHomeExtensionLayer.site,
        order: 999999,
        sourceBase: site.homePage,
      ),
      entryCode: legacyCode,
      state: WebHomeExtensionState.ready,
    );
    return WebHomeRuntimeEntry(
      site: entry.site,
      loadUrl: entry.loadUrl,
      startCode: entry.startCode,
      endCode: '${entry.endCode}\n$legacyCode',
      idleCode: entry.idleCode,
      extensions: [...entry.extensions, legacy],
    );
  }

  static Future<String?> _loadLegacyCompanion(WebHomeSite site) async {
    final path = site.legacyCompanionPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.readAsString();
  }
}
