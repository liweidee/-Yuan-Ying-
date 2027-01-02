import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:yuanying/modules/plugin_center/models/service_config.dart';
import 'package:yuanying/modules/plugin_center/services/install_manager.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_paths.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_platform.dart';
import 'package:yuanying/modules/plugin_center/services/service_manager.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';

class PanDriverRuntimeSnapshot {
  const PanDriverRuntimeSnapshot({
    required this.platformSupported,
    required this.installed,
    required this.enabled,
    required this.runtimeAvailable,
    required this.serviceReady,
    required this.tokenAvailable,
    this.version,
    this.serviceStatus,
  });

  final bool platformSupported;
  final bool installed;
  final bool enabled;
  final bool runtimeAvailable;
  final bool serviceReady;
  final bool tokenAvailable;
  final String? version;
  final ServiceStatus? serviceStatus;

  bool get structurallyAvailable =>
      platformSupported &&
      installed &&
      enabled &&
      runtimeAvailable &&
      serviceReady &&
      tokenAvailable;
}

abstract final class PanDriverRuntime {
  static Future<PanDriverRuntimeSnapshot> inspect() async {
    final platformSupported = PluginPlatform.supportsPanDriver;
    if (!platformSupported) {
      return const PanDriverRuntimeSnapshot(
        platformSupported: false,
        installed: false,
        enabled: false,
        runtimeAvailable: false,
        serviceReady: false,
        tokenAvailable: false,
      );
    }

    final installedPlugin = InstallManager.instance.findInstalled('pan-driver');
    if (installedPlugin == null) {
      return const PanDriverRuntimeSnapshot(
        platformSupported: true,
        installed: false,
        enabled: false,
        runtimeAvailable: false,
        serviceReady: false,
        tokenAvailable: false,
      );
    }

    final runtimeId = PluginPlatform.nodeRuntimePluginId;
    final runtimePlugin = runtimeId.isEmpty
        ? null
        : InstallManager.instance.findInstalled(runtimeId);
    final runtimeAvailable = runtimePlugin?.enabled == true;
    final config = ServiceManager.instance.find(PanDriverClient.serviceId);
    final status = config == null
        ? null
        : ServiceManager.instance.getStatus(config.id);
    final serviceReady = config != null && status == ServiceStatus.running;
    final tokenAvailable = serviceReady && await _tokenExists();

    return PanDriverRuntimeSnapshot(
      platformSupported: true,
      installed: true,
      enabled: installedPlugin.enabled,
      runtimeAvailable: runtimeAvailable,
      serviceReady: serviceReady,
      tokenAvailable: tokenAvailable,
      version: installedPlugin.version,
      serviceStatus: status,
    );
  }

  static Future<bool> _tokenExists() async {
    try {
      final root = await PluginPaths.dataRoot();
      final token = File(p.join(root.path, 'pan-driver', 'token'));
      return token.existsSync() && token.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }
}
