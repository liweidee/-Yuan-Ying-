/// 网盘解析后端策略。
enum PanBackendPolicy {
  auto,
  localOnly,
  onlineOnly;

  static PanBackendPolicy fromName(String? value) {
    for (final policy in values) {
      if (policy.name == value) return policy;
    }
    return auto;
  }
}

enum PanBackend { local, online }

/// “本地模式”的具体执行器。Android/Windows 使用 pan-driver，iOS 使用内置网盘。
enum PanLocalExecutor { panDriver, builtInCloud }

enum PanRouteReason {
  localUnsupportedPlatform,
  localNotInstalled,
  localDisabled,
  localRuntimeUnavailable,
  localServiceUnavailable,
  localProviderUnsupported,
  localOperationUnsupported,
  localLoginRequired,
  builtInCloudUnsupported,
  onlineNotConfigured,
  onlineInvalidApi,
  bothUnavailable,
}

/// 路由所需的同步能力快照。
///
/// 该对象不读取设置、不访问服务，也不发网络请求；调用方负责收集状态，
/// 因此三个模式的选择可以完整地做纯逻辑回归。
class PanBackendAvailability {
  const PanBackendAvailability({
    this.supportsLocalPlatform = false,
    this.localInstalled = false,
    this.localEnabled = false,
    this.localRuntimeAvailable = false,
    this.localServiceReady = false,
    this.localProviderSupported = false,
    this.localOperationSupported = false,
    this.localRequiresAccount = false,
    this.localAccountAvailable = false,
    this.supportsBuiltInCloud = false,
    this.builtInCloudAvailable = false,
    this.onlineConfigured = false,
    this.onlineApiValid = false,
  });

  final bool supportsLocalPlatform;
  final bool localInstalled;
  final bool localEnabled;
  final bool localRuntimeAvailable;
  final bool localServiceReady;
  final bool localProviderSupported;
  final bool localOperationSupported;
  final bool localRequiresAccount;
  final bool localAccountAvailable;
  final bool supportsBuiltInCloud;
  final bool builtInCloudAvailable;
  final bool onlineConfigured;
  final bool onlineApiValid;

  bool get onlineAvailable => onlineConfigured && onlineApiValid;

  PanRouteReason? get localUnavailableReason {
    if (!supportsLocalPlatform) return PanRouteReason.localUnsupportedPlatform;
    if (!localInstalled) return PanRouteReason.localNotInstalled;
    if (!localEnabled) return PanRouteReason.localDisabled;
    if (!localRuntimeAvailable) return PanRouteReason.localRuntimeUnavailable;
    if (!localServiceReady) return PanRouteReason.localServiceUnavailable;
    if (!localProviderSupported) {
      return PanRouteReason.localProviderUnsupported;
    }
    if (!localOperationSupported) {
      return PanRouteReason.localOperationUnsupported;
    }
    if (localRequiresAccount && !localAccountAvailable) {
      return PanRouteReason.localLoginRequired;
    }
    return null;
  }

  bool get localAvailable => localUnavailableReason == null;

  PanRouteReason? get onlineUnavailableReason {
    if (!onlineConfigured) return PanRouteReason.onlineNotConfigured;
    if (!onlineApiValid) return PanRouteReason.onlineInvalidApi;
    return null;
  }
}

class PanRouteResult {
  const PanRouteResult._({
    this.backend,
    this.reason,
    this.localReason,
    this.onlineReason,
    this.localExecutor,
  });

  const PanRouteResult.local()
    : this._(
        backend: PanBackend.local,
        localExecutor: PanLocalExecutor.panDriver,
      );

  const PanRouteResult.builtInCloud()
    : this._(
        backend: PanBackend.local,
        localExecutor: PanLocalExecutor.builtInCloud,
      );

  const PanRouteResult.online() : this._(backend: PanBackend.online);

  const PanRouteResult.unavailable({
    required PanRouteReason reason,
    PanRouteReason? localReason,
    PanRouteReason? onlineReason,
  }) : this._(
         reason: reason,
         localReason: localReason,
         onlineReason: onlineReason,
       );

  final PanBackend? backend;
  final PanRouteReason? reason;
  final PanRouteReason? localReason;
  final PanRouteReason? onlineReason;
  final PanLocalExecutor? localExecutor;

  bool get isLocal => backend == PanBackend.local;
  bool get isOnline => backend == PanBackend.online;
  bool get isUnavailable => backend == null;
  bool get usesBuiltInCloud => localExecutor == PanLocalExecutor.builtInCloud;
}

abstract final class PanBackendRouter {
  static PanRouteResult select({
    required PanBackendPolicy policy,
    required PanBackendAvailability availability,
  }) {
    if (availability.supportsBuiltInCloud) {
      return _selectBuiltInCloud(
        policy: policy,
        availability: availability,
      );
    }

    // 不支持本地驱动的平台不展示策略，并且永远按仅在线执行。
    if (!availability.supportsLocalPlatform) {
      return availability.onlineAvailable
          ? const PanRouteResult.online()
          : PanRouteResult.unavailable(
              reason:
                  availability.onlineUnavailableReason ??
                  PanRouteReason.bothUnavailable,
              localReason: PanRouteReason.localUnsupportedPlatform,
              onlineReason: availability.onlineUnavailableReason,
            );
    }

    switch (policy) {
      case PanBackendPolicy.onlineOnly:
        return availability.onlineAvailable
            ? const PanRouteResult.online()
            : PanRouteResult.unavailable(
                reason:
                    availability.onlineUnavailableReason ??
                    PanRouteReason.bothUnavailable,
                localReason: availability.localUnavailableReason,
                onlineReason: availability.onlineUnavailableReason,
              );
      case PanBackendPolicy.localOnly:
        return availability.localAvailable
            ? const PanRouteResult.local()
            : PanRouteResult.unavailable(
                reason:
                    availability.localUnavailableReason ??
                    PanRouteReason.bothUnavailable,
                localReason: availability.localUnavailableReason,
                onlineReason: availability.onlineUnavailableReason,
              );
      case PanBackendPolicy.auto:
        if (availability.localAvailable) return const PanRouteResult.local();
        if (availability.onlineAvailable) return const PanRouteResult.online();
        return PanRouteResult.unavailable(
          reason: PanRouteReason.bothUnavailable,
          localReason: availability.localUnavailableReason,
          onlineReason: availability.onlineUnavailableReason,
        );
    }
  }

  static PanRouteResult _selectBuiltInCloud({
    required PanBackendPolicy policy,
    required PanBackendAvailability availability,
  }) {
    final builtInReason = availability.builtInCloudAvailable
        ? null
        : PanRouteReason.builtInCloudUnsupported;
    final onlineReason = availability.onlineUnavailableReason;

    switch (policy) {
      case PanBackendPolicy.onlineOnly:
        return availability.onlineAvailable
            ? const PanRouteResult.online()
            : PanRouteResult.unavailable(
                reason: onlineReason ?? PanRouteReason.bothUnavailable,
                localReason: builtInReason,
                onlineReason: onlineReason,
              );
      case PanBackendPolicy.localOnly:
        return availability.builtInCloudAvailable
            ? const PanRouteResult.builtInCloud()
            : PanRouteResult.unavailable(
                reason: builtInReason ?? PanRouteReason.bothUnavailable,
                localReason: builtInReason,
                onlineReason: onlineReason,
              );
      case PanBackendPolicy.auto:
        if (availability.builtInCloudAvailable) {
          return const PanRouteResult.builtInCloud();
        }
        if (availability.onlineAvailable) {
          return const PanRouteResult.online();
        }
        return PanRouteResult.unavailable(
          reason: PanRouteReason.bothUnavailable,
          localReason: builtInReason,
          onlineReason: onlineReason,
        );
    }
  }
}
