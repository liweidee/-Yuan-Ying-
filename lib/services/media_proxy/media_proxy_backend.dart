import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:synchronized/synchronized.dart';

import 'package:yuanying/modules/plugin_center/models/installed_plugin.dart';
import 'package:yuanying/modules/plugin_center/models/service_config.dart';
import 'package:yuanying/modules/plugin_center/services/install_manager.dart';
import 'package:yuanying/modules/plugin_center/services/runtime_executable_resolver.dart';
import 'package:yuanying/modules/plugin_center/services/service_manager.dart';
import 'package:yuanying/services/media_proxy/media_proxy_server.dart';
import 'package:yuanying/services/system_log_service.dart';
import 'package:yuanying/utils/storage.dart';

enum MediaProxyBackendKind { builtin, plugin }

/// MediaProxy 的统一后端选择器。
///
/// Android / Windows 优先使用插件化 Go 代理；插件不可用或启动失败时回退
/// 到内置 Dart 代理。其他平台继续只使用内置代理。
class MediaProxyBackend {
  MediaProxyBackend._();

  static final instance = MediaProxyBackend._();
  static const preferredPort = 5575;
  static const _authStorageKey = 'mediaProxyBackendAuth';

  MediaProxyServer? _builtin;
  String? _pluginServiceId;
  String? _sessionAuth;
  String _auth = '';
  int _port = preferredPort;
  MediaProxyBackendKind _kind = MediaProxyBackendKind.builtin;
  Future<void>? _starting;
  final Lock _lifecycleLock = Lock();
  StreamSubscription<ServiceEvent>? _pluginEventSub;

  MediaProxyBackendKind get kind => _kind;
  int get port => _port;
  String get auth => _auth;
  bool get usesPlugin => _kind == MediaProxyBackendKind.plugin;

  static Uri? _parseLocalMediaProxyUri(String url, {int? activePort}) {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme != 'http' ||
          (uri.host != '127.0.0.1' &&
              uri.host != 'localhost' &&
              uri.host != '::1')) {
        return null;
      }
      if (!const {
        '/',
        '/proxy',
        '/webResource',
        '/mediaProxy',
      }.contains(uri.path)) {
        return null;
      }

      // AdBlockProxy 也使用本机 /proxy，但不会带以下 mediaProxy 参数。
      final query = uri.queryParameters;
      final hasMediaProxyMarker =
          uri.port == preferredPort ||
          uri.port == activePort ||
          uri.path != '/proxy' ||
          const {
            'thread',
            'chunkSize',
            'size',
            'header',
            'headers',
            'auth',
          }.any(query.containsKey);
      return hasMediaProxyMarker ? uri : null;
    } catch (_) {
      return null;
    }
  }

  /// 为源脚本生成的本地代理 URL 补齐插件鉴权。
  ///
  /// DRPY 盘源普遍硬编码 127.0.0.1:5575，但不携带 auth。
  String authorizeLocalUrl(String url) {
    return authorizeLocalProxyUrl(url, port: _port, auth: _auth);
  }

  @visibleForTesting
  static String authorizeLocalProxyUrl(
    String url, {
    required int port,
    required String auth,
  }) {
    if (url.isEmpty || auth.isEmpty) return url;
    try {
      final uri = _parseLocalMediaProxyUri(url, activePort: port);
      if (uri == null) return url;
      final query = Map<String, String>.from(uri.queryParameters)
        ..['auth'] = auth;
      return uri.replace(port: port, queryParameters: query).toString();
    } catch (_) {
      return url;
    }
  }

  bool get isRunning {
    if (usesPlugin) {
      final serviceId = _pluginServiceId;
      return serviceId != null &&
          ServiceManager.instance.getStatus(serviceId) == ServiceStatus.running;
    }
    return _builtin?.isRunning ?? false;
  }

  Future<void> start() {
    final pending = _starting;
    if (pending != null) return pending;
    final task = _lifecycleLock.synchronized(_startInternal);
    _starting = task;
    return task.whenComplete(() {
      if (identical(_starting, task)) _starting = null;
    });
  }

  Future<void> restart() {
    return _lifecycleLock.synchronized(() async {
      await _stopInternal();
      await _startInternal();
    });
  }

  /// 停止插件实现并立即切到内置代理。
  ///
  /// 供插件卡“停止服务”使用：媒体代理本身仍需可用，只停插件进程。
  Future<void> fallbackToBuiltin() {
    return _lifecycleLock.synchronized(() async {
      await _stopInternal();
      await _startBuiltin();
    });
  }

  Future<void> stop() {
    return _lifecycleLock.synchronized(_stopInternal);
  }

  Future<void> _stopInternal() async {
    final pluginServiceId = _pluginServiceId;
    _pluginServiceId = null;
    await _pluginEventSub?.cancel();
    _pluginEventSub = null;
    if (pluginServiceId != null) {
      try {
        await ServiceManager.instance.stop(pluginServiceId);
      } catch (e) {
        debugPrint('[MediaProxyBackend] 停止插件代理失败: $e');
      }
    }
    final builtin = _builtin;
    _builtin = null;
    if (builtin != null) {
      try {
        await builtin.stop();
      } catch (e) {
        debugPrint('[MediaProxyBackend] 停止内置代理失败: $e');
      }
    }
    _kind = MediaProxyBackendKind.builtin;
    _auth = '';
  }

  Future<void> _startInternal() async {
    if (isRunning) return;
    await _stopInternal();

    if (Platform.isAndroid || Platform.isWindows) {
      try {
        if (await _startPlugin()) return;
      } catch (e) {
        _log('插件代理启动失败，回退内置代理: $e');
      }
    }
    await _startBuiltin();
  }

  bool get _pluginSupported => Platform.isAndroid || Platform.isWindows;

  String get _pluginId => Platform.isWindows ? 'mediaProxy-win' : 'mediaProxy';

  String get _currentPluginServiceId => 'svc-binary-$_pluginId';

  Future<bool> _startPlugin() async {
    if (!_pluginSupported) return false;
    final plugin = InstallManager.instance.findInstalled(_pluginId);
    if (plugin == null || !plugin.enabled) return false;

    final executable = _resolveExecutable(plugin);
    if (executable == null) {
      _log('插件缺少可执行文件: $_pluginId');
      return false;
    }

    final serviceManager = ServiceManager.instance;
    final existing = serviceManager.find(_currentPluginServiceId);
    final configuredPort = existing?.port;
    final port =
        configuredPort != null && configuredPort > 0 && configuredPort <= 65535
        ? configuredPort
        : preferredPort;
    var status = serviceManager.getStatus(_currentPluginServiceId);
    if (status == ServiceStatus.starting) {
      await serviceManager.start(_currentPluginServiceId);
      status = serviceManager.getStatus(_currentPluginServiceId);
    }
    final wasRunning = status == ServiceStatus.running;
    // 鉴权令牌在插件/内置后端之间保持不变，避免切换实现后已打开的
    // Web Tab 因 ENV 中的旧令牌失效。
    final auth = await _accessToken();
    final args = _normalizeArgs(existing?.args ?? const [], port, auth);
    await _syncPluginUiPort(plugin, port);

    final executableUnchanged =
        existing?.executable == null || existing?.executable == executable;
    if (wasRunning &&
        existing != null &&
        existing.port == port &&
        executableUnchanged &&
        _sameArgs(existing.args, args)) {
      await _activatePlugin(port, auth);
      return true;
    }

    if (wasRunning) {
      await serviceManager.stop(_currentPluginServiceId);
    }

    final config = ServiceConfig(
      id: _currentPluginServiceId,
      name: existing?.name ?? '媒体代理服务',
      port: port,
      runtime: _pluginId,
      args: args,
      cwd: plugin.installPath,
      autostart: existing?.autostart ?? false,
      keepForeground: existing?.keepForeground ?? false,
      env: existing?.env ?? const {},
      maxRestart: existing?.maxRestart ?? 1,
      executable: executable,
      healthType: 'http',
      healthPath: '/',
      pidFile: existing?.pidFile,
      packageRoot: existing?.packageRoot,
      packagePluginId: existing?.packagePluginId,
      packageVersion: existing?.packageVersion,
      packageIdentitySource: existing?.packageIdentitySource,
    );

    await serviceManager.addOrUpdate(config);
    await serviceManager.start(_currentPluginServiceId);
    if (serviceManager.getStatus(_currentPluginServiceId) !=
        ServiceStatus.running) {
      return false;
    }

    await _activatePlugin(port, auth);
    return true;
  }

  Future<void> _activatePlugin(int port, String auth) async {
    _kind = MediaProxyBackendKind.plugin;
    _pluginServiceId = _currentPluginServiceId;
    _port = port;
    _auth = auth;
    await _pluginEventSub?.cancel();
    _pluginEventSub = ServiceManager.instance.onEvent.listen((event) {
      if (event.serviceId != _pluginServiceId) return;
      if (event.type != ServiceEventType.stopped &&
          event.type != ServiceEventType.failed &&
          event.type != ServiceEventType.portTimeout &&
          event.type != ServiceEventType.abnormalExit &&
          event.type != ServiceEventType.restartFailed) {
        return;
      }
      unawaited(_fallbackAfterPluginStopped(event.serviceId));
    });
    _log('使用插件代理: port=$port');
  }

  Future<void> _fallbackAfterPluginStopped(String serviceId) async {
    if (_pluginServiceId != serviceId) return;
    _log('插件代理已停止，切换到内置代理');
    try {
      await fallbackToBuiltin();
    } catch (e) {
      _log('插件代理停止后回退内置代理失败: $e');
    }
  }

  Future<void> _startBuiltin() async {
    final auth = await _accessToken();
    final configuredPort = ServiceManager.instance
        .find(_currentPluginServiceId)
        ?.port;
    final port =
        configuredPort != null && configuredPort > 0 && configuredPort <= 65535
        ? configuredPort
        : preferredPort;
    final plugin = InstallManager.instance.findInstalled(_pluginId);
    if (plugin != null) {
      await _syncPluginUiPort(plugin, port);
    }
    final server = MediaProxyServer(port: port, log: _log);
    await server.start();
    _builtin = server;
    _kind = MediaProxyBackendKind.builtin;
    _pluginServiceId = null;
    _port = server.actualPort;
    _auth = auth;
    _log('使用内置代理: port=$_port');
  }

  String? _resolveExecutable(InstalledPlugin plugin) {
    final pluginJson = File(p.join(plugin.installPath, 'plugin.json'));
    if (pluginJson.existsSync()) {
      try {
        final json =
            jsonDecode(pluginJson.readAsStringSync()) as Map<String, dynamic>;
        final binaries = json['binaries'];
        final platformKey = Platform.isWindows ? 'win32' : 'android';
        final relative = binaries is Map ? binaries[platformKey] : null;
        if (relative is String && relative.isNotEmpty) {
          return RuntimeExecutableResolver.find(
            installPath: plugin.installPath,
            declaredPath: relative,
          );
        }
      } catch (_) {}
    }
    return null;
  }

  Future<String> _accessToken() async {
    final cached = _sessionAuth;
    if (cached != null) return cached;
    try {
      final stored = GStorage.getSetting<String>(_authStorageKey);
      if (stored != null && stored.length >= 24) {
        _sessionAuth = stored;
        return stored;
      }
    } catch (e) {
      _log('读取媒体代理令牌失败，使用会话令牌: $e');
    }
    final random = Random.secure();
    final token = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _sessionAuth = token;
    try {
      await GStorage.setSetting(_authStorageKey, token);
    } catch (e) {
      _log('保存媒体代理令牌失败，仅本会话使用: $e');
    }
    return token;
  }

  List<String> _normalizeArgs(List<String> source, int port, String auth) {
    final rest = <String>[];
    for (var i = 0; i < source.length; i++) {
      final arg = source[i];
      if (arg == '-port' || arg == '-auth') {
        i++;
        continue;
      }
      if (arg.startsWith('-port=') || arg.startsWith('-auth=')) continue;
      rest.add(arg);
    }
    return ['-port', '$port', '-auth', auth, ...rest];
  }

  Future<void> _syncPluginUiPort(
    InstalledPlugin plugin,
    int port,
  ) async {
    try {
      final latest = InstallManager.instance.findInstalled(plugin.id) ?? plugin;
      final extras = Map<String, dynamic>.from(latest.extras);
      final oldPort = extras['binaryServicePort'];
      final portChanged = oldPort is! num || oldPort.toInt() != port;

      var argsChanged = false;
      final rawArgs = extras['binaryServiceArgs'];
      if (rawArgs is List) {
        final rest = <String>[];
        for (var i = 0; i < rawArgs.length; i++) {
          final arg = rawArgs[i].toString();
          if (arg == '-port' || arg == '-auth') {
            i++;
            continue;
          }
          if (arg.startsWith('-port=') || arg.startsWith('-auth=')) continue;
          rest.add(arg);
        }
        final normalizedArgs = ['-port', '$port', ...rest];
        if (!listEquals(
          normalizedArgs,
          rawArgs.map((e) => e.toString()).toList(),
        )) {
          extras['binaryServiceArgs'] = normalizedArgs;
          argsChanged = true;
        }
      }

      if (!portChanged && !argsChanged) return;
      extras['binaryServicePort'] = port;
      await InstallManager.instance.updateExtras(plugin.id, extras);
    } catch (e) {
      _log('同步插件端口配置失败: $e');
    }
  }

  bool _sameArgs(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  void _log(String message) {
    debugPrint('[MediaProxyBackend] $message');
    if (Get.isRegistered<SystemLogService>()) {
      Get.find<SystemLogService>().info('[MediaProxyBackend] $message');
    }
  }
}
