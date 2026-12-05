import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:yuanying/utils/platform_utils.dart';
import 'package:yuanying/services/catvod_log_service.dart';
import 'package:path/path.dart' as p;
import 'package:yuanying/modules/plugin_center/services/install_manager.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_paths.dart';
import 'package:yuanying/modules/plugin_center/services/plugin_platform.dart';
import 'package:yuanying/modules/plugin_center/services/runtime_executable_resolver.dart';
import 'package:yuanying/modules/sandbox/services/service_host_bridge.dart';
import 'package:yuanying/utils/business_exception.dart';

class NodeJSService extends GetxService with WidgetsBindingObserver {
  static const MethodChannel _channel = MethodChannel('com.tvbox/nodejs');
  static const EventChannel _eventChannel = EventChannel(
    'com.tvbox/nodejs/events',
  );
  static const String _externalBootstrapName = 'cat_runtime_globals.js';
  static const String _externalBootstrapScript = r'''
process.env.NODE_ENV = 'development';
const { createServer } = require('http');

globalThis.catServerFactory = (handle) =>
  createServer((req, res) => handle(req, res));

globalThis.catDartServerPort = () =>
  Number(process.env.CAT_DART_PORT || 0);

const path = require('path');
const srv = require(path.join(__dirname, 'index.js'));
const cfg = require(path.join(__dirname, 'index.config.js'));

srv.start(cfg.default || cfg).catch((e) => {
  console.error('[catpaw] start failed:', e && e.message);
  process.exit(1);
});
''';
  static final NodeJSService _instance = NodeJSService._internal();
  factory NodeJSService() => _instance;
  NodeJSService._internal();
  static NodeJSService get instance => _instance;

  bool _isInitialized = false;
  bool _isNodeReady = false;
  int _managementPort = 0;
  int _spiderPort = 0;
  String _currentSpiderKey = '';
  int _currentSpiderType = 3;
  String _spiderApiBase = '';
  String _websiteUrl = '';
  Completer<void>? _readyCompleter;
  Completer<void>? _managementPortCompleter;
  Completer<void>? _spiderPortCompleter;
  StreamSubscription? _eventSubscription;
  bool get isInitialized => _isInitialized;
  bool get isNodeReady => _isNodeReady;
  int get managementPort => _managementPort;
  int get spiderPort => _spiderPort;
  bool get hasSpiderServer => _spiderPort > 0;
  String? _lastLoadedUrl;
  String _currentConfigType = 'tvbox'; // 当前配置类型
  void updateConfigType(String type) {
    // 供外部更新配置类型
    _currentConfigType = type;
  }

  String? get lastLoadedUrl => _lastLoadedUrl;
  bool _isRestarting = false;
  late CatVodLogService _logService;

  // ============ 插件 Node 外部进程字段 ============
  Process? _nodeProcess;
  HttpServer? _localNotifyServer;

  /// Windows、Android、macOS 使用插件中心的 Node CLI；iOS 仍走原生桥接。
  bool get _usesExternalNodeRuntime =>
      Platform.isWindows || Platform.isAndroid || Platform.isMacOS;

  String get _nodeRuntimePluginId => PluginPlatform.nodeRuntimePluginId;

  /// 检查当前平台 Node.js 运行时插件是否可用。
  ///
  /// 返回 null 表示可用；否则返回业务错误文案（由 SourceManager 展示到首页）。
  String? _checkNodejsWinPlugin() {
    if (!_usesExternalNodeRuntime) return null;

    final pluginId = _nodeRuntimePluginId;
    final reg = InstallManager.instance.findInstalled(pluginId);
    if (reg == null) {
      return '未安装 Node.js 运行时（$pluginId），无法加载猫影视配置。'
          '请前往「插件中心 → 市场」安装后重试。';
    }
    if (!reg.enabled) {
      return 'Node.js 运行时（$pluginId）已关闭，无法加载猫影视配置。'
          '请前往「插件中心 → 插件」重新开启后重试。';
    }
    return null;
  }

  /// 从 nodejs-win 插件目录解析 node.exe 路径
  ///
  /// 按 plugin.json 声明的 `binaries.win32 = "bin/node.exe"` 解析，
  /// 找不到再兜底递归搜索，兼容未来可能的目录布局变化。
  String? _resolveNodeExePath() {
    final reg = InstallManager.instance.findInstalled('nodejs-win');
    if (reg == null) return null;
    final root = reg.installPath;

    // 1. plugin.json 声明的标准路径
    final standard = p.join(root, 'bin', 'node.exe');
    if (File(standard).existsSync()) return standard;

    // 2. 根目录 node.exe（兜底）
    final rootExe = p.join(root, 'node.exe');
    if (File(rootExe).existsSync()) return rootExe;

    // 3. 兜底递归搜索
    try {
      final entities = Directory(root).listSync(recursive: true);
      for (final e in entities) {
        if (e is File && p.basename(e.path).toLowerCase() == 'node.exe') {
          return e.path;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 从 Android nodejs 插件解析可执行文件，并准备为可直接启动的路径。
  Future<String?> _resolveAndroidNodeExecutable() async {
    final reg = InstallManager.instance.findInstalled('nodejs');
    if (reg == null || !reg.enabled) return null;

    final root = reg.installPath;
    final pluginJson = File(p.join(root, 'plugin.json'));
    if (pluginJson.existsSync()) {
      try {
        final json = jsonDecode(await pluginJson.readAsString());
        if (json is Map) {
          final binaries = json['binaries'];
          if (binaries is Map) {
            final rel = binaries['android']?.toString();
            if (rel != null && rel.isNotEmpty) {
              final candidates = <String>[
                p.join(root, rel),
                p.join(root, 'bin', rel),
                p.join(root, p.basename(rel)),
                p.join(root, 'bin', p.basename(rel)),
              ];
              for (final candidate in candidates) {
                if (File(candidate).existsSync()) {
                  return PluginPaths.prepareAndroidExecutable(candidate);
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    try {
      final entities = Directory(root).listSync(recursive: true);
      for (final entity in entities) {
        if (entity is File && p.basename(entity.path).toLowerCase() == 'node') {
          return PluginPaths.prepareAndroidExecutable(entity.path);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _resolveMacNodeExecutable() async {
    final reg = InstallManager.instance.findInstalled(_nodeRuntimePluginId);
    if (reg == null || !reg.enabled) return null;

    final pluginJson = File(p.join(reg.installPath, 'plugin.json'));
    if (pluginJson.existsSync()) {
      try {
        final json = jsonDecode(await pluginJson.readAsString());
        if (json is Map) {
          final binaries = json['binaries'];
          if (binaries is Map) {
            final rel = binaries[PluginPlatform.key]?.toString();
            if (rel != null && rel.isNotEmpty) {
              final executable = RuntimeExecutableResolver.find(
                installPath: reg.installPath,
                declaredPath: rel,
              );
              if (executable != null) {
                await PluginPaths.preparePosixExecutable(executable);
                final npm = File(p.join(p.dirname(executable), 'npm'));
                if (npm.existsSync()) {
                  await PluginPaths.preparePosixExecutable(npm.path);
                }
                return executable;
              }
            }
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<String?> _resolveNodeExecutable() async {
    if (Platform.isWindows) return _resolveNodeExePath();
    if (Platform.isAndroid) return _resolveAndroidNodeExecutable();
    if (Platform.isMacOS) return _resolveMacNodeExecutable();
    return null;
  }

  /// 检查 nodejs-win 插件是否可用（供外部主动检查）
  ///
  /// 与 `_checkNodejsWinPlugin` 语义相同，但此方法为公开，
  /// 允许调用方在 Node 进程已启动的情况下依然能感知插件被禁用。
  /// 非插件 Node 平台返回 null。
  String? checkPluginUsable() {
    if (!_usesExternalNodeRuntime) return null;
    return _checkNodejsWinPlugin();
  }

  /// 停掉已启动的 Node 进程并清理 Dart 侧状态
  ///
  /// 与 `shutdown()` 的区别：
  ///   - `shutdown()`：App 退出时调用，永久关闭，不重置 `_isShuttingDown`
  ///   - 本方法：插件被禁用时调用，临时停止，清空 `_isShuttingDown`
  ///             和 `_restartCount`，允许后续重新启用插件后重新启动
  ///
  /// 保留 `_lastLoadedUrl`，重新启用插件后可直接复用已下载的源。
  Future<void> stopForPluginDisabled() async {
    if (!_usesExternalNodeRuntime) return;
    if (_nodeProcess == null && !_isInitialized) {
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      return;
    }

    _isShuttingDown = true; // 阻止 exitCode 回调触发自动重启
    try {
      final proc = _nodeProcess;
      if (proc != null) {
        try {
          proc.kill();
        } catch (_) {}
        try {
          await proc.exitCode.timeout(
            const Duration(seconds: 2),
            onTimeout: () {
              try {
                proc.kill(ProcessSignal.sigkill);
              } catch (_) {}
              return -1;
            },
          );
        } catch (_) {}
      }
    } finally {
      _nodeProcess = null;
      _isInitialized = false;
      _isNodeReady = false;
      _managementPort = 0;
      _spiderPort = 0;
      _spiderApiBase = '';
      _restartCount = 0; // 重置计数，允许重新启用后再启动
      _isShuttingDown = false; // 恢复，下次启动用
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      _log('Node 进程已停止（插件被禁用）');
    }
  }

  /// 确保 Node 进程 + 猫影视源就绪（被动场景专用）
  ///
  /// 与 `initialize()` 的区别：
  ///   - `initialize()`：只启动 Node 进程，不保证源已加载
  ///   - 本方法：额外从 `_lastLoadedUrl` 恢复源，保证 `spiderPort` 就绪
  ///
  /// 适用场景：刷新首页 / 切分类 / 切详情 —— 这些路径不经过
  /// `_switchToNodeJSSite`，Node 被杀后无法自动重启，需要本方法兜底。
  ///
  /// 返回 `true` 表示本次调用**启动过进程或加载过源**（服务端状态丢失，
  /// 调用方需要重新 `setCurrentSpider + initSpider`）；
  /// 返回 `false` 表示 Node 本来就好，无需任何操作。
  ///
  /// iOS 直接返回 `false`；Android/Windows 使用插件外部进程。
  Future<bool> ensureReady() async {
    if (!_usesExternalNodeRuntime) return false;

    // 1) 插件可用性
    final pluginError = _checkNodejsWinPlugin();
    if (pluginError != null) {
      throw BusinessException(pluginError);
    }

    bool didRestart = false;

    // 2) 进程就绪
    if (!_isInitialized) {
      await initialize();
      didRestart = true;
    }

    // 3) 源就绪
    if (_spiderPort == 0) {
      final url = _lastLoadedUrl;
      if (url == null || url.isEmpty) {
        throw BusinessException(
          'Node.js 已启动但猫影视源未加载，请切换到猫影视配置或点重试',
        );
      }
      bool ok;
      if (url == 'local_zip') {
        ok = await reloadLocalSpider();
      } else {
        ok = await loadSourceFromURL(url);
      }
      if (!ok) {
        throw BusinessException('猫影视源加载失败，请点重试或切换配置');
      }
      await waitForSpiderPort();
      didRestart = true;
    }

    return didRestart;
  }

  /// 桌面端保活/关闭状态（移动端不会访问）
  bool _isShuttingDown = false; // 应用是否正在关闭（用户主动退出）
  int _restartCount = 0; // 本会话已重启次数（只加不减，上限 1）
  static const int _maxRestartPerSession = 1; // 本会话最多重启 1 次，结构上杜绝循环
  // ============ 桌面端字段结束 ============

  String _spiderBaseUrl() => 'http://127.0.0.1:$_spiderPort';
  String _spiderPath() {
    if (_spiderApiBase.isNotEmpty) return _spiderApiBase;
    return '/$_currentSpiderKey/$_currentSpiderType';
  }

  void _setupEventListener() {
    try {
      _eventSubscription?.cancel();
      _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
        (event) {
          if (event is String) {
            try {
              final data = jsonDecode(event) as Map<String, dynamic>;
              if (data.containsKey('event')) {
                final eventType = data['event'] as String;
                if (eventType == 'ready') {
                  _isNodeReady = true;
                  _readyCompleter?.complete();
                } else if (eventType == 'message') {
                  _log('Node.js message: ${data['message']}');
                }
              } else if (data.containsKey('port') && data.containsKey('type')) {
                final port = data['port'] as int;
                final type = data['type'] as String;
                if (type == 'management') {
                  _managementPort = port;
                  _log('Management port received: $port');
                  _managementPortCompleter?.complete();
                } else if (type == 'spider') {
                  _spiderPort = port;
                  _log('Spider port received: $port');
                  _spiderPortCompleter?.complete();
                }
              }
            } catch (e) {
              _log('Event parse error: $e');
            }
          }
        },
        onError: (error) {
          _log('Event channel error: $error');
        },
      );
    } catch (e) {
      _log('EventChannel setup failed (platform may not support it): $e');
    }
  }

  void _log(String msg) {
    _logService.addLog(msg, mirrorToRuntime: false);
    debugPrint('[CatVod] $msg');
  }

  @override
  Future<void> onInit() async {
    super.onInit();
    _logService = Get.find<CatVodLogService>();

    // 只有 iOS 仍使用原生 EventChannel。
    if (!_usesExternalNodeRuntime) {
      _setupEventListener();
    }

    WidgetsBinding.instance.addObserver(this); // 注册生命周期监听
    // 不在启动时自动初始化，等需要时再初始化
  }

  // 自治保活：App 回到前台时检查
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 插件 Node 子进程退出由 exitCode 回调感知，回前台不再重复探活。
    if (_usesExternalNodeRuntime) return;
    if (state == AppLifecycleState.resumed) {
      _onAppResumed();
    }
  }

  void _onAppResumed() async {
    // 只有当前配置是猫影视，且曾经加载过源，才需要保活
    if (_lastLoadedUrl == null || _lastLoadedUrl!.isEmpty) return;
    // 使用内部变量判断，不再依赖 SourceManager
    if (_currentConfigType != 'catvod') return; // 非猫影视，不保活
    if (_isRestarting) return;

    // 延迟 1 秒再检查，等 UI 稳定
    await Future.delayed(const Duration(seconds: 1));
    if (_isRestarting) return;

    // 检查服务是否健康
    if (_spiderPort > 0) {
      final alive = await isServiceAlive();
      if (alive) return; // 活着，不用管
    }

    // 服务不可用，安全重启
    _log('App resumed, Node.js needs restart');
    await reinitialize();
  }

  Future<void> initialize() async {
    // 防御性检查：即使进程已在运行，也要确认插件未被禁用。
    // 场景：App 运行中用户关闭了 nodejs-win 插件，此时 _isInitialized
    //      仍为 true、_managementPort 仍 > 0，但插件已不可用。
    //      不检查的话，所有调用方都会静默复用已死的状态。
    if (_usesExternalNodeRuntime && _isInitialized) {
      final pluginError = _checkNodejsWinPlugin();
      if (pluginError != null) {
        _log('❌ initialize: $pluginError');
        throw BusinessException(pluginError);
      }
    }

    if (_isInitialized) return;
    // 如果端口还在，说明 Node.js 还在运行（stop 只清了 Dart 状态）
    // 直接恢复 _isInitialized，不调用 startNodeJS，避免二次 node_start 闪退
    // 外部 Node 额外确认进程句柄未丢失。
    if (_managementPort > 0 &&
        (!_usesExternalNodeRuntime || _nodeProcess != null)) {
      _isInitialized = true;
      if (!_usesExternalNodeRuntime) {
        _setupEventListener();
      }
      if (Platform.isAndroid && _nodeProcess != null) {
        await ServiceHostBridge.instance.syncCatVod(
          active: true,
          pid: _nodeProcess!.pid,
        );
      }
      _log('initialize: restored from existing port $_managementPort');
      return;
    }

    // 插件 Node：进程句柄丢失或首次启动 → 走外部进程流程。
    if (_usesExternalNodeRuntime) {
      _managementPort = 0;
      _spiderPort = 0;
      return _initializeExternalNode();
    }

    _setupEventListener();
    try {
      _readyCompleter = Completer<void>();
      _managementPortCompleter = Completer<void>();
      final result = await _channel.invokeMethod('startNodeJS');
      _isInitialized = result == true;
      if (_isInitialized) {
        final readyTimeout = Timer(const Duration(seconds: 15), () {
          if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
            _log('Warning: Node.js ready signal timeout, proceeding anyway');
            _readyCompleter!.complete();
          }
        });
        await _readyCompleter!.future;
        readyTimeout.cancel();
        final mgmtTimeout = Timer(const Duration(seconds: 15), () {
          if (_managementPortCompleter != null &&
              !_managementPortCompleter!.isCompleted) {
            _log('Warning: Management port timeout, proceeding anyway');
            _managementPortCompleter!.complete();
          }
        });
        await _managementPortCompleter!.future;
        mgmtTimeout.cancel();
      }
      if (_managementPort == 0) {
        _log(
          'Node.js initialization completed but managementPort is 0, resetting state',
        );
        _isInitialized = false;
      }
    } catch (e) {
      _log('Node.js initialization error: $e');
      _isInitialized = false;
    }
  }

  Future<bool> loadSourceFromURL(String url) async {
    // 插件 Node 分发：下载、缓存和加载逻辑统一由 Dart 侧执行。
    if (_usesExternalNodeRuntime) {
      return _loadSourceFromURLExternal(url);
    }

    // 先保存旧 URL，加载成功后再更新
    final previousUrl = _lastLoadedUrl;
    _lastLoadedUrl = url;

    if (!_isInitialized) {
      await initialize();
    }
    if (_managementPort == 0) {
      _log('managementPort is 0, waiting...');
      _managementPortCompleter ??= Completer<void>();
      final timer = Timer(const Duration(seconds: 5), () {
        if (!_managementPortCompleter!.isCompleted) {
          _managementPortCompleter!.complete();
          _log('managementPort wait timeout');
        }
      });
      await _managementPortCompleter!.future;
      timer.cancel();
      if (_managementPort == 0) {
        _log('managementPort still 0, cannot load source');
        _lastLoadedUrl = previousUrl; // 恢复旧 URL
        return false;
      }
    }
    try {
      _log('loadSourceFromURL: $url');
      final result = await _channel
          .invokeMethod('loadSourceFromURL', {'url': url})
          .timeout(const Duration(seconds: 30));
      _log('loadSourceFromURL result: $result');
      if (result is Map && result['success'] == true) {
        // 等待 Spider Server 真正就绪（轮询探活，最多 5s）
        for (int i = 0; i < 10; i++) {
          await Future.delayed(const Duration(milliseconds: 500));
          if (_spiderPort > 0) {
            final alive = await isServiceAlive();
            if (alive) {
              _log('Spider Server ready after loadSource');
              return true;
            }
          }
        }
        _log('Spider Server not ready after 5s, loadSource failed');
        _lastLoadedUrl = previousUrl;
        return false;
      }
      _lastLoadedUrl = previousUrl;
      return false;
    } on TimeoutException {
      _log('loadSourceFromURL timeout 30s, url: $url');
      _lastLoadedUrl = previousUrl;
      return false;
    } on PlatformException catch (e) {
      _log('PlatformException: ${e.message}');
      _lastLoadedUrl = previousUrl;
      return false;
    } catch (e) {
      _log('loadSourceFromURL error: $e');
      _lastLoadedUrl = previousUrl;
      return false;
    }
  }

  /// 设置最后加载的 URL（用于状态标记）
  void setLastLoadedUrl(String? url) {
    _lastLoadedUrl = url;
    _log('lastLoadedUrl 设置为: $url');
  }

  /// 获取默认CatVod爬虫源目录
  Future<String> getDefaultSourcePath() async {
    // 桌面端使用 Application Support（%APPDATA%），可写且不污染用户文档
    if (PlatformUtils.isDesktop) {
      final dir = await getApplicationSupportDirectory();
      return '${dir.path}/nodejs-project/src/source';
    }
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/nodejs-project/src/source';
  }

  /// 强制重新加载本地目录中的爬虫源（不下载，不校验 MD5）
  /// 用于本地 ZIP 切换后的刷新
  Future<bool> reloadLocalSpider() async {
    final sourcePath = await getDefaultSourcePath();
    _log('🔄 使用本地源启动 Node，路径: $sourcePath');
    return _startExternalNodeForSource(sourcePath);
  }

  Future<void> waitForSpiderPort({
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_spiderPort > 0) return;
    _spiderPortCompleter = Completer<void>();
    final timer = Timer(timeout, () {
      if (_spiderPortCompleter != null && !_spiderPortCompleter!.isCompleted) {
        _log('Warning: Spider port timeout');
        _spiderPortCompleter!.complete();
      }
    });
    await _spiderPortCompleter!.future;
    timer.cancel();
  }

  Future<bool> isServiceAlive() async {
    if (_spiderPort <= 0) return false;
    try {
      final response = await http
          .get(
            Uri.parse('http://127.0.0.1:$_spiderPort/config'),
          )
          .timeout(const Duration(milliseconds: 800));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> reinitialize() async {
    if (_isRestarting) return;
    _isRestarting = true;
    _log('🔄 检查 Node.js 服务状态...');
    try {
      if (Platform.isAndroid) {
        if (await ServiceHostBridge.instance.consumeCatVodStopRequest()) {
          await ServiceHostBridge.instance.syncCatVod(active: false);
          _log('用户已从通知栏停止猫影视 Node，取消重新初始化');
          return;
        }
        _log('🔄 重启 Android 插件 Node 子进程');
        _isShuttingDown = true;
        final previousProcess = _nodeProcess;
        _nodeProcess = null;
        if (previousProcess != null) {
          try {
            previousProcess.kill();
            await previousProcess.exitCode.timeout(
              const Duration(seconds: 2),
              onTimeout: () {
                previousProcess.kill(ProcessSignal.sigkill);
                return -1;
              },
            );
          } catch (_) {}
        }
        _isInitialized = false;
        _isNodeReady = false;
        _managementPort = 0;
        _spiderPort = 0;
        _isShuttingDown = false;
        await ServiceHostBridge.instance.syncCatVod(active: true);
        await _initializeExternalNode();
        if (_isInitialized && _spiderPort > 0) {
          await _restoreSourceAfterRestart();
        }
        return;
      }

      // Windows 保持原有直接杀进程重启流程。
      if (PlatformUtils.isDesktop) {
        _log('🔄 重启桌面端 Node 子进程');
        try {
          _nodeProcess?.kill();
        } catch (_) {}
        _nodeProcess = null;
        _isInitialized = false;
        _isNodeReady = false;
        _managementPort = 0;
        _spiderPort = 0;
        await _initializeExternalNode();
        if (_isInitialized && _spiderPort > 0) {
          await _restoreSourceAfterRestart();
        }
        return;
      }

      // 检查服务是否还活着
      if (_spiderPort > 0) {
        final alive = await isServiceAlive();
        if (alive) {
          _log('✅ 服务仍然存活，重新加载源...');
          // 只重新加载源，不重启线程
          if (_lastLoadedUrl != null && _lastLoadedUrl!.isNotEmpty) {
            final loaded = await loadSourceFromURL(_lastLoadedUrl!);
            if (loaded) {
              _log('✅ 源重载成功');
            } else {
              _log('❌ 源重载失败，需重启 App');
              _showFatalError();
            }
          }
          return;
        }
      }
      // 服务已死，无法在进程内重启
      _log('❌ Node.js 服务已停止，无法在进程内重启（需重启 App）');
      _showFatalError();
    } catch (e) {
      if (e is BusinessException) {
        // 插件缺失/关闭 → 只记日志，不弹窗、不调 _showFatalError。
        // 用户下次切源或刷新时，SourceManager 会通过 configLoadErrorMessage
        // 在首页列表区域展示引导文案。
        _log('❌ ${e.message}');
      } else {
        _log('❌ reinitialize 异常: $e');
        _showFatalError();
      }
    } finally {
      _isRestarting = false;
    }
  }

  void _showFatalError() {
    _log('⚠️ Node.js 服务不可用，需重启 App 以恢复');
  }

  Future<bool> deleteSource() async {
    // 插件 Node：直接删源目录。
    if (_usesExternalNodeRuntime) {
      try {
        await _stopExternalNodeProcess();
        if (Platform.isAndroid) {
          await ServiceHostBridge.instance.syncCatVod(active: false);
        }
        final sourceDir = await getDefaultSourcePath();
        final dir = Directory(sourceDir);
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
        _spiderPort = 0;
        _spiderApiBase = '';
        _lastLoadedUrl = null;
        _log('插件 Node 源已删除');
        return true;
      } catch (e) {
        _log('deleteSource error: $e');
        return false;
      }
    }

    try {
      final result = await _channel.invokeMethod('deleteSource');
      _spiderPort = 0;
      _spiderApiBase = '';
      if (result == true) {
        _lastLoadedUrl = null;
      }
      return result == true;
    } catch (e) {
      print('deleteSource error: $e');
      return false;
    }
  }

  void setCurrentSpider(String key, int type, {String apiBase = ''}) {
    _currentSpiderKey = key;
    _currentSpiderType = type;
    _spiderApiBase = apiBase;
    _log('setCurrentSpider: key=$key, type=$type, apiBase=$apiBase');
  }

  String get currentSpiderKey => _currentSpiderKey;
  int get currentSpiderType => _currentSpiderType;

  void setWebsiteUrl(String url) {
    _websiteUrl = url;
  }

  String getWebsiteUrl() => _websiteUrl;

  Future<void> initSpider() async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return;
    }
    try {
      final url = '${_spiderBaseUrl()}${_spiderPath()}/init';
      _log('initSpider POST $url');
      final response = await http
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({}),
          )
          .timeout(const Duration(seconds: 10));
      _log('initSpider status=${response.statusCode}');
    } catch (e) {
      _log('initSpider error: $e');
    }
  }

  Future<Map<String, dynamic>> getCatConfig({int retries = 3}) async {
    if (_spiderPort <= 0) return {};
    for (int i = 0; i < retries; i++) {
      try {
        final url = '${_spiderBaseUrl()}/config';
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          // 解析并设置 _spiderApiBase
          final videoSites = data['video']?['sites'] as List<dynamic>? ?? [];
          if (videoSites.isNotEmpty) {
            final api = videoSites.first['api'] as String? ?? '';
            if (api.isNotEmpty) _spiderApiBase = api;
          }
          return data;
        }
      } catch (e) {
        _log('getCatConfig attempt ${i + 1} failed: $e');
        if (i < retries - 1)
          await Future.delayed(Duration(milliseconds: 500 * (i + 1)));
      }
    }
    return {};
  }

  Future<Map<String, dynamic>> getHomeContent() async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return {};
    }
    try {
      final url = '${_spiderBaseUrl()}${_spiderPath()}/home';
      _log('getHomeContent POST $url');
      final response = await http
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      _log('getHomeContent error: $e');
    }
    return {};
  }

  Future<Map<String, dynamic>> getCategoryContent({
    required String categoryId,
    int page = 1,
    Map<String, dynamic> filters = const {},
  }) async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return {};
    }
    for (int retry = 0; retry < 3; retry++) {
      try {
        final url = '${_spiderBaseUrl()}${_spiderPath()}/category';
        _log('getCategoryContent POST $url (retry $retry)');
        final response = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'id': categoryId,
                'page': page,
                'filters': filters,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          return jsonDecode(response.body) as Map<String, dynamic>;
        }
        break;
      } on TimeoutException catch (e) {
        _log('getCategoryContent timeout (retry ${retry + 1}/3): $e');
        if (retry < 2) {
          await Future.delayed(Duration(seconds: 1 + retry));
          continue;
        }
      } catch (e) {
        _log('getCategoryContent error: $e');
        break;
      }
    }
    return {};
  }

  Future<Map<String, dynamic>> getVideoDetail({required String videoId}) async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return {};
    }
    try {
      final url = '${_spiderBaseUrl()}${_spiderPath()}/detail';
      _log('getVideoDetail POST $url');
      final response = await http
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'id': videoId}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      _log('getVideoDetail error: $e');
    }
    return {};
  }

  Future<Map<String, dynamic>> getPlayUrl({
    required String videoId,
    required String flag,
    required String playId,
  }) async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return {};
    }
    try {
      final url = '${_spiderBaseUrl()}${_spiderPath()}/play';
      _log('getPlayUrl POST $url');
      final response = await http
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'flag': flag,
              'id': playId,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      _log('getPlayUrl error: $e');
    }
    return {};
  }

  Future<String?> getPlayUrlSimple(String playId) async {
    final result = await getPlayUrl(
      videoId: '',
      flag: '',
      playId: playId,
    );
    return result['url'] as String?;
  }

  Future<Map<String, dynamic>> search({
    required String keyword,
    int page = 1,
  }) async {
    if (_spiderPort <= 0 ||
        (_spiderApiBase.isEmpty && _currentSpiderKey.isEmpty)) {
      return {};
    }
    for (int retry = 0; retry < 3; retry++) {
      try {
        final url = '${_spiderBaseUrl()}${_spiderPath()}/search';
        _log('search POST $url (retry $retry)');
        final response = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'wd': keyword,
                'page': page,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          return jsonDecode(response.body) as Map<String, dynamic>;
        }
        break;
      } on TimeoutException catch (e) {
        _log('search timeout (retry ${retry + 1}/3): $e');
        if (retry < 2) {
          await Future.delayed(Duration(seconds: 1 + retry));
          continue;
        }
      } catch (e) {
        _log('search error: $e');
        break;
      }
    }
    return {};
  }

  Future<void> stop() async {
    _isInitialized = false;
    _isNodeReady = false;
    _spiderApiBase = '';
    // 保留 _managementPort、_spiderPort、_lastLoadedUrl
    // 切回猫影视时可用于探活和复用，避免重新加载源
    // 外部 Node 进程继续运行，便于快速复用；仅解除 Android 后台保活。
    if (!_usesExternalNodeRuntime) {
      _eventSubscription?.cancel();
    }
    if (Platform.isAndroid) {
      await ServiceHostBridge.instance.syncCatVod(active: false);
    }
    _log('Node.js service stopped (Dart layer only, ports kept)');
  }

  /// 应用关闭时调用：真正停止 Node 子进程（区别于 stop() 只清 Dart 状态）
  /// 先设置 _isShuttingDown 后，exitCode 回调不会触发重启
  /// 未启动过 Node 时也安全：所有字段均为 null-safe 访问
  Future<void> shutdown() async {
    if (!_usesExternalNodeRuntime) return;
    // 先设置标志，保证即使后续任何步骤失败，也不会触发重启
    _isShuttingDown = true;
    try {
      _log('应用关闭中，准备停止 Node 子进程');
    } catch (_) {}

    try {
      await _localNotifyServer?.close(force: true);
    } catch (_) {}
    _localNotifyServer = null;

    // 强杀 node 子进程，并等待其真正退出（避免 Dart VM 先退出导致 node 变孤儿）
    final proc = _nodeProcess;
    if (proc != null) {
      try {
        // 1) 先发 SIGTERM，给 node 一点时间优雅退出
        proc.kill();
      } catch (_) {}
      try {
        // 2) 最多等 2 秒
        await proc.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            // 3) 超时则强制 TerminateProcess
            try {
              proc.kill(ProcessSignal.sigkill);
            } catch (_) {}
            return -1;
          },
        );
      } catch (_) {
        // exitCode 可能因为各种原因抛异常，忽略
      }
    }
    if (Platform.isAndroid) {
      await ServiceHostBridge.instance.syncCatVod(active: false);
    }
    // 不置空 _nodeProcess，让 exitCode 回调自己清理状态
  }

  // ==================================================================
  //                    插件 Node 外部进程实现
  // ==================================================================

  Future<void> _initializeExternalNode() async {
    final sourceDir = await getDefaultSourcePath();
    final indexFile = File(p.join(sourceDir, 'index.js'));
    if (!await indexFile.exists()) {
      _log('Node 等待猫影视源下载后再启动: $sourceDir');
      return;
    }
    await _startExternalNodeForSource(sourceDir);
  }

  Future<bool> _startExternalNodeForSource(String sourceDir) async {
    _log('🚀 使用插件 Node 运行时启动猫影视源...');

    final pluginError = _checkNodejsWinPlugin();
    if (pluginError != null) {
      _log('❌ $pluginError');
      throw BusinessException(pluginError);
    }

    final nodeExePath = await _resolveNodeExecutable();
    if (nodeExePath == null) {
      final executable = Platform.isWindows ? 'node.exe' : 'node';
      final msg = '$_nodeRuntimePluginId 插件中找不到 $executable，请重新安装该插件';
      _log('❌ $msg');
      throw BusinessException(msg);
    }

    final bootstrapPath = await _prepareExternalRuntimeFiles(sourceDir);
    if (bootstrapPath == null) {
      _log('❌ 猫影视源目录缺少 index.js: $sourceDir');
      return false;
    }

    await _stopExternalNodeProcess();
    await _killOrphanNodeProcesses();

    final callbackPort = await _ensureExternalCallbackServer();
    final spiderPort = await _pickFreeLoopbackPort();
    final environment = <String, String>{
      ...Platform.environment,
      'NODE_ENV': 'development',
      'NODE_PATH': sourceDir,
      'CAT_DART_PORT': '$callbackPort',
      'PORT': '$spiderPort',
      'DEV_HTTP_PORT': '$spiderPort',
    };
    final inheritedPath = environment['PATH'];
    final pathSeparator = Platform.isWindows ? ';' : ':';
    environment['PATH'] = [
      p.dirname(nodeExePath),
      if (inheritedPath != null && inheritedPath.isNotEmpty) inheritedPath,
    ].join(pathSeparator);
    if (Platform.isAndroid) {
      final plugin = InstallManager.instance.findInstalled('nodejs');
      final supportDir = await getApplicationSupportDirectory();
      environment['HOME'] = supportDir.path;
      environment['TMPDIR'] = Directory.systemTemp.path;
      if (plugin != null) {
        final inherited = environment['LD_LIBRARY_PATH'];
        environment['LD_LIBRARY_PATH'] = [
          plugin.installPath,
          if (inherited != null && inherited.isNotEmpty) inherited,
        ].join(':');
      }
      await ServiceHostBridge.instance.consumeCatVodStopRequest();
      await ServiceHostBridge.instance.syncCatVod(active: true);
    }

    _isShuttingDown = true;
    try {
      _log('使用插件 Node 可执行文件: $nodeExePath');
      _log('猫影视源目录: $sourceDir');
      _log('猫影视回调端口: $callbackPort, 服务端口: $spiderPort');
      _nodeProcess = await Process.start(
        nodeExePath,
        ['--preserve-symlinks-main', bootstrapPath],
        workingDirectory: sourceDir,
        environment: environment,
      );
      _isInitialized = true;
      _isNodeReady = false;
      _spiderPort = 0;
    } catch (e) {
      _isShuttingDown = false;
      _isInitialized = false;
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      _log('❌ 启动 Node 进程失败: $e');
      return false;
    }

    final startedProcess = _nodeProcess!;
    _attachExternalProcessHandlers(startedProcess);
    _log('Node 进程已启动, PID=${startedProcess.pid}');

    final ready = await _waitForExternalNodeReady(
      process: startedProcess,
      port: spiderPort,
    );
    if (!ready) {
      _isShuttingDown = false;
      _log('❌ Node 未能在端口 $spiderPort 提供猫影视配置');
      await _stopExternalNodeProcess();
      return false;
    }

    if (_spiderPort <= 0) _spiderPort = spiderPort;
    _isNodeReady = true;
    _isInitialized = true;
    _isShuttingDown = false;
    if (Platform.isAndroid) {
      await ServiceHostBridge.instance.syncCatVod(
        active: true,
        pid: startedProcess.pid,
      );
    }
    _log('✅ 猫影视 Node 已就绪, spider=$_spiderPort');
    return true;
  }

  Future<int> _ensureExternalCallbackServer() async {
    final existing = _localNotifyServer;
    if (existing != null) {
      _log('复用猫影视 Node 回调端口: ${existing.port}');
      return existing.port;
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _localNotifyServer = server;
    _log('猫影视 Node 回调端口: ${server.port}');

    server.listen((request) async {
      if (request.method != 'POST' || request.uri.path != '/msg') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      try {
        final body = await utf8.decoder.bind(request).join();
        final decoded = jsonDecode(body);
        final message = decoded is Map<String, dynamic> ? decoded : {};
        final action = message['action']?.toString() ?? '';
        final response = <String, dynamic>{'success': true};

        switch (action) {
          case 'queryProfile':
            response['data'] = <String, dynamic>{};
            break;
          case 'saveProfile':
            break;
          case 'getPlayInfo':
            response['data'] = <String, dynamic>{};
            break;
          case 'toast':
            final opt = message['opt'];
            if (opt is Map && opt['message'] != null) {
              _log('[catpaw] ${opt['message']}');
            }
            break;
          default:
            break;
        }

        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(response));
        await request.response.close();
      } catch (e) {
        _log('处理猫影视 Node 回调失败: $e');
        try {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write(jsonEncode({'success': false}));
          await request.response.close();
        } catch (_) {}
      }
    });

    return server.port;
  }

  Future<String?> _prepareExternalRuntimeFiles(String sourceDir) async {
    final directory = Directory(sourceDir);
    await directory.create(recursive: true);

    if (!await File(p.join(sourceDir, 'index.js')).exists()) {
      return null;
    }

    final configFile = File(p.join(sourceDir, 'index.config.js'));
    if (!await configFile.exists()) {
      await configFile.writeAsString('module.exports = {};\n', flush: true);
    }

    final bootstrapFile = File(p.join(sourceDir, _externalBootstrapName));
    await bootstrapFile.writeAsString(_externalBootstrapScript, flush: true);
    return bootstrapFile.path;
  }

  Future<int> _pickFreeLoopbackPort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  Future<bool> _waitForExternalNodeReady({
    required Process process,
    required int port,
  }) async {
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(deadline)) {
      if (_nodeProcess != process) return false;
      final probePort = _spiderPort > 0 ? _spiderPort : port;
      try {
        final response = await http
            .get(Uri.parse('http://127.0.0.1:$probePort/config'))
            .timeout(const Duration(seconds: 2));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data is Map<String, dynamic>) return true;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return false;
  }

  void _attachExternalProcessHandlers(Process startedProcess) {
    startedProcess.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final match = RegExp(
            r'CatVodSpiderios listening on http://127\.0\.0\.1:(\d+)',
          ).firstMatch(line);
          if (match != null) {
            _spiderPort = int.tryParse(match.group(1) ?? '') ?? 0;
          }
          _log('[node] $line');
        });

    startedProcess.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _log('[node:err] $line'));

    startedProcess.exitCode.then((code) async {
      if (_nodeProcess != startedProcess) return;
      _log('⚠️ Node 进程退出, code=$code');

      _isInitialized = false;
      _isNodeReady = false;
      _managementPort = 0;
      _spiderPort = 0;
      _nodeProcess = null;

      if (_isShuttingDown) {
        if (Platform.isAndroid) {
          await ServiceHostBridge.instance.syncCatVod(active: false);
        }
        _log('应用关闭中，不重启 Node');
        return;
      }

      if (Platform.isAndroid) {
        final stopRequested = await ServiceHostBridge.instance
            .consumeCatVodStopRequest();
        if (stopRequested) {
          await ServiceHostBridge.instance.syncCatVod(active: false);
          _log('用户从通知栏停止猫影视 Node，不自动重启');
          return;
        }
        if (_currentConfigType != 'catvod') {
          await ServiceHostBridge.instance.syncCatVod(active: false);
          _log('已切离猫影视配置，不自动重启 Node');
          return;
        }
      }

      if (_restartCount >= _maxRestartPerSession) {
        if (Platform.isAndroid) {
          await ServiceHostBridge.instance.syncCatVod(active: false);
        }
        _log('⚠️ 本会话已重启 $_restartCount 次，不再重启（如需恢复请重启应用）');
        return;
      }

      _restartCount++;
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: true);
      }
      _log('🔄 尝试第 $_restartCount 次重启');
      _handleProcessCrashOnce();
    });
  }

  Future<void> _stopExternalNodeProcess() async {
    _isShuttingDown = true;
    final process = _nodeProcess;
    _nodeProcess = null;
    if (process != null) {
      try {
        process.kill();
        await process.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            try {
              process.kill(ProcessSignal.sigkill);
            } catch (_) {}
            return -1;
          },
        );
      } catch (_) {}
    }
    _isInitialized = false;
    _isNodeReady = false;
    _managementPort = 0;
    _spiderPort = 0;
    _isShuttingDown = false;
  }

  /// 清理本应用猫影视 Node bootstrap 的孤儿进程
  /// 只杀自己的，绝不误伤用户开发环境里的其他 node.exe
  Future<void> _killOrphanNodeProcesses() async {
    if (!Platform.isWindows) return;
    try {
      // 用 PowerShell 查询所有 node.exe 的命令行和 PID
      // 匹配仅属于本应用的猫影视运行时 bootstrap。
      // 注意：PowerShell -like 里 \ 不是特殊字符，不要转义；用 * 作为通配符
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-Command',
          '''
\$targets = Get-CimInstance Win32_Process -Filter "Name='node.exe'" |
  Where-Object { \$_.CommandLine -and \$_.CommandLine -like '*nodejs*project*source*cat_runtime_globals.js*' } |
  Select-Object -ExpandProperty ProcessId;
if (\$targets) {
  \$targets | ForEach-Object { Stop-Process -Id \$_ -Force -ErrorAction SilentlyContinue };
  Write-Output (\$targets -join ',')
} else {
  Write-Output ''
}
''',
        ],
      ).timeout(const Duration(seconds: 5));

      final killed = result.stdout.toString().trim();
      if (killed.isNotEmpty) {
        _log('🧹 已清理孤儿 Node 进程 PID: $killed');
      }
    } catch (e) {
      // 清理失败不阻断主流程
      _log('孤儿进程清理失败（忽略）: $e');
    }
  }

  Future<bool> _loadSourceFromURLExternal(String url) async {
    final previousUrl = _lastLoadedUrl;
    _lastLoadedUrl = url;

    final pluginError = _checkNodejsWinPlugin();
    if (pluginError != null) {
      _lastLoadedUrl = previousUrl;
      throw BusinessException(pluginError);
    }

    // 归一化 URL（去掉 .md5 后缀）
    var normalizedUrl = url;
    if (normalizedUrl.endsWith('.js.md5')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 4);
    }

    final sourceDir = await getDefaultSourcePath();
    final indexJs = File('$sourceDir/index.js');
    final indexMd5 = File('$sourceDir/index.js.md5');

    // 1) MD5 缓存命中检查（对标 NodeJSManager.m）
    if (await indexJs.exists() && await indexMd5.exists()) {
      try {
        final remoteMd5Resp = await http
            .get(Uri.parse('$normalizedUrl.md5'))
            .timeout(const Duration(seconds: 10));
        if (remoteMd5Resp.statusCode == 200) {
          final remoteMd5 = remoteMd5Resp.body.trim();
          final localMd5 = (await indexMd5.readAsString()).trim();
          if (remoteMd5.isNotEmpty && remoteMd5 == localMd5) {
            _log('✅ MD5 命中，使用缓存源');
            await _downloadExternalSourceConfig(normalizedUrl, sourceDir);
            final ok = await _startExternalNodeForSource(sourceDir);
            if (!ok) _lastLoadedUrl = previousUrl;
            return ok;
          }
        } else if (remoteMd5Resp.statusCode == 404) {
          _log('远端 MD5 404，使用缓存源');
          await _downloadExternalSourceConfig(normalizedUrl, sourceDir);
          final ok = await _startExternalNodeForSource(sourceDir);
          if (!ok) _lastLoadedUrl = previousUrl;
          return ok;
        }
      } catch (e) {
        _log('MD5 检查失败: $e');
      }
    }

    // 2) 下载主源
    try {
      _log('下载主源: $normalizedUrl');
      final resp = await http
          .get(Uri.parse(normalizedUrl))
          .timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) {
        _log('❌ 下载源失败: ${resp.statusCode}');
        _lastLoadedUrl = previousUrl;
        return false;
      }

      // 3) MD5 校验
      try {
        final md5Resp = await http
            .get(Uri.parse('$normalizedUrl.md5'))
            .timeout(const Duration(seconds: 10));
        if (md5Resp.statusCode == 200) {
          final expected = md5Resp.body.trim();
          final actual = crypto.md5.convert(resp.bodyBytes).toString();
          if (expected.isNotEmpty && expected != actual) {
            _log('❌ MD5 校验失败');
            _lastLoadedUrl = previousUrl;
            return false;
          }
          await Directory(sourceDir).create(recursive: true);
          await indexMd5.writeAsString(expected);
        }
      } catch (_) {}

      // 4) 写盘
      await Directory(sourceDir).create(recursive: true);
      await indexJs.writeAsBytes(resp.bodyBytes, flush: true);
      _log('✅ 源已保存到 $sourceDir');

      // 5) 下载可选的 index.config.js；缺失时生成空配置。
      await _downloadExternalSourceConfig(
        normalizedUrl,
        sourceDir,
        resetWhenUnavailable: true,
      );

      // 6) 使用 DsPlayer 兼容的 bootstrap 直接启动 CatVod 源。
      final ok = await _startExternalNodeForSource(sourceDir);
      if (!ok) _lastLoadedUrl = previousUrl;
      return ok;
    } catch (e) {
      _log('❌ 加载源异常: $e');
      _lastLoadedUrl = previousUrl;
      return false;
    }
  }

  Future<void> _downloadExternalSourceConfig(
    String normalizedSourceUrl,
    String sourceDir, {
    bool resetWhenUnavailable = false,
  }) async {
    final configFile = File(p.join(sourceDir, 'index.config.js'));
    final configMd5File = File(p.join(sourceDir, 'index.config.js.md5'));

    if (normalizedSourceUrl.endsWith('/index.js')) {
      final configUrl =
          '${normalizedSourceUrl.substring(0, normalizedSourceUrl.length - 8)}'
          'index.config.js';
      try {
        final response = await http
            .get(Uri.parse(configUrl))
            .timeout(const Duration(seconds: 60));
        if (response.statusCode == 200) {
          await configFile.writeAsBytes(response.bodyBytes, flush: true);
          try {
            final md5Response = await http
                .get(Uri.parse('$configUrl.md5'))
                .timeout(const Duration(seconds: 10));
            if (md5Response.statusCode == 200) {
              await configMd5File.writeAsString(
                md5Response.body.trim(),
                flush: true,
              );
            }
          } catch (_) {}
          _log('✅ index.config.js 已保存');
          return;
        }
        if (response.statusCode == 404 && resetWhenUnavailable) {
          if (await configFile.exists()) await configFile.delete();
          if (await configMd5File.exists()) await configMd5File.delete();
        }
      } catch (e) {
        _log('index.config.js 下载失败，使用现有配置: $e');
      }
    }

    if (!await configFile.exists()) {
      await configFile.writeAsString('module.exports = {};\n', flush: true);
      _log('未提供 index.config.js，已生成空配置');
    }
  }

  /// 崩溃后重启一次（受 _maxRestartPerSession 约束，结构上不可能循环）
  Future<void> _handleProcessCrashOnce() async {
    // 延迟 2 秒，给系统释放 Node 资源的时间
    await Future.delayed(const Duration(seconds: 2));

    // 延迟期间的多重保护
    if (_isShuttingDown) {
      _log('应用已关闭，取消重启');
      return;
    }
    if (_nodeProcess != null) {
      _log('延迟期间已有新进程启动，跳过本次重启');
      return;
    }
    if (_currentConfigType != 'catvod') {
      _log('已切离猫影视配置，取消重启');
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      return;
    }
    if (Platform.isAndroid &&
        await ServiceHostBridge.instance.consumeCatVodStopRequest()) {
      await ServiceHostBridge.instance.syncCatVod(active: false);
      _log('用户已从通知栏停止猫影视 Node，取消重启');
      return;
    }

    _log('🔄 开始重启 Node 子进程');
    try {
      await _initializeExternalNode();
    } catch (e) {
      _log('重启异常: $e');
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      return;
    }

    if (_isInitialized && _spiderPort > 0) {
      _log('✅ Node 重启成功');
      await _restoreSourceAfterRestart();
    } else {
      if (Platform.isAndroid) {
        await ServiceHostBridge.instance.syncCatVod(active: false);
      }
      _log('❌ Node 重启失败，本会话不再重试');
    }
  }

  /// 重启成功后恢复上次加载的源（静默，不刷新 UI）
  Future<void> _restoreSourceAfterRestart() async {
    if (_lastLoadedUrl == null || _lastLoadedUrl!.isEmpty) return;

    _log('🔄 重启后恢复 spider 状态');
    try {
      // bootstrap 已在启动时直接加载 index.js，这里只需恢复当前站点状态。
      await initSpider();
    } catch (e) {
      _log('恢复 spider 状态失败: $e');
    }
  }

  /// 诊断蜘蛛源（调试专用）
  Future<Map<String, dynamic>> diagnoseSpider() async {
    final result = <String, dynamic>{};
    result['spiderPort'] = _spiderPort;
    result['spiderApiBase'] = _spiderApiBase;
    result['currentSpiderKey'] = _currentSpiderKey;
    result['currentSpiderType'] = _currentSpiderType;

    if (_spiderPort <= 0) {
      result['error'] = 'spiderPort is 0';
      return Map<String, dynamic>.from(result);
    }

    // 辅助日志
    void _log(String msg) {
      // 如果有 CatVodLogService 则使用，否则 print
      try {
        final logService = Get.find<CatVodLogService>();
        logService.addLog('[诊断] $msg');
      } catch (_) {
        print('[诊断] $msg');
      }
    }

    final getPaths = <String>[];
    getPaths.add('/config');
    getPaths.add('/check');
    getPaths.add('/init');
    getPaths.add('/home');
    getPaths.add('/category');
    getPaths.add('/detail');
    getPaths.add('/search');
    getPaths.add('/play');
    getPaths.add('/live');
    getPaths.add('/website/config');
    getPaths.add('/website/home');
    getPaths.add('/website/category');
    if (_spiderApiBase.isNotEmpty) {
      getPaths.add('$_spiderApiBase/home');
      getPaths.add('$_spiderApiBase/category');
      getPaths.add('$_spiderApiBase/detail');
      getPaths.add('$_spiderApiBase/search');
      getPaths.add('$_spiderApiBase/init');
    }
    if (_currentSpiderKey.isNotEmpty) {
      getPaths.add('/$_currentSpiderKey/$_currentSpiderType/home');
      getPaths.add('/$_currentSpiderKey/$_currentSpiderType/category');
    }

    final queryParamPaths = <String>[
      '/?action=home',
      '/?action=config',
      '/?do=home',
      '/?m=home',
      '/api/home',
      '/api/config',
      '/api/v1/home',
      '/api/v1/config',
      '/spider/home',
      '/spider/config',
    ];

    result['=== GET Requests ==='] = null;
    for (final path in getPaths) {
      try {
        final url = 'http://127.0.0.1:$_spiderPort$path';
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 5));
        result['GET $path'] = <String, dynamic>{
          'status': response.statusCode,
          'body': response.body.length > 200
              ? response.body.substring(0, 200)
              : response.body,
        };
      } catch (e) {
        result['GET $path'] = <String, dynamic>{'error': e.toString()};
      }
    }

    result['=== Query Parameter Paths ==='] = null;
    for (final path in queryParamPaths) {
      try {
        final url = 'http://127.0.0.1:$_spiderPort$path';
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 5));
        result['GET $path'] = <String, dynamic>{
          'status': response.statusCode,
          'body': response.body.length > 200
              ? response.body.substring(0, 200)
              : response.body,
        };
      } catch (e) {
        result['GET $path'] = <String, dynamic>{'error': e.toString()};
      }
    }

    final postTests = <Map<String, dynamic>>[
      {'path': '/home', 'body': <String, dynamic>{}},
      {'path': '/init', 'body': <String, dynamic>{}},
      {
        'path': '/category',
        'body': <String, dynamic>{'id': 'test', 'page': 1},
      },
      {
        'path': '/detail',
        'body': <String, dynamic>{'id': 'test'},
      },
      {
        'path': '/search',
        'body': <String, dynamic>{'wd': 'test', 'page': 1},
      },
      {
        'path': '/play',
        'body': <String, dynamic>{'flag': 'test', 'id': 'test'},
      },
    ];

    result['=== POST Requests (root) ==='] = null;
    for (final test in postTests) {
      final path = test['path'] as String;
      final body = test['body'] as Map<String, dynamic>;
      try {
        final url = 'http://127.0.0.1:$_spiderPort$path';
        final response = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 5));
        result['POST $path'] = <String, dynamic>{
          'status': response.statusCode,
          'body': response.body.length > 200
              ? response.body.substring(0, 200)
              : response.body,
        };
      } catch (e) {
        result['POST $path'] = <String, dynamic>{'error': e.toString()};
      }
    }

    if (_spiderApiBase.isNotEmpty) {
      result['=== POST Requests (with prefix) ==='] = null;
      for (final test in postTests) {
        final path = test['path'] as String;
        final body = test['body'] as Map<String, dynamic>;
        final fullPath = '$_spiderApiBase$path';
        try {
          final url = 'http://127.0.0.1:$_spiderPort$fullPath';
          final response = await http
              .post(
                Uri.parse(url),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode(body),
              )
              .timeout(const Duration(seconds: 5));
          result['POST $fullPath'] = <String, dynamic>{
            'status': response.statusCode,
            'body': response.body.length > 200
                ? response.body.substring(0, 200)
                : response.body,
          };
        } catch (e) {
          result['POST $fullPath'] = <String, dynamic>{'error': e.toString()};
        }
      }

      // 完整工作流测试
      result['=== Full Workflow Test ==='] = null;
      try {
        final fullBase = '$_spiderApiBase';

        // 1. 初始化
        final initUrl = 'http://127.0.0.1:$_spiderPort$fullBase/init';
        await http
            .post(
              Uri.parse(initUrl),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({}),
            )
            .timeout(const Duration(seconds: 5));

        // 2. 搜索
        final searchUrl = 'http://127.0.0.1:$_spiderPort$fullBase/search';
        final searchResp = await http
            .post(
              Uri.parse(searchUrl),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'wd': '电影', 'page': 1}),
            )
            .timeout(const Duration(seconds: 5));
        result['[Step1] Search'] = {
          'status': searchResp.statusCode,
          'body': searchResp.body.length > 300
              ? searchResp.body.substring(0, 300)
              : searchResp.body,
        };

        if (searchResp.statusCode == 200) {
          final searchData = jsonDecode(searchResp.body);
          final list = searchData['list'] as List? ?? [];

          if (list.isNotEmpty) {
            final vodId = list[0]['vod_id']?.toString() ?? '';
            result['[Step1a] Got vod_id'] = vodId;

            // 3. 详情
            final detailUrl = 'http://127.0.0.1:$_spiderPort$fullBase/detail';
            final detailResp = await http
                .post(
                  Uri.parse(detailUrl),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({'id': vodId}),
                )
                .timeout(const Duration(seconds: 5));
            result['[Step2] Detail'] = {
              'status': detailResp.statusCode,
              'body': detailResp.body.length > 500
                  ? detailResp.body.substring(0, 500)
                  : detailResp.body,
            };

            if (detailResp.statusCode == 200) {
              final detailData = jsonDecode(detailResp.body);
              final detailList = detailData['list'] as List? ?? [];

              if (detailList.isNotEmpty) {
                final vod = detailList[0];
                final vodPlayFrom = vod['vod_play_from']?.toString() ?? '';
                final vodPlayUrl = vod['vod_play_url']?.toString() ?? '';

                result['[Step2a] vod_play_from'] = vodPlayFrom;
                result['[Step2b] vod_play_url'] = vodPlayUrl.length > 200
                    ? '${vodPlayUrl.substring(0, 200)}...'
                    : vodPlayUrl;

                if (vodPlayFrom.isNotEmpty && vodPlayUrl.isNotEmpty) {
                  final froms = vodPlayFrom.split('\$\$\$');
                  final urls = vodPlayUrl.split('\$\$\$');

                  if (froms.isNotEmpty && urls.isNotEmpty) {
                    final flag = froms[0];
                    final firstSource = urls[0].split('#')[0];
                    final parts = firstSource.split('\$');

                    String? playId;
                    if (parts.length >= 2) {
                      playId = parts[1];
                    } else {
                      playId = firstSource;
                    }

                    result['[Step3] Play Input'] = {'flag': flag, 'id': playId};

                    final playUrl =
                        'http://127.0.0.1:$_spiderPort$fullBase/play';
                    final playResp = await http
                        .post(
                          Uri.parse(playUrl),
                          headers: {'Content-Type': 'application/json'},
                          body: jsonEncode({'flag': flag, 'id': playId}),
                        )
                        .timeout(const Duration(seconds: 5));
                    result['[Step3] Play Response'] = {
                      'status': playResp.statusCode,
                      'body': playResp.body.length > 200
                          ? playResp.body.substring(0, 200)
                          : playResp.body,
                    };
                  }
                }
              }
            }
          }
        }
      } catch (e, stackTrace) {
        result['Workflow Test Error'] = {
          'error': e.toString(),
          'stack': stackTrace.toString(),
        };
      }
    }

    return Map<String, dynamic>.from(result);
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.onClose();
  }
}
