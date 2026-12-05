// lib/modules/live/services/live_config_service.dart

import 'package:get/get.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/models/live/live_config.dart';
import 'package:yuanying/modules/live/services/live_storage_service.dart';
import 'package:yuanying/modules/setting/controllers/live_config_controller.dart';
import 'package:yuanying/utils/storage_manager.dart';

/// 直播配置的 AI/自动化安全门面。
abstract final class LiveConfigService {
  static List<Map<String, dynamic>> list() {
    final currentKey =
        StorageManager.getSetting<String>(SettingBoxKey.liveCurrentKey) ?? '';
    final raw =
        StorageManager.getSetting<List<dynamic>>(SettingBoxKey.liveConfigs) ??
        <dynamic>[];
    return <Map<String, dynamic>>[
      for (final item in raw)
        if (item is Map)
          <String, dynamic>{
            ...Map<String, dynamic>.from(item),
            'current': item['key']?.toString() == currentKey,
          },
    ];
  }

  static List<LiveConfig> configs() {
    final raw =
        StorageManager.getSetting<List<dynamic>>(SettingBoxKey.liveConfigs) ??
        <dynamic>[];
    return [
      for (final item in raw)
        if (item is Map) LiveConfig.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  static String get currentKey =>
      StorageManager.getSetting<String>(SettingBoxKey.liveCurrentKey) ?? '';

  static Future<LiveConfig> add({
    required String name,
    required String url,
    String? ua,
    String? epg,
    String? logo,
  }) async {
    final cleanName = name.trim();
    final cleanUrl = url.trim();
    _validate(cleanName, cleanUrl);
    final controller = _controller();
    await controller.addConfig(
      cleanName,
      cleanUrl,
      ua: _cleanOptional(ua),
      epg: _cleanOptional(epg),
      logo: _cleanOptional(logo),
    );
    final created = controller.configs.lastWhere(
      (item) => item.name == cleanName,
    );
    return created;
  }

  static Future<LiveConfig> update({
    required String key,
    String? name,
    String? url,
    String? ua,
    String? epg,
    String? logo,
  }) async {
    final controller = _controller();
    final index = controller.configs.indexWhere((item) => item.key == key);
    if (index < 0) throw StateError('直播配置不存在：$key');
    final current = controller.configs[index];
    final nextName = name?.trim() ?? current.name;
    final nextUrl = url?.trim() ?? current.url;
    _validate(nextName, nextUrl);
    await controller.updateConfig(
      key,
      nextName,
      nextUrl,
      ua: ua == null ? current.ua : _cleanOptional(ua),
      epg: epg == null ? current.epg : _cleanOptional(epg),
      logo: logo == null ? current.logo : _cleanOptional(logo),
    );
    return controller.configs.firstWhere((item) => item.key == key);
  }

  static Future<void> delete(String key) async {
    final controller = _controller();
    if (!controller.configs.any((item) => item.key == key)) {
      throw StateError('直播配置不存在：$key');
    }
    await controller.deleteConfig(key);
    await LiveStorageService.clearChannels(key);
  }

  static Future<void> select(String key) async {
    if (!configs().any((item) => item.key == key)) {
      throw StateError('直播配置不存在：$key');
    }
    await StorageManager.setSetting(SettingBoxKey.liveCurrentKey, key);
    if (Get.isRegistered<LiveConfigController>()) {
      Get.find<LiveConfigController>().loadConfigs();
    }
  }

  static LiveConfigController _controller() {
    if (Get.isRegistered<LiveConfigController>()) {
      return Get.find<LiveConfigController>();
    }
    return Get.put(LiveConfigController(), permanent: true);
  }

  static void _validate(String name, String url) {
    if (name.isEmpty) throw ArgumentError('直播配置名称不能为空');
    if (url.isEmpty) throw ArgumentError('直播配置地址不能为空');
  }

  static String? _cleanOptional(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
