import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'core/json.dart';
import 'data/cleanup_outbox.dart';
import 'data/cloud_favorites.dart';
import 'data/cloud_repository.dart';
import 'data/cloud_save_locations.dart';
import 'data/parser_rules/hub.dart';
import 'data/providers/pan123.dart';
import 'data/providers/tianyi.dart';
import 'data/providers/uc.dart';
import 'data/providers/xunlei.dart';
import 'data/state_store.dart';
import 'diagnostics/app_log.dart';
import 'domain/auth.dart';
import 'domain/download_destination.dart';
import 'domain/downloads.dart';
import 'domain/models.dart';
import 'domain/settings.dart';
import 'download/transfer_http.dart';
import 'data/uploads/upload_concurrency.dart';
import 'platform/clipboard_links.dart';
import 'platform/file_access.dart';
import 'transfer/cross_transfer_relay.dart';
import 'transfer/rapid_transfer_manager.dart';
import 'upload/upload_manager.dart';
import 'upload/upload_sources.dart';
import '../services/net_cloud_file_access.dart';

/// Wenxi 原页面使用的访问检查接口。
///
/// 源影没有 Wenxi 的远程控制配置，这里保留相同的调用边界；后续如需按
/// 网盘停用功能，可由宿主替换 [enabled]。
class CloudAccessControl extends ChangeNotifier {
  final config = const CloudAccessConfig();
  bool Function(CloudPlatform platform)? enabled;

  bool cloudEnabled(CloudPlatform platform) => enabled?.call(platform) ?? true;

  void checkCloud(CloudPlatform platform) {
    if (!cloudEnabled(platform)) {
      throw AppException('${platform.shortName}网盘暂时停用');
    }
  }
}

class CloudAccessConfig {
  const CloudAccessConfig();
  CloudAccessEntry cloud(CloudPlatform platform) => CloudAccessEntry(platform);
}

class CloudAccessEntry {
  const CloudAccessEntry(this.platform);
  final CloudPlatform platform;
  String reason(CloudPlatform _) => '${platform.shortName}网盘暂时停用';
}

/// Wenxi 网盘页面需要的最小宿主门面。
///
/// 它只连接源影拥有的网盘账号、登录、上传、跨盘、收藏、解析规则和直接
/// 下载管理器。Wenxi 的播放器、BT、局域网、备份、远程控制、GitHub 和
/// WebDAV 入口不在这里实例化。
class AppServices extends ChangeNotifier {
  AppServices({
    required this.store,
    required this.vault,
    required this.cloud,
    required this.login,
    required this.cleanups,
    required this.dataDirectory,
    required this.cacheDirectory,
    CloudAccessControl? control,
    Future<WebViewEnvironment?> Function()? webEnvironmentProvider,
    FileAccess? files,
    NetCloudDownloadHost? downloadHost,
    VoidCallback? openDownloads,
    VoidCallback? openUploads,
    VoidCallback? openRapidTransfers,
    this.foreground,
    void Function(WebViewEnvironment? environment)? invalidateWebEnvironment,
  }) : control = control ?? CloudAccessControl(),
       _webEnvironmentProvider = webEnvironmentProvider,
       _invalidateWebEnvironment = invalidateWebEnvironment,
       downloads = downloadHost ?? NetCloudDownloadHost(),
       files =
           files ??
           NetCloudFileAccess(
             Directory('${dataDirectory.path}/downloads'),
           ),
       _openDownloads = openDownloads,
       _openUploads = openUploads,
       _openRapidTransfers = openRapidTransfers {
    parserRules = ParserRuleHub(
      store: vault,
      directory: dataDirectory,
      clock: clock,
    );
    clipboard = ClipboardLinks(store);
    _enabledClouds.addAll(
      CloudPlatform.values.where(this.control.cloudEnabled),
    );
    final uploadFileSlots = UploadWorkLimiter(settings.crossTransferConcurrent);
    uploads = UploadManager(
      store: store,
      cloud: cloud,
      concurrent: 2,
      concurrencyProvider: () => settings.crossTransferConcurrent,
      fileSlots: uploadFileSlots,
      sources: UploadSources(),
      foreground: foreground,
    );
    final relay = CrossTransferRelay(
      cloud: cloud,
      http: TransferHttp(),
      cache: cacheDirectory,
      settings: () => settings,
    );
    rapidTransfers = RapidTransferManager(
      cloud: cloud,
      store: store,
      relay: relay,
      concurrent: () => settings.crossTransferConcurrent,
      fileSlots: uploadFileSlots,
      foreground: foreground,
    );
    favorites = CloudFavorites(store, cloud);
    saveLocations = CloudSaveLocations(store);
    this.control.addListener(_controlChanged);
    store.addListener(_changed);
    _changed();
  }

  final StateStore store;
  final Vault vault;
  final CloudRepository cloud;
  final AccountLoginService login;
  final CleanupOutbox cleanups;
  final CloudAccessControl control;
  final Future<WebViewEnvironment?> Function()? _webEnvironmentProvider;
  final void Function(WebViewEnvironment? environment)?
  _invalidateWebEnvironment;
  final VoidCallback? _openDownloads;
  final VoidCallback? _openUploads;
  final VoidCallback? _openRapidTransfers;
  final Future<void> Function()? foreground;
  final Directory dataDirectory;
  final Directory cacheDirectory;
  late final ParserRuleHub parserRules;
  late final ClipboardLinks clipboard;
  late final UploadManager uploads;
  late final RapidTransferManager rapidTransfers;
  late final CloudFavorites favorites;
  late final CloudSaveLocations saveLocations;
  late final NetCloudDownloadHost downloads;
  late final FileAccess files;
  final accounts = <CloudPlatform, CloudAccount>{};
  final accountErrors = <CloudPlatform, String>{};
  final accountLoading = <CloudPlatform>{};
  final accountNeedsLogin = <CloudPlatform>{};
  final _enabledClouds = <CloudPlatform>{};
  final _revisions = <CloudPlatform, (String?, int?)>{};
  final sharedText = ValueNotifier<String?>(null);
  String? migrationError;

  AppSettings get settings => AppSettings.fromJson(store.data.obj('settings'));
  DateTime clock() => DateTime.now();

  void _changed() {
    for (final platform in CloudPlatform.values) {
      final credential = vault.credential(platform);
      final revision = (vault.activeAccountId(platform), credential?.updatedAt);
      if (_revisions.containsKey(platform) &&
          _revisions[platform] == revision) {
        if ({
              CloudPlatform.pan123,
              CloudPlatform.tianyi,
              CloudPlatform.xunlei,
            }.contains(platform) &&
            credential?.field('autoLoginBlocked') == '1') {
          accounts.remove(platform);
          accountNeedsLogin.add(platform);
          accountErrors[platform] = switch (platform) {
            CloudPlatform.pan123 => Pan123Connector.autoLoginFailureMessage,
            CloudPlatform.xunlei => XunleiConnector.autoLoginFailureMessage,
            _ => TianyiConnector.autoLoginFailureMessage,
          };
        }
        continue;
      }
      _revisions[platform] = revision;
      accounts.remove(platform);
      accountErrors.remove(platform);
      accountNeedsLogin.remove(platform);
      if (LoginCredentials.stored(platform, credential)) {
        unawaited(refreshAccount(platform));
      }
    }
    notifyListeners();
  }

  void _controlChanged() {
    if (_closed) return;
    for (final platform in CloudPlatform.values) {
      if (control.cloudEnabled(platform)) {
        if (_enabledClouds.add(platform)) unawaited(refreshAccount(platform));
      } else if (_enabledClouds.remove(platform)) {
        login.invalidate(platform);
        if (platform == CloudPlatform.uc) {
          (cloud.connector(platform) as UcConnector).tv.cancelAuthorization();
        }
      }
    }
    notifyListeners();
  }

  Future<void> updateSettings(Json fields) async {
    await store.change((draft) {
      final current = AppSettings.fromJson(draft.obj('settings'));
      draft['settings'] = current.update(fields).toJson();
    });
    uploads.settingsChanged();
    rapidTransfers.settingsChanged();
  }

  /// 网盘模块按产品范围不保留解析历史。
  void rememberInBackground(
    ParsedLink link, {
    String? title,
    int? itemCount,
    String? commandText,
  }) {}

  void refreshEntryData() {
    parserRules.start();
    unawaited(parserRules.refresh());
  }

  Future<WebViewEnvironment?> webEnvironment() async =>
      _webEnvironmentProvider == null ? null : await _webEnvironmentProvider();

  Future<void> switchCloudAccount(CloudPlatform platform, String id) async {
    login.invalidate(platform);
    if (platform == CloudPlatform.uc) {
      (cloud.connector(platform) as UcConnector).tv.cancelAuthorization();
    }
    await vault.activate(platform, id);
  }

  Future<void> removeCloudAccount(CloudPlatform platform, String id) async {
    login.invalidate(platform);
    if (platform == CloudPlatform.uc) {
      (cloud.connector(platform) as UcConnector).tv.cancelAuthorization();
    }
    await vault.removeAccount(platform, id);
  }

  Future<void> refreshAccount(CloudPlatform platform) async {
    final owner = vault.activeAccountId(platform);
    final credential = vault.credential(platform);
    if (!control.cloudEnabled(platform) ||
        !LoginCredentials.stored(platform, credential) ||
        !accountLoading.add(platform)) {
      return;
    }
    notifyListeners();
    try {
      final account = await vault.withAccount(
        platform,
        owner,
        () => cloud.connector(platform).account(credential!),
      );
      if (vault.activeAccountId(platform) == owner &&
          vault.credential(platform)?.updatedAt == credential!.updatedAt) {
        accounts[platform] = account;
        accountErrors.remove(platform);
        accountNeedsLogin.remove(platform);
        if (owner != null) {
          // 容量刷新成功后回写昵称；事务会再次校验账号和凭证版本，
          // 避免迟到的旧账号结果覆盖新登录或新切换的账号。
          unawaited(
            vault
                .updateAccountNickname(
                  platform,
                  owner,
                  credential.updatedAt,
                  account.nickname,
                )
                .then<void>((_) {})
                .catchError((Object error, StackTrace stack) {
                  DiagnosticLog.error(
                    'cloud.nickname_save_failed',
                    error,
                    stack,
                    fields: {'platform': platform.name},
                  );
                }),
          );
        }
      }
    } catch (e, stack) {
      DiagnosticLog.error(
        'cloud.account_failed',
        e,
        stack,
        fields: {'platform': platform.key},
      );
      if (vault.activeAccountId(platform) == owner &&
          vault.credential(platform)?.updatedAt == credential?.updatedAt) {
        if (e is AccountLoginRequired) {
          accounts.remove(platform);
          accountNeedsLogin.add(platform);
          accountErrors[platform] = e.message;
        } else {
          accountNeedsLogin.remove(platform);
          accountErrors[platform] = platform == CloudPlatform.webdav
              ? '连接失败，点击重试'
              : '容量读取失败，点击重试';
        }
      }
    } finally {
      accountLoading.remove(platform);
      if (!_closed) {
        notifyListeners();
        if (vault.activeAccountId(platform) != owner ||
            vault.credential(platform)?.updatedAt != credential?.updatedAt) {
          unawaited(refreshAccount(platform));
        }
      }
    }
  }

  Future<void> refreshAccounts() =>
      Future.wait(CloudPlatform.values.map(refreshAccount));

  Future<void> updateBrowserDisplay(
    CloudPlatform platform, {
    String? view,
    String? sort,
    bool? ascending,
    bool? searchSubfolders,
  }) => store.change((draft) {
    final current = AppSettings.fromJson(draft.obj('settings'));
    final previous = current.browserDisplayFor(platform);
    final updated = BrowserDisplaySettings(
      view: view ?? previous.view,
      sort: sort ?? previous.sort,
      ascending: ascending ?? previous.ascending,
      searchSubfolders: searchSubfolders ?? previous.searchSubfolders,
    );
    draft['settings'] = current.update({
      'browserDisplays': {
        ...current.browserDisplays.map(
          (key, value) => MapEntry(key, value.toJson()),
        ),
        platform.key: updated.toJson(),
      },
    }).toJson();
  });

  Future<void> copyText(String value) =>
      Clipboard.setData(ClipboardData(text: value));

  void registerBrowserReturn(Object owner, Object? Function() fn) {}
  void unregisterBrowserReturn(Object owner) {}

  void requestDownloadManager() => _openDownloads?.call();
  void requestUploadManager() => _openUploads?.call();
  void requestRapidTransferManager() => _openRapidTransfers?.call();

  void invalidateWebEnvironment(WebViewEnvironment? environment) {
    _invalidateWebEnvironment?.call(environment);
  }

  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    control.removeListener(_controlChanged);
    store.removeListener(_changed);
    sharedText.dispose();
    clipboard.dispose();
    parserRules.dispose();
    super.dispose();
  }
}

typedef NetCloudEnqueueAll =
    Future<List<String>> Function(
      List<DownloadSpec> specs, {
      String? destination,
      int? connections,
    });

typedef NetCloudTaskLookup = DownloadTask? Function(String id);
typedef NetCloudResumeTask = Future<void> Function(String id);

class NetCloudDownloadHost {
  NetCloudDownloadHost({
    NetCloudEnqueueAll? enqueueAll,
    Future<void> Function(String? destination)? setDefaultDestination,
    NetCloudTaskLookup? taskById,
    NetCloudResumeTask? resumeById,
  }) : _enqueueAll = enqueueAll,
       _setDefaultDestination = setDefaultDestination,
       _taskById = taskById,
       _resumeById = resumeById;

  final NetCloudEnqueueAll? _enqueueAll;
  final Future<void> Function(String? destination)? _setDefaultDestination;
  final NetCloudTaskLookup? _taskById;
  final NetCloudResumeTask? _resumeById;

  Never _unavailable() => throw StateError('网盘下载管理器尚未初始化');

  Future<String?> _resolveDestination(
    dynamic location, {
    bool fallbackToSettings = false,
  }) async {
    String? destination;
    var makeDefault = false;
    if (location is DownloadDestinationSelection) {
      destination = location.path;
      makeDefault = location.makeDefault;
    } else if (location is String && location.trim().isNotEmpty) {
      destination = location;
    }
    if (makeDefault) {
      await _setDefaultDestination?.call(destination);
    }
    return destination;
  }

  Future<List<String>> enqueueAll(
    List<DownloadSpec> specs, {
    String? destination,
    dynamic location,
    int? connections,
  }) async {
    final callback = _enqueueAll;
    if (callback == null) _unavailable();
    final resolved = await _resolveDestination(location);
    return callback(
      specs,
      destination: resolved ?? destination,
      connections: connections,
    );
  }

  Future<String> enqueue(
    DownloadSpec spec, {
    String? destination,
    dynamic location,
    int? connections,
  }) async {
    final ids = await enqueueAll(
      [spec],
      destination: destination,
      location: location,
      connections: connections,
    );
    if (ids.isEmpty) throw StateError('下载任务未创建');
    return ids.single;
  }

  DownloadTask? task(String id) => _taskById?.call(id);

  Future<void> resume(String id) {
    final callback = _resumeById;
    if (callback == null) _unavailable();
    return callback(id);
  }
}
