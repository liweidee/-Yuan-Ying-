import 'package:get/get.dart';

import 'package:yuanying/services/pan_driver/pan_account_repository.dart';
import 'package:yuanying/services/pan_driver/pan_backend_router.dart';
import 'package:yuanying/services/pan_driver/pan_driver_catalog.dart';
import 'package:yuanying/services/pan_driver/pan_driver_runtime.dart';
import 'package:yuanying/services/pan_driver/pan_settings.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/modules/net_cloud/services/pan_driver_credential_bridge.dart';

enum PanOperation { check, resolve, playback }

class PanBackendRoutingService {
  PanBackendRoutingService({
    PanDriverCatalog? catalog,
    PanAccountRepository? accounts,
    PanSettings? settings,
    PanDriverCredentialBridge? credentials,
  }) : catalog = catalog ?? PanDriverCatalog(),
       accounts = accounts ?? PanAccountRepository.instance,
       settings = settings ?? PanSettings.instance,
       credentials = credentials ?? PanDriverCredentialBridge();

  static final PanBackendRoutingService instance = PanBackendRoutingService();

  final PanDriverCatalog catalog;
  final PanAccountRepository accounts;
  final PanSettings settings;
  final PanDriverCredentialBridge credentials;

  Future<PanRouteResult> select({
    required PanOperation operation,
    required String provider,
  }) async {
    final policy = settings.backendPolicy.value;
    final runtime = await PanDriverRuntime.inspect();
    if (policy != PanBackendPolicy.onlineOnly && runtime.platformSupported) {
      await credentials.ensureInitialized();
    }
    final online = _onlineState();

    var providerSupported = false;
    var operationSupported = false;
    var requiresAccount = false;
    var localServiceReady = runtime.serviceReady && runtime.tokenAvailable;
    if (runtime.structurallyAvailable) {
      try {
        final capability = await catalog.find(provider);
        providerSupported = capability != null;
        operationSupported =
            capability != null &&
            (operation == PanOperation.check || capability.supportsShare);
        requiresAccount =
            capability != null &&
            switch (operation) {
              PanOperation.check => false,
              PanOperation.resolve => capability.shareRequiresAccount,
              PanOperation.playback => capability.downloadRequiresAccount,
            };
      } catch (_) {
        // 元信息本身依赖已经健康的本地服务。读取失败时视为服务尚未就绪，
        // 不在路由层偷偷切换到在线；自动模式仍可按在线配置决定本次可用性。
        localServiceReady = false;
      }
    }
    final active = accounts.activeOf(provider);
    final vaultAccount = credentials.snapshot(provider) != null;
    final availability = PanBackendAvailability(
      supportsLocalPlatform: runtime.platformSupported,
      localInstalled: runtime.installed,
      localEnabled: runtime.enabled,
      localRuntimeAvailable: runtime.runtimeAvailable,
      localServiceReady: localServiceReady,
      localProviderSupported: providerSupported,
      localOperationSupported: operationSupported,
      localRequiresAccount: requiresAccount,
      localAccountAvailable:
          vaultAccount || (active != null && !active.needsLogin),
      onlineConfigured: online.configured,
      onlineApiValid: online.valid,
    );
    return PanBackendRouter.select(policy: policy, availability: availability);
  }

  ({bool configured, bool valid}) _onlineState() {
    if (!Get.isRegistered<SourceManager>()) {
      return (configured: false, valid: false);
    }
    final site = Get.find<SourceManager>().pushAgentSite;
    if (site == null) return (configured: false, valid: false);
    final api = site['api']?.toString().trim() ?? '';
    final uri = Uri.tryParse(api);
    final valid =
        uri != null &&
        {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty;
    return (configured: true, valid: valid);
  }
}
