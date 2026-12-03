// lib/modules/setting/services/danmaku_config_service.dart

import 'package:get/get.dart';
import 'package:yuanying/models/danmaku/danmaku_api.dart';
import 'package:yuanying/modules/setting/controllers/danmaku_config_controller.dart';

/// 弹幕 API 配置的 AI/自动化安全门面。
abstract final class DanmakuConfigService {
  static Map<String, dynamic> list() {
    final controller = _controller();
    return <String, dynamic>{
      'currentKey': controller.currentKey.value,
      'autoMatch': controller.autoMatch.value,
      'apis': <Map<String, dynamic>>[
        for (final api in controller.apis)
          <String, dynamic>{
            ...api.toJson(),
            'current': api.key == controller.currentKey.value,
          },
      ],
    };
  }

  static Future<DanmakuApi> add({
    required String name,
    required String api,
    bool select = false,
  }) async {
    final cleanName = name.trim();
    final cleanApi = api.trim();
    _validate(cleanName, cleanApi);
    final controller = _controller();
    await controller.addApi(cleanName, cleanApi);
    final created = controller.apis.lastWhere(
      (item) => item.name == cleanName && item.api == cleanApi,
    );
    if (select) {
      await controller.switchApi(created.key);
    }
    return created;
  }

  static Future<DanmakuApi> update({
    required String key,
    String? name,
    String? api,
  }) async {
    final controller = _controller();
    final index = controller.apis.indexWhere((item) => item.key == key);
    if (index < 0) throw StateError('弹幕 API 配置不存在：$key');
    final current = controller.apis[index];
    final nextName = name?.trim() ?? current.name;
    final nextApi = api?.trim() ?? current.api;
    _validate(nextName, nextApi);
    await controller.updateApi(key, nextName, nextApi);
    return controller.apis.firstWhere((item) => item.key == key);
  }

  static Future<void> delete(String key) async {
    final controller = _controller();
    if (!controller.apis.any((item) => item.key == key)) {
      throw StateError('弹幕 API 配置不存在：$key');
    }
    await controller.deleteApi(key);
  }

  static Future<void> select(String key) async {
    final controller = _controller();
    if (!controller.apis.any((item) => item.key == key)) {
      throw StateError('弹幕 API 配置不存在：$key');
    }
    await controller.switchApi(key);
  }

  static Future<void> setAutoMatch(bool enabled) async {
    await _controller().toggleAutoMatch(enabled);
  }

  static DanmakuConfigController _controller() {
    if (Get.isRegistered<DanmakuConfigController>()) {
      return Get.find<DanmakuConfigController>();
    }
    return Get.put(DanmakuConfigController(), permanent: true);
  }

  static void _validate(String name, String api) {
    if (name.isEmpty) throw ArgumentError('弹幕配置名称不能为空');
    if (api.isEmpty) throw ArgumentError('弹幕 API 地址不能为空');
    final uri = Uri.tryParse(api);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError('弹幕 API 必须是有效的 HTTP(S) 地址');
    }
  }
}
