// lib/modules/setting/services/site_config_service.dart

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/setting/controllers/site_config_controller.dart';
import 'package:yuanying/t4/models/site.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/storage.dart';

/// 接口配置的 AI/自动化安全门面。
abstract final class SiteConfigService {
  static List<Map<String, dynamic>> list({
    String? source,
    String? configType,
    String? search,
  }) {
    final sourceFilter = source?.trim().toLowerCase() ?? '';
    final typeFilter = configType?.trim().toLowerCase() ?? '';
    final keyword = search?.trim().toLowerCase() ?? '';
    return <Map<String, dynamic>>[
      for (final raw in GStorage.getCustomSites())
        if (_matches(
          raw,
          sourceFilter: sourceFilter,
          typeFilter: typeFilter,
          keyword: keyword,
        ))
          <String, dynamic>{
            ...Map<String, dynamic>.from(raw),
            'isManual': Site.fromJson(raw).isManualConfig,
          },
    ];
  }

  static Future<Site> add({
    required String name,
    required String api,
    String configType = 'tvbox',
  }) async {
    final cleanName = name.trim();
    final cleanApi = api.trim();
    _validateNameAndApi(cleanName, cleanApi);
    final normalizedType = _normalizeConfigType(configType);
    final existing = GStorage.getCustomSites();
    final key = _uniqueKey(
      cleanName,
      existing.map((item) => item['key']?.toString() ?? '').toSet(),
    );
    final isRemote = _isHttpUrl(cleanApi);
    final site = Site(
      key: key,
      name: cleanName,
      api: cleanApi,
      searchable: 1,
      filterable: 1,
      quickSearch: 1,
      lang: 'ds',
      type: SiteConfigController.detectType(cleanApi, key),
      source: isRemote ? 'remote' : 'local_file',
      configType: normalizedType,
    );
    await GStorage.addCustomSite(site.toJson());
    await _refreshControllerIfOpen();
    return site;
  }

  static Future<Site> update({
    required String key,
    String? name,
    String? api,
    String? configType,
  }) async {
    final rawSites = GStorage.getCustomSites();
    final raw = rawSites
        .where((item) => item['key']?.toString() == key)
        .firstOrNull;
    if (raw == null) throw StateError('接口配置不存在：$key');
    final current = Site.fromJson(raw);
    if (!current.isManualConfig &&
        !current.isLocalConfig &&
        !current.isLocalFile) {
      _validateNameAndApi(
        (name ?? current.name).trim(),
        (api ?? current.api).trim(),
      );
    } else if ((name ?? current.name).trim().isEmpty) {
      throw ArgumentError('接口名称不能为空');
    }
    final updated = Site(
      key: current.key,
      name: current.isManualConfig
          ? (name ?? current.name).trim()
          : (name ?? current.name).trim(),
      api:
          current.isManualConfig || current.isLocalConfig || current.isLocalFile
          ? current.api
          : (api ?? current.api).trim(),
      searchable: current.searchable,
      filterable: current.filterable,
      quickSearch: current.quickSearch,
      lang: current.lang,
      ext: current.ext,
      type: current.type,
      author: current.author,
      logo: current.logo,
      mergeList: current.mergeList,
      source: current.source,
      configPackageKey: current.configPackageKey,
      configType: configType == null
          ? current.configType
          : _normalizeConfigType(configType),
      zipFilePath: current.zipFilePath,
    );
    await GStorage.updateCustomSite(key, updated.toJson());
    await _refreshControllerIfOpen();
    return updated;
  }

  static Future<Map<String, dynamic>> delete(String key) async {
    final rawSites = GStorage.getCustomSites();
    final raw = rawSites
        .where((item) => item['key']?.toString() == key)
        .firstOrNull;
    if (raw == null) throw StateError('接口配置不存在：$key');
    final site = Site.fromJson(raw);
    if (site.isManualConfig) {
      throw StateError('手动源配置是固定入口，不能删除');
    }
    if (site.configPackageKey != null) {
      await GStorage.deleteConfigPackage(site.configPackageKey!);
    }
    await GStorage.removeCustomSite(key);
    final wasSelected =
        GStorage.getSetting<String>('selected_config_key') == key;
    String? activationWarning;
    if (wasSelected) {
      final remaining = GStorage.getCustomSites();
      if (remaining.isEmpty) {
        await GStorage.deleteSetting('selected_config_key');
        if (Get.isRegistered<SourceManager>()) {
          await Get.find<SourceManager>().loadConfig();
        }
      } else {
        final next = Site.fromJson(remaining.first);
        await GStorage.setSetting('selected_config_key', next.key);
        try {
          await _activateSite(next);
        } catch (error) {
          activationWarning = '配置已删除，但切换后备配置失败：$error';
        }
      }
    }
    await _refreshControllerIfOpen();
    return <String, dynamic>{
      'deletedKey': key,
      if (activationWarning != null) 'warning': activationWarning,
    };
  }

  static Future<void> select(String key) async {
    final exists = GStorage.getCustomSites().any(
      (item) => item['key']?.toString() == key,
    );
    if (!exists) throw StateError('接口配置不存在：$key');
    final controller = _siteController();
    await controller.switchSite(key);
  }

  static SiteConfigController _siteController() {
    if (Get.isRegistered<SiteConfigController>()) {
      return Get.find<SiteConfigController>();
    }
    return Get.put(SiteConfigController(), permanent: true);
  }

  static Future<void> _refreshControllerIfOpen() async {
    if (!Get.isRegistered<SiteConfigController>()) return;
    Get.find<SiteConfigController>().loadSites();
  }

  static Future<void> _activateSite(Site site) async {
    if (!Get.isRegistered<SourceManager>()) return;
    final sourceManager = Get.find<SourceManager>();
    if (site.isManualConfig) {
      await sourceManager.switchToManualConfig();
      return;
    }
    if (site.isLocalConfig && site.configPackageKey != null) {
      final package = GStorage.getConfigPackage(site.configPackageKey!);
      if (package == null) {
        throw StateError('接口配置包不存在：${site.configPackageKey}');
      }
      final sites =
          (package['sites'] as List?)
              ?.map((item) => Map<String, dynamic>.from(item as Map))
              .toList() ??
          <Map<String, dynamic>>[];
      final parses =
          (package['parses'] as List?)
              ?.map((item) => Map<String, dynamic>.from(item as Map))
              .toList() ??
          <Map<String, dynamic>>[];
      await sourceManager.applyLocalConfigPackage(
        sites: sites,
        parses: parses,
        siteKey: site.key,
        packageKey: site.configPackageKey!,
      );
      return;
    }
    if (site.isLocalFile) {
      await sourceManager.loadFileConfig(site.api, siteKey: site.key);
      return;
    }
    await sourceManager.switchConfig(site.key);
  }

  static bool _matches(
    Map<String, dynamic> site, {
    required String sourceFilter,
    required String typeFilter,
    required String keyword,
  }) {
    final source =
        site['_source']?.toString().toLowerCase() ??
        (site['api']?.toString() == 'manual' ? 'manual' : 'remote');
    if (sourceFilter.isNotEmpty && source != sourceFilter) return false;
    final configType = site['configType']?.toString().toLowerCase() ?? 'tvbox';
    if (typeFilter.isNotEmpty && configType != typeFilter) return false;
    if (keyword.isEmpty) return true;
    return (site['name']?.toString().toLowerCase().contains(keyword) ??
            false) ||
        (site['api']?.toString().toLowerCase().contains(keyword) ?? false) ||
        (site['key']?.toString().toLowerCase().contains(keyword) ?? false);
  }

  static String _normalizeConfigType(String value) {
    final type = value.trim().toLowerCase();
    if (type != 'tvbox' && type != 'catvod') {
      throw ArgumentError('configType 仅支持 tvbox / catvod');
    }
    return type;
  }

  static void _validateNameAndApi(String name, String api) {
    if (name.isEmpty) throw ArgumentError('接口名称不能为空');
    if (api.isEmpty) throw ArgumentError('接口地址不能为空');
    if (!_isHttpUrl(api) && !File(api).existsSync()) {
      throw ArgumentError('接口地址必须是 HTTP(S) URL 或存在的本地文件');
    }
  }

  static bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static String _uniqueKey(String name, Set<String> existing) {
    final base = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^\w\u4e00-\u9fa5]'), '');
    final safeBase = base.isEmpty ? 'site' : base;
    var key = safeBase;
    var index = 1;
    while (existing.contains(key)) {
      key = '${safeBase}_$index';
      index++;
    }
    return key;
  }
}
