import 'package:get/get.dart';

import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/services/pan_driver/pan_backend_router.dart';
import 'package:yuanying/utils/storage_manager.dart';

/// 网盘解析策略的持久化入口。
class PanSettings extends GetxService {
  PanSettings._();
  static final PanSettings instance = PanSettings._();

  final Rx<PanBackendPolicy> backendPolicy = PanBackendPolicy.auto.obs;

  @override
  void onInit() {
    super.onInit();
    backendPolicy.value = readBackendPolicy();
  }

  PanBackendPolicy readBackendPolicy() => PanBackendPolicy.fromName(
    StorageManager.getSetting<String>(SettingBoxKey.panBackendPolicy),
  );

  Future<void> setBackendPolicy(PanBackendPolicy policy) async {
    backendPolicy.value = policy;
    await StorageManager.setSetting(
      SettingBoxKey.panBackendPolicy,
      policy.name,
    );
  }
}
