import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yuanying/modules/net_cloud/upstream/app_services.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/cleanup_outbox.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/cloud_favorites.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/cloud_repository.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/cloud_save_locations.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/http.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/aliyun.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/baidu.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/ctfile.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/feijipan.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/guangya.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/ilanzou.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/lanzou.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/pan115.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/pan123.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/pikpak.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/quark.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/tianyi.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/uc.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/weiyun.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/wopan.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/providers/xunlei.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/state_store.dart';
import 'package:yuanying/modules/net_cloud/upstream/diagnostics/app_log.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/auth.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/settings.dart';
import 'package:yuanying/modules/net_cloud/upstream/platform/windows_webview.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_state_backup.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_transfer_activity.dart';

/// 源影网盘模块的 Wenxi 数据层入口。
///
/// 这里只持有一个独立网盘 `StateStore`、账号 Vault 和 Wenxi
/// `CloudRepository`。不创建 Wenxi 的 `AppServices`，也不接管源影的播放器、
/// 主题、全局下载器或其他应用级单例。
class CloudDriveService {
  CloudDriveService._();

  static final CloudDriveService instance = CloudDriveService._();

  Future<void>? _initializing;
  StateStore? _store;
  Vault? _vault;
  CleanupOutbox? _cleanups;
  CloudRepository? _repository;
  AccountLoginService? _login;
  CloudFavorites? _favorites;
  CloudSaveLocations? _saveLocations;
  AppServices? _app;
  WindowsWebViewHost? _webHost;
  NetCloudTransferActivity? _transferActivity;
  void Function(int tab)? _openTransfers;

  bool get isInitialized => _repository != null;
  StateStore get store => _require(_store, 'store');
  Vault get vault => _require(_vault, 'vault');
  CleanupOutbox get cleanups => _require(_cleanups, 'cleanups');
  CloudRepository get repository => _require(_repository, 'repository');
  AccountLoginService get login => _require(_login, 'login');
  CloudFavorites get favorites => _require(_favorites, 'favorites');
  CloudSaveLocations get saveLocations =>
      _require(_saveLocations, 'saveLocations');
  AppServices get app => _require(_app, 'app');

  void setTransferNavigator(void Function(int tab)? navigator) {
    _openTransfers = navigator;
  }

  Future<void> initialize({
    Directory? directory,
    StateStore? stateStore,
    Future<WebViewEnvironment?> Function()? webEnvironmentProvider,
    bool enableDiagnostics = true,
  }) {
    final active = _initializing;
    if (active != null) return active;
    final future = _initialize(
      directory: directory,
      stateStore: stateStore,
      webEnvironmentProvider: webEnvironmentProvider,
      enableDiagnostics: enableDiagnostics,
    );
    _initializing = future;
    unawaited(
      future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_initializing, future)) _initializing = null;
        },
      ),
    );
    return future;
  }

  Future<void> _initialize({
    Directory? directory,
    StateStore? stateStore,
    Future<WebViewEnvironment?> Function()? webEnvironmentProvider,
    required bool enableDiagnostics,
  }) async {
    if (_repository != null) return;
    final root = directory ?? await getApplicationSupportDirectory();
    final cloudDirectory = Directory(p.join(root.path, 'cloud-drive'));
    // Wenxi 的登录页会通过 WebLoginDiagnostics 记录初始化、页面加载、每轮
    // 读取和验证阶段，但只有 DiagnosticLog.active 存在时这些事件才会落盘。
    // 源影此前没有初始化它，导致网页登录失败时只剩原生 debugLog，无法判断
    // 自动轮询停在哪一步。日志实现本身已过滤 URL、Cookie、Token 和页面内容。
    if (enableDiagnostics) {
      DiagnosticLog.active ??= DiagnosticLog.open(
        Directory(p.join(cloudDirectory.path, 'diagnostics')),
      );
    }
    final resolvedStore = stateStore ?? await StateStore.open(cloudDirectory);
    try {
      await CloudStateBackupStore.applyPending(resolvedStore, cloudDirectory);
    } catch (error, stack) {
      DiagnosticLog.error('cloud.backup_restore_failed', error, stack);
    }
    final vault = Vault(resolvedStore);
    await vault.initializeAccounts();

    final transport = DioJsonHttp();
    final cleanups = CleanupOutbox(resolvedStore, transport);
    final control = CloudAccessControl();
    final repository = CloudRepository(
      cleanups.http,
      vault,
      cleanups,
      checkAccess: control.checkCloud,
    );

    final login = AccountLoginService(
      vault,
      (platform, credential) =>
          repository.connector(platform).account(credential),
      checkAccess: control.checkCloud,
      webAuthenticators: {
        CloudPlatform.baidu:
            (repository.connector(CloudPlatform.baidu) as BaiduConnector)
                .authenticate,
        CloudPlatform.ctfile:
            (repository.connector(CloudPlatform.ctfile) as CtfileConnector)
                .authenticate,
        CloudPlatform.pikpak:
            (repository.connector(CloudPlatform.pikpak) as PikPakConnector)
                .authenticate,
        CloudPlatform.feijipan:
            (repository.connector(CloudPlatform.feijipan) as FeijipanConnector)
                .authenticate,
        CloudPlatform.lanzou:
            (repository.connector(CloudPlatform.lanzou) as LanzouConnector)
                .authenticate,
        CloudPlatform.pan115:
            (repository.connector(CloudPlatform.pan115) as Pan115Connector)
                .authenticate,
        CloudPlatform.xunlei:
            (repository.connector(CloudPlatform.xunlei) as XunleiConnector)
                .authenticate,
        CloudPlatform.ilanzou:
            (repository.connector(CloudPlatform.ilanzou) as ILanzouConnector)
                .authenticate,
        CloudPlatform.weiyun:
            (repository.connector(CloudPlatform.weiyun) as WeiyunConnector)
                .authenticate,
        CloudPlatform.wopan:
            (repository.connector(CloudPlatform.wopan) as WopanConnector)
                .authenticate,
        CloudPlatform.guangya:
            (repository.connector(CloudPlatform.guangya) as GuangyaConnector)
                .authenticate,
        CloudPlatform.aliyun:
            (repository.connector(CloudPlatform.aliyun) as AliyunConnector)
                .authenticate,
        CloudPlatform.pan123:
            (repository.connector(CloudPlatform.pan123) as Pan123Connector)
                .authenticate,
        CloudPlatform.quark:
            (repository.connector(CloudPlatform.quark) as QuarkConnector)
                .authenticate,
        CloudPlatform.uc:
            (repository.connector(CloudPlatform.uc) as UcConnector)
                .authenticate,
        CloudPlatform.tianyi:
            (repository.connector(CloudPlatform.tianyi) as TianyiConnector)
                .authenticate,
      },
      browserUa: repository.browserUa,
    );

    _store = resolvedStore;
    _vault = vault;
    _cleanups = cleanups;
    _repository = repository;
    _login = login;
    Future<WebViewEnvironment?> Function()? environmentProvider =
        webEnvironmentProvider;
    if (Platform.isWindows) {
      final recoveryRoot = (Platform.environment['LOCALAPPDATA'] ?? '').trim();
      final host = WindowsWebViewHost(
        primaryFolder: p.join(cloudDirectory.path, 'webview'),
        recoveryFolder: p.join(
          recoveryRoot.isEmpty ? cloudDirectory.path : recoveryRoot,
          'YuanYing',
          'WebView2',
          'login-${DiagnosticLog.reference(p.normalize(cloudDirectory.absolute.path))}',
        ),
      );
      _webHost = host;
      environmentProvider = host.get;
    }
    _app = AppServices(
      store: resolvedStore,
      vault: vault,
      cloud: repository,
      login: login,
      cleanups: cleanups,
      control: control,
      webEnvironmentProvider: environmentProvider,
      dataDirectory: cloudDirectory,
      cacheDirectory: Directory(p.join(cloudDirectory.path, 'transfer-cache')),
      downloadHost: NetCloudDownloadHost(
        enqueueAll: CloudDownloadManager.instance.enqueueSpecs,
        setDefaultDestination: (destination) => resolvedStore.change((draft) {
          final settings = AppSettings.fromJson(draft.obj('settings'));
          draft['settings'] = settings.update({
            'destination': destination,
          }).toJson();
        }),
        taskById: CloudDownloadManager.instance.wenxiTask,
        resumeById: CloudDownloadManager.instance.resumeById,
      ),
      openDownloads: () => _openTransfers?.call(0),
      openUploads: () => _openTransfers?.call(1),
      openRapidTransfers: () => _openTransfers?.call(1),
      foreground: _syncForegroundTransfers,
      invalidateWebEnvironment: _webHost?.invalidate,
    );
    _transferActivity = NetCloudTransferActivity(
      downloads: () => CloudDownloadManager.instance.activity,
      uploads: () => _app!.uploads.activity,
      rapid: () => _app!.rapidTransfers.activity,
      publish: _publishTransferActivity,
    );
    _favorites = _app!.favorites;
    _saveLocations = _app!.saveLocations;
    await _app!.uploads.initialize();
    await _app!.rapidTransfers.initialize();
    unawaited(
      cleanups.drain().catchError((Object _) {}),
    );
  }

  T _require<T>(T? value, String label) {
    final resolved = value;
    if (resolved == null) {
      throw StateError('CloudDriveService 尚未初始化：$label');
    }
    return resolved;
  }

  Future<void> _syncForegroundTransfers() async {
    await _transferActivity?.sync();
  }

  Future<void> _publishTransferActivity(Json activity) async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel(
        'com.asterlink.app/native',
      ).invokeMethod<void>('foreground', activity);
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法启动网盘后台传输服务');
    }
  }
}
