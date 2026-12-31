import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:qjs_ultra/qjs_ultra.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_proxy_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/t4/services/qjs_hiker_runtime_js.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

@visibleForTesting
bool hikerUsesFlutterJsBackend({
  required bool isWindows,
  required bool isAndroid,
  required bool isIOS,
  required bool isMacOS,
}) {
  if (isWindows || isAndroid) return false;
  return isIOS || isMacOS;
}

@visibleForTesting
bool hikerRequiresQjsPlugin({
  required bool isWindows,
  required bool isAndroid,
  required bool isIOS,
  required bool isMacOS,
  required bool qjsSupported,
  String? engineOverride,
  String? libraryPathOverride,
}) {
  final normalizedOverride = engineOverride?.trim().toLowerCase();
  final useFlutterJs =
      normalizedOverride != null && normalizedOverride.isNotEmpty
      ? normalizedOverride == 'flutter_js'
      : hikerUsesFlutterJsBackend(
          isWindows: isWindows,
          isAndroid: isAndroid,
          isIOS: isIOS,
          isMacOS: isMacOS,
        );
  if (useFlutterJs || !qjsSupported) return false;
  return (libraryPathOverride?.trim() ?? '').isEmpty;
}

typedef HikerProgressiveResultHandler =
    FutureOr<Object?> Function(Object? value, HikerExecutionContext context);
typedef HikerPageLoadingHandler =
    FutureOr<Object?> Function(
      String method,
      List<dynamic> args,
      HikerExecutionContext context,
    );

class HikerRuntimeService {
  HikerRuntimeService(
    this.store, {
    this.libraryPathOverride,
    this.selectFileOverride,
    this.activityStore,
    this.runtimeEngineOverride,
    this.uiActionHandler,
    this.progressiveResultHandler,
    this.resultSnapshotHandler,
    this.pageLoadingHandler,
    this.loadingOwner,
    this.isUiVisible,
    this.dioOverride,
  }) {
    final grants = store.settingsBox.get(
      HikerStorageKeys.externalFileGrantsKey,
    );
    if (grants is List) {
      _approvedExternalPaths.addAll(
        grants
            .map((value) => value.toString())
            .where(
              (value) => value.trim().isNotEmpty,
            ),
      );
    }
  }

  final HikerRuleStore store;
  final String? libraryPathOverride;
  final Future<String?> Function(String fileType, int pattern)?
  selectFileOverride;
  final HikerContentActivityStore? activityStore;
  final String? runtimeEngineOverride;
  final HikerHostUiAction? uiActionHandler;
  HikerProgressiveResultHandler? progressiveResultHandler;
  HikerProgressiveResultHandler? resultSnapshotHandler;
  HikerPageLoadingHandler? pageLoadingHandler;
  final String? loadingOwner;
  final bool Function()? isUiVisible;
  final Dio? dioOverride;

  /// 页面/测试注入的插件状态读取器；为空时读取真实插件中心状态。
  QjsPluginState Function()? qjsPluginStateProvider;

  /// 当前运行时是否实际依赖插件中心提供的 QJS 动态库。
  bool get requiresQjsPlugin => hikerRequiresQjsPlugin(
    isWindows: Platform.isWindows,
    isAndroid: Platform.isAndroid,
    isIOS: Platform.isIOS,
    isMacOS: Platform.isMacOS,
    qjsSupported: QjsPlatformHelper.isSupported,
    engineOverride: runtimeEngineOverride,
    libraryPathOverride: libraryPathOverride,
  );

  QjsPluginState get qjsPluginState => !requiresQjsPlugin
      ? QjsPluginState.ready
      : (qjsPluginStateProvider?.call() ?? QjsPlatformHelper.pluginState);

  bool get isQjsPluginReady => qjsPluginState == QjsPluginState.ready;

  final Set<String> _approvedExternalPaths = <String>{};
  String? _hikerUrlSource;
  String? _pluginSource;
  String? _javaShimSource;
  String? _cryptoJsSource;
  String? _hikerPopSource;
  String? _cheerioSource;
  final Map<String, Map<String, List<_HikerListener>>> _listeners = {};
  final Map<String, _HikerTask> _tasks = {};

  void clearListeners(String callbackKey) {
    _listeners.remove(callbackKey);
    final prefix = '$callbackKey\u0000';
    for (final entry in _tasks.entries.toList()) {
      if (entry.key.startsWith(prefix)) {
        entry.value.timer.cancel();
        _tasks.remove(entry.key);
      }
    }
  }

  Future<List<HikerExecutionResult>> emitListeners(
    String callbackKey,
    String event, {
    String input = '',
  }) async {
    final listeners = _listeners[callbackKey]?[event];
    if (listeners == null || listeners.isEmpty) return const [];
    final results = <HikerExecutionResult>[];
    for (final listener in List<_HikerListener>.of(listeners)) {
      results.add(
        await execute(
          listener.context.copyWith(
            type: HikerExecutionType.eval,
            input: input,
            callbackKey: callbackKey,
            scriptOverride: _listenerScript(listener.source, input),
          ),
        ),
      );
    }
    return results;
  }

  Future<HikerExecutionResult> execute(
    HikerExecutionContext context,
  ) async {
    final nullableOverride = runtimeEngineOverride?.trim().toLowerCase();
    final useFlutterJs = nullableOverride != null && nullableOverride.isNotEmpty
        ? nullableOverride == 'flutter_js'
        : hikerUsesFlutterJsBackend(
            isWindows: Platform.isWindows,
            isAndroid: Platform.isAndroid,
            isIOS: Platform.isIOS,
            isMacOS: Platform.isMacOS,
          );
    if (!Platform.isWindows &&
        !Platform.isAndroid &&
        !Platform.isIOS &&
        !Platform.isMacOS) {
      return const HikerExecutionResult(
        error: '当前平台尚未启用 Hiker JavaScript 后端',
      );
    }
    if (requiresQjsPlugin) {
      final state = qjsPluginState;
      if (state != QjsPluginState.ready) {
        return HikerExecutionResult(
          error: QjsPlatformHelper.messageForState(state),
        );
      }
    }
    final libraryPath = useFlutterJs ? '' : await _resolveLibraryPath();
    final sources = await _loadSources();
    final cheerioSource = useFlutterJs ? await _loadCheerioSource() : '';
    final program = HikerScriptBuilder.build(context);
    final callbackKey = context.callbackKey.trim();
    final bridge = await HikerHostBridge.open(
      store,
      context.rule.title,
      dio: dioOverride,
      onListener: callbackKey.isEmpty
          ? null
          : (event, source) {
              _listeners
                  .putIfAbsent(callbackKey, () => {})
                  .putIfAbsent(event, () => [])
                ..removeWhere(
                  (listener) =>
                      listener.source == source &&
                      listener.context.url == context.url &&
                      listener.context.page?.path == context.page?.path,
                )
                ..add(_HikerListener(context, source));
            },
      onRegisterTask: callbackKey.isEmpty
          ? null
          : (id, intervalMs, source) {
              _registerTask(
                callbackKey,
                context,
                id,
                intervalMs,
                source,
              );
            },
      onUnregisterTask: callbackKey.isEmpty
          ? null
          : (id) => _unregisterTask(callbackKey, id),
      onStartProxyServer: (source) => _startProxyServer(context, source),
      onSelectFile: selectFileOverride,
      onUiAction: (method, args) async {
        if (method == 'hikerPagePreResult') {
          final handler = progressiveResultHandler;
          if (handler == null) return null;
          return handler(args.isEmpty ? null : args.first, context);
        }
        if (method == 'hikerPageResultSnapshot') {
          final handler = resultSnapshotHandler;
          if (handler == null) return null;
          return handler(args.isEmpty ? null : args.first, context);
        }
        if (method == 'showLoading' || method == 'hideLoading') {
          final handler = pageLoadingHandler;
          return handler == null ? null : handler(method, args, context);
        }
        final handler = uiActionHandler;
        return handler == null ? null : handler(method, args);
      },
      loadingOwner: loadingOwner,
      isUiVisible: isUiVisible,
      activityStore: activityStore,
      approvedExternalPaths: _approvedExternalPaths,
      hikerUrlSource: sources.$1,
      lazyPluginSource: sources.$2,
      cryptoJsSource: sources.$4,
      hikerPopSource: sources.$5,
    );
    final hostPort = bridge.port;
    final hostToken = bridge.token;
    try {
      // 海阔在执行搜索解析脚本前总会请求 search_url，再运行脚本；不能仅
      // 根据脚本正文是否直接出现 getResCode 来决定是否预取，因为公共模块
      // 或动态 eval 也可能读取 getResCode()。
      if (program.usesResponseBody ||
          context.type == HikerExecutionType.search) {
        final prefetchUrl = _prefetchUrl(program.resolvedUrl);
        if (prefetchUrl != null) {
          final ruleHeaders = HikerUrlCodec.parseRequest(
            context.rule.url,
          ).headers;
          final prefetched = await bridge.prefetch(
            prefetchUrl,
            defaultHeaders: ruleHeaders,
            userAgent: _prefetchUserAgent(context.rule.ua),
          );
          if (prefetched.needsHtmlFallback) {
            try {
              final html = await HikerWebViewRunner.fetchCode(
                prefetchUrl,
                headers: prefetched.headers,
                userAgent: _headerValue(
                  prefetched.headers,
                  'user-agent',
                ),
                timeout: const Duration(seconds: 20),
              );
              if (html.trim().isNotEmpty) {
                bridge.replacePrefetchedResponse(html);
              }
            } catch (_) {
              // Some embedded/test hosts have no WebView platform. The
              // original HTTP response remains available in that case.
            }
          }
        }
      }
      final result = await _runHikerIsolate({
        'libraryPath': libraryPath,
        'engine': useFlutterJs ? 'flutter_js' : 'qjs_ultra',
        'hostPort': hostPort,
        'hostToken': hostToken,
        'allFunctionsPrelude': program.allFunctionsPrelude,
        'beforeRulePrelude': program.beforeRulePrelude,
        'rulePrelude': program.rulePrelude,
        'latePrelude': program.latePrelude,
        'userScript': program.body,
        'hikerUrl': sources.$1,
        'plugin': sources.$2,
        'javaShim': sources.$3,
        'cheerioSource': cheerioSource,
      });
      final decoded = jsonDecode(result) as Map<String, dynamic>;
      final output = decoded['output'];
      if (output is! Map) {
        return HikerExecutionResult(
          error: 'Hiker 运行时没有返回结果',
          warnings: [...bridge.warnings],
        );
      }
      final data = output['result'];
      final rawData = data is Map ? data['data'] : data;
      final outputError = output['error']?.toString();
      final debugLine = decoded['debugLine']?.toString();
      final runtimeWarnings = decoded['warnings'] is List
          ? (decoded['warnings'] as List).map((e) => e.toString()).toList()
          : const <String>[];
      final allWarnings = [...bridge.warnings, ...runtimeWarnings];
      return HikerExecutionResult(
        rawResult: data,
        items: HikerItem.parseMany(rawData),
        pageTitle: output['pageTitle']?.toString() ?? '',
        pagePic: output['pagePic']?.toString() ?? '',
        actionUrl: output['actionUrl']?.toString().trim().isNotEmpty == true
            ? output['actionUrl'].toString()
            : bridge.actionUrl.trim().isEmpty
            ? null
            : bridge.actionUrl,
        error: outputError == null
            ? null
            : [
                outputError,
                if (debugLine != null) '出错脚本行：$debugLine',
                if (allWarnings.isNotEmpty) ...allWarnings,
              ].join('\n'),
        warnings: allWarnings,
        resultSet: output['resultSet'] == true,
        itemsMutated: output['itemsMutated'] == true,
        refreshRequested: output['refreshRequested'] == true,
        refreshFromSelector: output['refreshFromSelector'] == true,
      );
    } catch (error) {
      return HikerExecutionResult(
        error: '小程序执行失败：$error',
        warnings: [...bridge.warnings],
      );
    } finally {
      await bridge.close();
    }
  }

  Future<String> _resolveLibraryPath() async {
    final override = libraryPathOverride;
    if (override != null && override.isNotEmpty) return override;
    final error = QjsPlatformHelper.checkPluginUsable();
    if (error != null) throw StateError(error);
    return QjsPlatformHelper.requireLibraryPath();
  }

  void _registerTask(
    String callbackKey,
    HikerExecutionContext context,
    String id,
    int intervalMs,
    String source,
  ) {
    final key = '$callbackKey\u0000$id';
    _tasks.remove(key)?.timer.cancel();
    final duration = Duration(
      milliseconds: intervalMs < 500 ? 500 : intervalMs,
    );
    late final _HikerTask task;
    task = _HikerTask(
      context,
      source,
      Timer.periodic(duration, (_) async {
        if (task.running) return;
        task.running = true;
        try {
          final result = await execute(
            context.copyWith(
              type: HikerExecutionType.eval,
              input: id,
              callbackKey: callbackKey,
              scriptOverride: _listenerScript(source, id),
            ),
          );
          if (result.error != null) _unregisterTask(callbackKey, id);
        } catch (_) {
          _unregisterTask(callbackKey, id);
        } finally {
          task.running = false;
        }
      }),
    );
    _tasks[key] = task;
  }

  void _unregisterTask(String callbackKey, String id) {
    _tasks.remove('$callbackKey\u0000$id')?.timer.cancel();
  }

  Future<String> _startProxyServer(
    HikerExecutionContext context,
    String source,
  ) {
    if (source.trim().isEmpty) {
      return HikerProxyService.instance.start();
    }
    return HikerProxyService.instance.start(
      transform: (requestUri) async {
        final result = await execute(
          context.copyWith(
            type: HikerExecutionType.eval,
            url: requestUri.toString(),
            params: Map<String, dynamic>.from(requestUri.queryParameters),
            input: requestUri.path,
            scriptOverride: source,
          ),
        );
        final error = result.error;
        if (error != null) throw StateError(error);
        return result.rawResult;
      },
    );
  }

  Future<(String, String, String, String, String)> _loadSources() async {
    _hikerUrlSource ??= await rootBundle.loadString(
      'assets/hiker/Hikerurl.compat.js',
    );
    _pluginSource ??= await rootBundle.loadString('assets/hiker/plugin.js');
    _javaShimSource ??=
        '${await rootBundle.loadString(
          'assets/hiker/java_shim.js',
        )}\n${await rootBundle.loadString(
          'assets/hiker/e4x_shim.js',
        )}\n${await rootBundle.loadString(
          'assets/hiker/web_compat.js',
        )}\n${await rootBundle.loadString(
          'assets/hiker/regexp_compat.js',
        )}';
    _cryptoJsSource ??= await rootBundle.loadString(
      'assets/hiker/cryptojs.compat.js',
    );
    _hikerPopSource ??= await rootBundle.loadString(
      'assets/hiker/hiker_pop.compat.js',
    );
    return (
      _hikerUrlSource!,
      _pluginSource!,
      _javaShimSource!,
      _cryptoJsSource!,
      _hikerPopSource!,
    );
  }

  Future<String> _loadCheerioSource() async {
    return _cheerioSource ??= await rootBundle.loadString(
      'assets/js/lib/cheerio.min.js',
    );
  }
}

const _flutterJsDomPrelude = r'''
(function() {
  if (typeof globalThis.window === 'undefined') globalThis.window = globalThis;
  if (typeof globalThis.self === 'undefined') globalThis.self = globalThis;
  if (typeof globalThis.navigator === 'undefined') {
    globalThis.navigator = {
      userAgent: 'Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36',
      platform: 'flutter_js',
      language: 'zh-CN'
    };
  }
  if (typeof globalThis.document === 'undefined') {
    globalThis.document = {
      createElement: function() {
        return {
          style: {},
          setAttribute: function() {},
          appendChild: function() {},
          innerHTML: ''
        };
      },
      currentScript: { src: '' },
      addEventListener: function() {},
      removeEventListener: function() {},
      getElementsByTagName: function() { return []; },
      querySelector: function() { return null; },
      querySelectorAll: function() { return []; },
      body: { appendChild: function() {}, removeChild: function() {} }
    };
  }
})();
''';

const _flutterJsHostBridgePrelude = r'''
var __hikerTimerSequence = 0;
var __hikerTimers = {};
var __hikerNativeSetTimeout = globalThis.setTimeout;
globalThis.setTimeout = function(callback, delay) {
  var id = ++__hikerTimerSequence;
  __hikerTimers[id] = { interval: 0, callback: callback };
  __hikerNativeSetTimeout(function() {
    var timer = __hikerTimers[id];
    if (!timer) return;
    if (!timer.interval) delete __hikerTimers[id];
    try {
      timer.callback();
    } finally {
      if (timer.interval) {
        __hikerTimers[id] = timer;
        globalThis.setTimeout(timer.callback, timer.interval);
      }
    }
  }, delay || 0);
  return id;
};
globalThis.clearTimeout = function(id) {
  delete __hikerTimers[id];
};
globalThis.setInterval = function(callback, delay) {
  var id = ++__hikerTimerSequence;
  __hikerTimers[id] = {
    interval: Math.max(1, Number(delay || 0)),
    callback: callback
  };
  function run() {
    var timer = __hikerTimers[id];
    if (!timer) return;
    __hikerNativeSetTimeout(function() {
      if (!__hikerTimers[id]) return;
      try {
        timer.callback();
      } finally {
        run();
      }
    }, timer.interval);
  }
  run();
  return id;
};
globalThis.clearInterval = globalThis.clearTimeout;
function __hikerHostBridge(name, args) {
  var response = sendMessage(
    'HikerHostBridge',
    JSON.stringify([String(name || ''), args || []])
  );
  if (!response || response.ok !== true) {
    throw new Error(
      (name ? name + ': ' : '') +
      (response && response.error || 'Hiker host bridge failed')
    );
  }
  return response.result;
}
''';

Future<String> _runHikerIsolate(Map<String, dynamic> payload) {
  return Isolate.run(() => _runScriptWorker(payload));
}

Future<String> _runScriptWorker(Map<String, dynamic> payload) async {
  final useFlutterJs = payload['engine'] == 'flutter_js';
  final quickEngine = useFlutterJs
      ? null
      : QuickjsEngine.createWith(
          const JsEngineConfig(
            stackSize: 1024 * 1024,
            memoryLimit: 192 * 1024 * 1024,
            timeoutMs: 90 * 1000,
          ),
          libPath: payload['libraryPath'] as String,
        );
  final flutterEngine = useFlutterJs ? getJavascriptRuntime(xhr: false) : null;
  final hostPort = payload['hostPort'] as int;
  final hostToken = payload['hostToken'] as String;
  final warnings = <String>[];
  try {
    Object? callHost(List<dynamic> args) {
      if (args.isEmpty) return null;
      final method = args.first?.toString() ?? '';
      final methodArgs = args.length > 1 && args[1] is List
          ? List<dynamic>.from(args[1] as List)
          : const <dynamic>[];
      final response = _bridgeRequest(
        hostPort,
        hostToken,
        method,
        methodArgs,
      );
      if (response['warnings'] is List) {
        warnings.addAll(
          (response['warnings'] as List).map((value) => value.toString()),
        );
      }
      if (response.containsKey('error')) {
        final message = response['error'].toString();
        warnings.add('$method: $message');
        throw StateError('$method: $message');
      }
      return response['result'];
    }

    if (quickEngine != null) {
      quickEngine
        ..setConsoleSink((message) {
          if (!message.contains('[GTRACE]')) {
            debugPrint('[Hiker][console] $message');
            if (warnings.length < 20) {
              warnings.add('console: $message');
            }
          }
        })
        ..installTimers()
        ..registerFunction('__hikerHostBridge', callHost);
    } else {
      flutterEngine!.onMessage('HikerHostBridge', (dynamic message) {
        try {
          final values = message is List
              ? List<dynamic>.from(message)
              : jsonDecode(message.toString()) as List<dynamic>;
          return {'ok': true, 'result': callHost(values)};
        } catch (error) {
          return {'ok': false, 'error': error.toString()};
        }
      });
      final bridgeResult = flutterEngine.evaluate(_flutterJsHostBridgePrelude);
      if (bridgeResult.isError) {
        throw StateError(bridgeResult.stringResult);
      }
    }

    final allFunctionsPrelude = payload['allFunctionsPrelude'] as String? ?? '';
    final beforeRulePrelude = payload['beforeRulePrelude'] as String? ?? '';
    final rulePrelude = payload['rulePrelude'] as String? ?? '';
    final latePrelude = payload['latePrelude'] as String? ?? '';
    final userScript = payload['userScript'] as String? ?? '';
    final cheerioSource = payload['cheerioSource'] as String? ?? '';
    final hikerUrl = payload['hikerUrl'] as String;
    final plugin = payload['plugin'] as String;
    final javaShim = payload['javaShim'] as String;
    if (flutterEngine != null && cheerioSource.isNotEmpty) {
      final domResult = flutterEngine.evaluate(
        '$_flutterJsDomPrelude\n(function(){\n$cheerioSource\n}).call(globalThis);',
      );
      if (domResult.isError) {
        throw StateError(
          'flutter_js HTML 解析器初始化失败：${domResult.stringResult}',
        );
      }
    }
    // Hiker 883 counts the main generated script lines before the rule body.
    // Our compatibility prelude is embedded in the same engine script, so
    // count every line which precedes the user body in the final script.
    final preBodyLineCount =
        _lineCount(allFunctionsPrelude) +
        _lineCount(beforeRulePrelude) +
        _lineCount(rulePrelude) +
        _lineCount(hikerUrl) +
        _lineCount(plugin) +
        _lineCount(latePrelude);
    final script =
        '''
var __hikerOutput = {
  result: null,
  resultSet: false,
  itemsMutated: false,
  preData: null,
  pageTitle: '',
  pagePic: '',
  actionUrl: '',
  refreshRequested: false,
  refreshFromSelector: false,
  error: null,
  reverseItems: false
};
// 只有用户确认 hikerPop / showSelectOptions 后执行的回调才会进入这里。
// 回调里调用 refreshPage 才表示“切换爬虫源”这类需要规则临时 loading 的刷新。
globalThis.__hikerSelectorCallbackDepth = 0;
globalThis.__hikerRunSelectorCallback = function(callback) {
  globalThis.__hikerSelectorCallbackDepth =
    (globalThis.__hikerSelectorCallbackDepth || 0) + 1;
  try {
    return callback();
  } finally {
    globalThis.__hikerSelectorCallbackDepth = Math.max(
      0,
      (globalThis.__hikerSelectorCallbackDepth || 1) - 1
    );
  }
};
function __hikerCallHost(name, args) {
  return __hikerHostBridge(name, args || []);
}
function setResult(value) {
  if (__hikerOutput.resultSet) return;
  var next = Array.isArray(value) ? {data: value} : value;
  if (__hikerOutput.preData && next && Array.isArray(__hikerOutput.preData.data) && Array.isArray(next.data)) {
    next.data = __hikerOutput.preData.data.concat(next.data);
  }
  __hikerOutput.result = next;
  __hikerOutput.resultSet = true;
  __hikerOutput.preData = null;
  // 海阔在 JS 线程调用 setResult 时立即把这一帧交给列表；脚本随后仍可
  // 继续同步请求，并用 deleteItem/addItemAfter 更新同一结果。源影是单次
  // isolate 执行，必须在这里主动送出快照，否则 Loading.gif 等中间帧只在
  // isolate 内存在，最终返回时已经被替换掉。
  try {
    __hikerCallHost('hikerPageResultSnapshot', [next]);
  } catch (_) {
    // 快照仅负责即时反馈，通道异常不能中断规则本身。
  }
}
function setHomeResult(value) { setResult(value); }
function setSearchResult(value) { setResult(value); }
function setPreResult(value) {
  if (MY_TYPE === 'lastChapter' || MY_TYPE === 'search') return;
  __hikerOutput.preData = Array.isArray(value) ? {data: value} : value;
  try {
    __hikerCallHost('hikerPagePreResult', [__hikerOutput.preData]);
  } catch (_) {
    // 渐进结果只是加载反馈；反馈通道异常不能中断规则本身。
  }
}
function setStrResult(value) {
  if (__hikerOutput.resultSet) return;
  __hikerOutput.result = value == null ? '' : String(value);
  __hikerOutput.resultSet = true;
}
function setLastChapterResult(value) { setStrResult(value); }
function setError(value) {
  __hikerOutput.error = value == null ? '小程序解析失败' : String(value);
}
globalThis.setResult = setResult;
globalThis.setHomeResult = setHomeResult;
globalThis.setSearchResult = setSearchResult;
globalThis.setPreResult = setPreResult;
globalThis.setStrResult = setStrResult;
globalThis.setLastChapterResult = setLastChapterResult;
globalThis.setError = setError;
globalThis.error = setError;
function __hikerResultData(create) {
  var result = __hikerOutput.result;
  if (result && Array.isArray(result.data)) {
    return result.data;
  }
  var preliminary = __hikerOutput.preData;
  if (preliminary && Array.isArray(preliminary.data)) {
    return preliminary.data;
  }
  if (!create) return null;
  result = {data: []};
  __hikerOutput.result = result;
  __hikerOutput.resultSet = true;
  return result.data;
}
function __hikerItems(value) {
  if (Array.isArray(value)) return value;
  return value == null ? [] : [value];
}
function __hikerMarkItemsChanged() {
  __hikerOutput.itemsMutated = true;
}
function __hikerNotifyResultChanged() {
  __hikerMarkItemsChanged();
  if (!__hikerOutput.resultSet) return;
  var result = __hikerOutput.result;
  if (!result || !Array.isArray(result.data)) return;
  // 海阔 updateItem/addItemAfter/deleteItem 在脚本执行中通过 EventBus 立即
  // 更新列表；源影需要把变更后的同一 result 快照送回宿主，不能只在最终
  // isolate 返回时一次性生效。
  try {
    __hikerCallHost('hikerPageResultSnapshot', [result]);
  } catch (_) {
    // 中间 UI 快照失败不能中断规则本身。
  }
}
function __hikerItemId(item) {
  return String(item && item.extra && item.extra.id || '');
}
function __hikerHasItemCls(item, cls) {
  var value = String(item && item.extra && item.extra.cls || '');
  var expected = String(cls || '');
  return value !== '' && expected !== '' &&
    (' ' + value + ' ').indexOf(' ' + expected + ' ') >= 0;
}
globalThis._findItem = function(url) {
  var data = __hikerResultData(false) || [];
  for (var i = 0; i < data.length; i++) {
    if (__hikerItemId(data[i]) === String(url || '')) return data[i];
  }
  return null;
};
globalThis._findItemsByCls = function(cls) {
  var data = __hikerResultData(false) || [];
  return data.filter(function(item) {
    return __hikerHasItemCls(item, cls);
  });
};
// 883 JSEngine.updateItem/addItemAfter/addItemBefore are void. Returning the
// patched item would become the eval result and replace the whole page.
function __hikerDefaultInsertedItem(item) {
  if (!item || typeof item !== 'object' || Array.isArray(item) || item.col_type) {
    return item;
  }
  // JSEngine.addItemAfter/addItemBefore do not apply detail_col_type. Their
  // converted ArticleList keeps a null type, and ArticleListAdapter defaults
  // missing types to movie_3. Keep that default on inserted items before the
  // final Dart normalization can mistake them for detail_col_type rows.
  return Object.assign({}, item, {col_type: 'movie_3'});
}
globalThis.addItemAfter = function(url, value) {
  var data = __hikerResultData(true);
  var index = data.findIndex(function(item) {
    return __hikerItemId(item) === String(url || '');
  });
  if (index < 0) return void 0;
  var at = index + 1;
  data.splice.apply(
    data,
    [at, 0].concat(__hikerItems(value).map(__hikerDefaultInsertedItem))
  );
  __hikerNotifyResultChanged();
  return void 0;
};
globalThis.addItemBefore = function(url, value) {
  var data = __hikerResultData(true);
  var index = data.findIndex(function(item) {
    return __hikerItemId(item) === String(url || '');
  });
  if (index < 0) return void 0;
  data.splice.apply(
    data,
    [index, 0].concat(__hikerItems(value).map(__hikerDefaultInsertedItem))
  );
  __hikerNotifyResultChanged();
  return void 0;
};
globalThis.updateItem = function(url, value) {
  var patch = value;
  var itemId = String(url == null ? '' : url);
  if (value === void 0 && url && typeof url === 'object') {
    patch = url;
    itemId = __hikerItemId(patch);
  }
  var data = __hikerResultData(true);
  for (var i = 0; i < data.length; i++) {
    if (__hikerItemId(data[i]) === itemId) {
      data[i] = Object.assign({}, data[i], patch || {});
      __hikerNotifyResultChanged();
      return void 0;
    }
  }
  return void 0;
};
globalThis.deleteItem = function(url) {
  var data = __hikerResultData(false);
  if (!data) return;
  var ids = Array.isArray(url) ? url.map(function(value) {
    return String(value == null ? '' : value);
  }) : [String(url == null ? '' : url)];
  var changed = false;
  for (var i = data.length - 1; i >= 0; i--) {
    if (ids.indexOf(__hikerItemId(data[i])) >= 0) {
      data.splice(i, 1);
      changed = true;
    }
  }
  if (changed) __hikerNotifyResultChanged();
};
globalThis.deleteItemByCls = function(cls) {
  var data = __hikerResultData(false);
  if (!data) return;
  var changed = false;
  for (var i = data.length - 1; i >= 0; i--) {
    if (__hikerHasItemCls(data[i], cls)) {
      data.splice(i, 1);
      changed = true;
    }
  }
  if (changed) __hikerNotifyResultChanged();
};
globalThis.findItem = globalThis._findItem;
globalThis.findItemsByCls = globalThis._findItemsByCls;
globalThis.toast = function(value) {
  __hikerCallHost('toast', [String(value == null ? '' : value)]);
};
function __hikerBridgeFunction(name) {
  return function() {
    return __hikerCallHost(name, Array.prototype.slice.call(arguments));
  };
}
globalThis.fy_bridge_app = {
  open: __hikerBridgeFunction('open'),
  openThirdApp: __hikerBridgeFunction('openThirdApp'),
  toast: __hikerBridgeFunction('toast'),
  log: __hikerBridgeFunction('log'),
  copy: __hikerBridgeFunction('copy'),
  newPage: __hikerBridgeFunction('newPage'),
  playVideo: __hikerBridgeFunction('playVideo'),
  setWebTitle: __hikerBridgeFunction('setWebTitle'),
  call: __hikerBridgeFunction('call')
};
globalThis.fba = globalThis.fy_bridge_app;
function __hikerLogValue(value) {
  if (value === void 0) return 'undefined';
  if (value === null) return 'null';
  if (value instanceof Error) return String(value.stack || value);
  if (typeof value === 'object') {
    try {
      var encoded = JSON.stringify(value);
      if (typeof encoded === 'string') return encoded;
    } catch (_) {}
  }
  return String(value);
}
globalThis.log = function() {
  var text = Array.prototype.map.call(arguments, function(value) {
    return __hikerLogValue(value);
  }).join(' ');
  __hikerCallHost('log', [text]);
};
globalThis.print = globalThis.log;
globalThis.xlog = globalThis.xlog || globalThis.log;
function __hikerPageSource(url) {
  var target = String(url || '');
  if (target.indexOf('hiker://page/') !== 0) return null;
  var withoutPrefix = target.substring('hiker://page/'.length);
  var hashIndex = withoutPrefix.indexOf('#');
  if (hashIndex >= 0) withoutPrefix = withoutPrefix.substring(0, hashIndex);
  var queryIndex = withoutPrefix.indexOf('?');
  var path = queryIndex >= 0
    ? withoutPrefix.substring(0, queryIndex)
    : withoutPrefix;
  var query = queryIndex >= 0 ? withoutPrefix.substring(queryIndex + 1) : '';
  if (query) {
    var ruleParam = '';
    query.split('&').forEach(function(pair) {
      var parts = pair.split('=');
      if (parts[0] === 'rule') {
        try {
          ruleParam = decodeURIComponent(parts.slice(1).join('='));
        } catch (_) {
          ruleParam = parts.slice(1).join('=');
        }
      }
    });
    if (ruleParam && ruleParam !== String(MY_RULE && MY_RULE.title || '')) {
      return null;
    }
  }
  if (path === 'fileSelection') {
    return JSON.stringify({
      rule: "js:\$.exports={fileSelection:function(configs){configs=configs||{};var pattern=Number(configs.pattern||0);try{var selected=__hikerCallHost('selectFile',[String(configs.fileType||''),pattern]);if(!selected){toast('已取消选择');return 'hiker://empty';}globalThis.PATH=String(selected);input=String(selected);var result='';var callback=String(configs.callback||'');if(callback){var fn=eval('('+callback+')');result=fn();}if(typeof result==='string'&&result){__hikerOutput.actionUrl=result;}return result||'hiker://empty';}catch(e){toast('文件选择失败：'+String(e));return 'hiker://empty';}}};"
    });
  }
  try {
    var pages = MY_RULE && MY_RULE.pages;
    if (typeof pages === 'string') pages = JSON.parse(pages || '[]');
    if (Array.isArray(pages)) {
      for (var i = 0; i < pages.length; i++) {
        if (String(pages[i].path || '') === path) {
          var rule = String(pages[i].rule || '');
          if (rule.toLowerCase().indexOf('js:') === 0) rule = rule.substring(3);
          rule = __hikerCallHost('prepareEvalRule', [rule]);
          return JSON.stringify({rule: rule});
        }
      }
    }
  } catch (_) {}
  return '';
}
globalThis.fetch = function(url, options) {
  var target = String(url);
  var pageSource = __hikerPageSource(target);
  return pageSource === null
    ? __hikerCallHost('fetch', [target, options || {}])
    : pageSource;
};
globalThis.request = function(url, options) {
  var target = String(url);
  var pageSource = __hikerPageSource(target);
  return pageSource === null
    ? __hikerCallHost('request', [target, options || {}])
    : pageSource;
};
globalThis.post = function(url, options) {
  return __hikerCallHost('post', [String(url), options || {}]);
};
globalThis.postRequest = function(url, options) {
  return __hikerCallHost('postRequest', [String(url), options || {}]);
};
globalThis.fetchCookie = function(url, options) {
  return __hikerCallHost('fetchCookie', [String(url), options || {}]);
};
globalThis.fetchPC = function(url, options) {
  var target = String(url);
  var pageSource = __hikerPageSource(target);
  return pageSource === null
    ? __hikerCallHost('fetchPC', [target, options || {}])
    : pageSource;
};
globalThis.postPC = function(url, options) {
  return __hikerCallHost('postPC', [String(url), options || {}]);
};
globalThis.getItem = function(key, fallback) {
  var value = __hikerCallHost('getItem', [String(key), fallback]);
  // 多款海阔规则（如聚译的 init）在 preRule 中用
  // getItem(key) === 'undefined' 判断首次运行并写入默认值。
  // 从分享口令导入的规则不含 storage，缺失值必须保留该兼容语义，
  // 否则初始化不会发生，后续 getConfig(undefined, ...) 会报错。
  if (arguments.length < 2 && value == null &&
      typeof MY_TYPE !== 'undefined' && MY_TYPE === 'preHome') {
    return 'undefined';
  }
  return value;
};
globalThis.setItem = function(key, value) {
  return __hikerCallHost('setItem', [String(key), value]);
};
globalThis.clearItem = function(key) {
  return __hikerCallHost('clearItem', [String(key)]);
};
globalThis.getPublicItem = globalThis.getItem;
globalThis.setPublicItem = globalThis.setItem;
globalThis.clearPublicItem = globalThis.clearItem;
globalThis.getVar = function(key, fallback) {
  return __hikerCallHost('getVar', [String(key), fallback]);
};
globalThis.putVar = function(key, value) {
  return __hikerCallHost('putVar', [String(key), value]);
};
globalThis.putVar2 = globalThis.putVar;
globalThis.clearVar = function(key) {
  return __hikerCallHost('clearVar', [String(key)]);
};
globalThis.getMyVar = function(key, fallback) {
  return __hikerCallHost('getMyVar', [String(key), fallback]);
};
globalThis.putMyVar = function(key, value) {
  return __hikerCallHost('putMyVar', [String(key), value]);
};
globalThis.clearMyVar = function(key) {
  return __hikerCallHost('clearMyVar', [String(key)]);
};
globalThis.listMyVarKeys = function() {
  return __hikerCallHost('listMyVarKeys', []);
};
globalThis.getUrl = function() { return MY_URL || ''; };
globalThis.getPageTitle = function() { return __hikerOutput.pageTitle || ''; };
globalThis.setPageTitle = function(value) {
  __hikerOutput.pageTitle = value == null ? '' : String(value);
};
globalThis.setPagePicUrl = function(value) {
  __hikerOutput.pagePic = value == null ? '' : String(value);
};
globalThis.getParam = function(key, fallback, url) {
  var raw = String(url || MY_URL || '');
  var queryAt = raw.indexOf('?');
  if (queryAt >= 0) {
    var query = String(raw.substring(queryAt + 1).split('#')[0] || '');
    var pairs = query.split('&');
    for (var i = 0; i < pairs.length; i++) {
      var pair = pairs[i];
      var eq = pair.indexOf('=');
      var name = eq < 0 ? pair : pair.substring(0, eq);
      var value = eq < 0 ? '' : pair.substring(eq + 1);
      try { name = decodeURIComponent(name); } catch (_) {}
      try { value = decodeURIComponent(value); } catch (_) {}
      if (name === String(key)) return value;
    }
  }
  try {
    var target = new URL(raw);
    return target.searchParams.has(String(key))
      ? target.searchParams.get(String(key))
      : fallback;
  } catch (_) {
    return fallback;
  }
};
globalThis.getHome = function(url) {
  try {
    var target = new URL(url || MY_URL || '');
    var parts = target.hostname.split('.');
    return target.protocol + '//' + (parts.length > 2 ? parts.slice(-2).join('.') : target.hostname);
  } catch (_) {
    return '';
  }
};
globalThis.joinUrl = function(base, relative) {
  try { return new URL(relative || '', base || MY_URL || '').href; }
  catch (_) { return relative || ''; }
};
globalThis.buildUrl = function(base, params) {
  var target = new URL(base || MY_URL || '');
  Object.keys(params || {}).forEach(function(key) {
    target.searchParams.set(key, params[key]);
  });
  return target.href;
};
function __hikerUtf8Bytes(value) {
  var text = String(value == null ? '' : value);
  var bytes = [];
  for (var i = 0; i < text.length; i++) {
    var code = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      var next = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
        i++;
      }
    }
    if (code <= 0x7f) {
      bytes.push(code);
    } else if (code <= 0x7ff) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code <= 0xffff) {
      bytes.push(
        0xe0 | (code >> 12),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    } else {
      bytes.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    }
  }
  return bytes;
}
function __hikerUtf8Binary(value) {
  var bytes = __hikerUtf8Bytes(value);
  var output = '';
  for (var i = 0; i < bytes.length; i++) {
    output += String.fromCharCode(bytes[i]);
  }
  return output;
}
function __hikerBinaryUtf8(value) {
  var input = String(value == null ? '' : value);
  var output = '';
  for (var i = 0; i < input.length;) {
    var first = input.charCodeAt(i++);
    if (first < 0x80) {
      output += String.fromCharCode(first);
      continue;
    }
    var count = first >= 0xf0 ? 3 : first >= 0xe0 ? 2 : 1;
    var code = first & (count === 3 ? 0x07 : count === 2 ? 0x0f : 0x1f);
    for (var j = 0; j < count && i < input.length; j++) {
      code = (code << 6) | (input.charCodeAt(i++) & 0x3f);
    }
    if (code <= 0xffff) {
      output += String.fromCharCode(code);
    } else {
      code -= 0x10000;
      output += String.fromCharCode(
        0xd800 + (code >> 10),
        0xdc00 + (code & 0x3ff)
      );
    }
  }
  return output;
}
if (typeof globalThis.btoa !== 'function') {
  globalThis.btoa = function(value) {
    var input = String(value == null ? '' : value);
    var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    var output = '';
    for (var i = 0; i < input.length; i += 3) {
      var a = input.charCodeAt(i);
      var b = i + 1 < input.length ? input.charCodeAt(i + 1) : 0;
      var c = i + 2 < input.length ? input.charCodeAt(i + 2) : 0;
      if (a > 255 || b > 255 || c > 255) {
        throw new TypeError('btoa input contains non-byte characters');
      }
      output += chars.charAt(a >> 2);
      output += chars.charAt(((a & 3) << 4) | (b >> 4));
      output += i + 1 < input.length
        ? chars.charAt(((b & 15) << 2) | (c >> 6))
        : '=';
      output += i + 2 < input.length ? chars.charAt(c & 63) : '=';
    }
    return output;
  };
}
if (typeof globalThis.atob !== 'function') {
  globalThis.atob = function(value) {
    var input = String(value == null ? '' : value)
      .replace(/\\s+/g, '')
      .replace(/-/g, '+')
      .replace(/_/g, '/')
      .split('=')[0];
    var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    var output = '';
    var bits = 0;
    var buffer = 0;
    for (var i = 0; i < input.length; i++) {
      var code = chars.indexOf(input.charAt(i));
      if (code < 0) throw new TypeError('Invalid base64 input');
      buffer = (buffer << 6) | code;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        output += String.fromCharCode((buffer >> bits) & 255);
      }
    }
    return output;
  };
}
function __hikerMd5(value) {
  var bytes = __hikerUtf8Bytes(value);
  var bitLength = bytes.length * 8;
  bytes.push(0x80);
  while (bytes.length % 64 !== 56) bytes.push(0);
  var low = bitLength >>> 0;
  var high = Math.floor(bitLength / 0x100000000) >>> 0;
  for (var lengthIndex = 0; lengthIndex < 4; lengthIndex++) {
    bytes.push((low >>> (lengthIndex * 8)) & 255);
  }
  for (var highIndex = 0; highIndex < 4; highIndex++) {
    bytes.push((high >>> (highIndex * 8)) & 255);
  }
  var shifts = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
  ];
  var constants = [];
  for (var constantIndex = 0; constantIndex < 64; constantIndex++) {
    constants.push(
      Math.floor(Math.abs(Math.sin(constantIndex + 1)) * 0x100000000) >>> 0
    );
  }
  function rotate(valueToRotate, amount) {
    return ((valueToRotate << amount) |
      (valueToRotate >>> (32 - amount))) >>> 0;
  }
  var a0 = 0x67452301;
  var b0 = 0xefcdab89;
  var c0 = 0x98badcfe;
  var d0 = 0x10325476;
  for (var offset = 0; offset < bytes.length; offset += 64) {
    var words = [];
    for (var wordIndex = 0; wordIndex < 16; wordIndex++) {
      var wordOffset = offset + wordIndex * 4;
      words.push(
        (bytes[wordOffset] |
          (bytes[wordOffset + 1] << 8) |
          (bytes[wordOffset + 2] << 16) |
          (bytes[wordOffset + 3] << 24)) >>> 0
      );
    }
    var a = a0, b = b0, c = c0, d = d0;
    for (var round = 0; round < 64; round++) {
      var f, g;
      if (round < 16) {
        f = (b & c) | ((~b) & d);
        g = round;
      } else if (round < 32) {
        f = (d & b) | ((~d) & c);
        g = (5 * round + 1) % 16;
      } else if (round < 48) {
        f = b ^ c ^ d;
        g = (3 * round + 5) % 16;
      } else {
        f = c ^ (b | (~d));
        g = (7 * round) % 16;
      }
      var nextD = d;
      d = c;
      c = b;
      var sum = (a + f + constants[round] + words[g]) >>> 0;
      b = (b + rotate(sum, shifts[round])) >>> 0;
      a = nextD;
    }
    a0 = (a0 + a) >>> 0;
    b0 = (b0 + b) >>> 0;
    c0 = (c0 + c) >>> 0;
    d0 = (d0 + d) >>> 0;
  }
  function hex(valueToFormat) {
    var result = '';
    for (var byteIndex = 0; byteIndex < 4; byteIndex++) {
      result += ((valueToFormat >>> (byteIndex * 8)) & 255)
        .toString(16)
        .padStart(2, '0');
    }
    return result;
  }
  return hex(a0) + hex(b0) + hex(c0) + hex(d0);
}
globalThis.base64Encode = function(value) {
  return btoa(__hikerUtf8Binary(value));
};
globalThis.base64Decode = function(value) {
  try { return __hikerBinaryUtf8(atob(String(value || ''))); }
  catch (_) { return ''; }
};
globalThis.md5 = function(value) {
  try { return __hikerMd5(String(value == null ? '' : value)); }
  catch (_) {
    try {
      return crypto.createHash('md5').update(String(value || '')).digest('hex');
    } catch (_) {
      return '';
    }
  }
};
globalThis.hexToBytes = function(value) {
  var text = String(value || '').replace(/\\s+/g, '');
  var out = [];
  for (var i = 0; i + 1 < text.length; i += 2) {
    out.push(parseInt(text.slice(i, i + 2), 16));
  }
  return out;
};
globalThis.hexToBase64 = function(value) {
  var bytes = hexToBytes(value);
  var text = '';
  for (var i = 0; i < bytes.length; i++) text += String.fromCharCode(bytes[i]);
  return btoa(text);
};
globalThis.readFile = function(path) { return __hikerCallHost('readFile', [String(path)]); };
globalThis.writeFile = function(path, content) {
  return __hikerCallHost('writeFile', [String(path), String(content == null ? '' : content)]);
};
globalThis.saveFile = globalThis.writeFile;
globalThis.writeHexFile = function(path, content) {
  return __hikerCallHost('writeHexFile', [String(path), String(content || '')]);
};
globalThis.fileExist = function(path) { return __hikerCallHost('fileExist', [String(path)]); };
globalThis.exist = globalThis.fileExist;
globalThis.deleteFile = function(path) { return __hikerCallHost('deleteFile', [String(path)]); };
globalThis.getPath = function(path) { return __hikerCallHost('getPath', [String(path)]); };
globalThis.copyFiles = function(from, to) {
  return __hikerCallHost('copyFiles', [String(from), String(to)]);
};
globalThis.downloadFile = function(url, target, headers) {
  return __hikerCallHost('downloadFile', [String(url), String(target || ''), headers || {}]);
};
globalThis.requireDownload = function(url, target, headers) {
  if (target && fileExist(target)) return;
  return downloadFile(url, target, headers);
};
globalThis.batchFetch = function(params, threadNum) {
  var list = Array.isArray(params) ? params : [];
  var results = [];
  for (var i = 0; i < list.length; i++) {
    var item = list[i] || {};
    try {
      results.push(item.url ? fetch(item.url, item.options || {}) : null);
    } catch (_) {
      results.push(null);
    }
  }
  return JSON.stringify(results);
};
globalThis.bf = globalThis.batchFetch;
globalThis.syncExecute = function(task) {
  task = task || {};
  if (typeof task.func !== 'function') throw new Error('syncExecute.func is required');
  return task.func(task.param);
};
globalThis.batchExecute = function(tasks, listener0, success) {
  tasks = Array.isArray(tasks) ? tasks : [];
  listener0 = listener0 || {};
  var finished = 0;
  var target = Number(success || 0);
  if (target <= 0 || target > tasks.length) target = tasks.length;
  var successCount = 0;
  for (var i = 0; i < tasks.length; i++) {
    var task = tasks[i] || {};
    if (typeof task.func !== 'function') continue;
    var result = null;
    // 883 的 batchExecute 成功回调会传入空字符串；规则通常直接写
    // error.toString()，不能传 null，否则成功任务反而显示 TypeError。
    var error = '';
    try {
      result = task.func(task.param);
      successCount++;
    } catch (e) {
      error = e;
    }
    finished++;
    if (typeof listener0.func === 'function') {
      var signal = listener0.func(listener0.param, task.id, error, result);
      if (signal === 'break' || successCount >= target) break;
    }
  }
};
globalThis.be = globalThis.batchExecute;
globalThis.getPastes = function() { return __hikerCallHost('getPastes', []); };
globalThis.parsePaste = function(url) { return __hikerCallHost('parsePaste', [String(url)]); };
globalThis.sharePaste = function(content, provider) {
  return __hikerCallHost('sharePaste', [String(content), String(provider || '')]);
};
globalThis.getLastRules = function(count) { return __hikerCallHost('getLastRules', [count || 12]); };
globalThis.getRuleCount = function() { return __hikerCallHost('getRuleCount', []); };
globalThis.getColTypes = function() {
  return ${jsonEncode(hikerColumnTypes.where((type) => type != 'header' && type != 'footer').toList(growable: false))};
};
globalThis.getIP = function() { return __hikerCallHost('getIP', []); };
globalThis.getCookie = function(url) {
  return __hikerCallHost('getCookie', [String(url || MY_URL || '')]);
};
globalThis.getCpuAbi = function() { return __hikerCallHost('getCpuAbi', []); };
globalThis.getAppVersion = function() { return __hikerCallHost('getAppVersion', []); };
globalThis.isLogin = function() { return true; };
globalThis.isShorthand = function() { return false; };
globalThis.getSearchMode = function() { return __hikerCallHost('getSearchMode', []); };
globalThis.setSearchMode = function(value) { return __hikerCallHost('setSearchMode', [value]); };
globalThis.searchContains = function(text, key, ignoreCase) {
  return __hikerCallHost('searchContains', [String(text || ''), String(key || ''), ignoreCase === true]);
};
globalThis.isVideoOrMusic = function(url) { return __hikerCallHost('isVideoOrMusic', [String(url)]); };
globalThis.getPrivacyPasswordLen = function() { return 0; };
globalThis.checkPrivacyPassword = function() { return true; };
globalThis.getUaObject = function() {
  return JSON.stringify(MY_UA || {mobileUa: MOBILE_UA, pcUa: PC_UA});
};
globalThis.getJsPlugin = function() {
  return __hikerCallHost('getJsPlugin', []);
};
globalThis.getJsLazyPlugin = function() {
  return __hikerCallHost('getJsLazyPlugin', []);
};
globalThis.getCryptoJS = function() {
  return __hikerCallHost('getCryptoJS', []);
};
globalThis.getCurrentActivity = function() {
  return {
    getResources: function() {
      return {
        getConfiguration: function() {
          return { uiMode: 0x10 };
        }
      };
    }
  };
};
globalThis.__hikerImportDefault = function(module) {
  if (module && typeof module === 'object' && module.default !== undefined) {
    return module.default;
  }
  return module;
};
globalThis.__hikerPrepareEvalSource = function(source) {
  return __hikerCallHost(
    'prepareEvalSource',
    [String(source == null ? '' : source)]
  );
};
globalThis.closeMe = function() {
  __hikerOutput.actionUrl = 'hiker-close://';
};
globalThis.showLoading = function(message) { return __hikerCallHost('showLoading', [String(message || '')]); };
globalThis.hideLoading = function() { return __hikerCallHost('hideLoading', []); };
globalThis.refreshPage = function() {
  __hikerOutput.refreshRequested = true;
  if ((globalThis.__hikerSelectorCallbackDepth || 0) > 0) {
    __hikerOutput.refreshFromSelector = true;
  }
  __hikerOutput.actionUrl = 'hiker-refresh://';
};
globalThis.setPageReverse = function(reverse) {
  __hikerOutput.reverseItems = reverse !== false;
};
// 官方 JSEngine 中 refreshPage 与 setPageReverse 共用 refresh 别名，
// 后注册的 setPageReverse 覆盖前者；refreshPage 只能通过 Java 名调用。
globalThis.refresh = globalThis.setPageReverse;
globalThis.back = function() {
  __hikerOutput.actionUrl = 'hiker-back://';
};
globalThis.backToHome = function() {
  __hikerOutput.actionUrl = 'hiker-home://';
};
globalThis.copy = function(value) { return __hikerCallHost('copy', [String(value || '')]); };
globalThis.confirm = function(value, content) {
  var event = value && typeof value === 'object'
    ? value
    : {
        title: String(value == null ? '' : value),
        content: String(content == null ? '' : content)
      };
  var accepted = __hikerCallHost('confirm', [event]) === true;
  var action = accepted ? event.confirm : event.cancel;
  if (typeof action === 'string' && action.trim()) {
    var source = action.trim();
    if (source.toLowerCase().indexOf('js:') === 0) source = source.substring(3);
    var actionBefore = __hikerOutput.actionUrl;
    var result = (0, eval)(source);
    if (typeof result === 'function') result = result();
    if (!__hikerOutput.actionUrl &&
        result === void 0 &&
        actionBefore) {
      __hikerOutput.actionUrl = actionBefore;
    }
    if (!__hikerOutput.actionUrl &&
        typeof result === 'string' &&
        result &&
        result !== 'hiker://empty' &&
        result !== 'false') {
      __hikerOutput.actionUrl = result;
    }
  }
  return accepted;
};
globalThis.showSelectOptions = function(event) {
  event = event || {};
  var options = Array.isArray(event.options) ? event.options : [];
  var normalizedOptions = options.map(function(option) {
    if (option && typeof option === 'object') {
      return {
        title: String(option.title || option.name || ''),
        icon: String(option.icon || option.img || option.pic_url || '')
      };
    }
    return {title: String(option == null ? '' : option), icon: ''};
  });
  var selectedIndexHint = Number(event.selectedIndex);
  if (!isFinite(selectedIndexHint)) selectedIndexHint = -1;
  var payload = {
    title: String(event.title || '请选择'),
    labels: normalizedOptions.map(function(option) { return option.title; }),
    options: normalizedOptions,
    selectedIndex: selectedIndexHint,
    columns: Number(event.col) > 0 ? Number(event.col) : 3,
    presentation: event.bottom === true ? 'bottom' : 'dialog'
  };
  // 海阔 883 由宿主 UI 选择后按 MY_INDEX 执行回调。源影沿用同一个
  // hikerPopUiSelect 通道，从而和爬虫源等选择弹窗共享同一套三列自适应组件。
  var rawChoice = __hikerCallHost(
    'hikerPopUiSelect',
    [JSON.stringify(payload)]
  );
  var choice = rawChoice;
  if (typeof choice === 'string') {
    if (!choice) {
      choice = __hikerCallHost('showSelectOptions', [event]);
    } else {
      try { choice = JSON.parse(choice); } catch (_) { choice = null; }
    }
  }
  if (choice == null) return choice;
  if (choice && typeof choice === 'object' && !Array.isArray(choice)) {
    if (choice.cancelled === true) return null;
    choice = choice.index;
  }
  var selectedIndex = typeof choice === 'number'
    ? choice
    : options.indexOf(choice);
  if (selectedIndex < 0 || selectedIndex >= options.length) return choice;
  var selectedValue = options[selectedIndex];
  var selected = selectedValue && typeof selectedValue === 'object'
    ? String(selectedValue.title || selectedValue.name || '')
    : String(selectedValue == null ? '' : selectedValue);
  globalThis.input = selected;
  globalThis.MY_INDEX = selectedIndex;
  var callback = typeof event.js === 'function'
    ? event.js
    : typeof event.js === 'string' && event.js.trim()
    ? event.js
    : '';
  if (!callback) return selected;
  var result;
  try {
    result = globalThis.__hikerRunSelectorCallback(function() {
      return typeof callback === 'function'
        ? callback(selected, selectedIndex)
        : (0, eval)(callback);
    });
  } catch (error) {
    throw error;
  }
  if (typeof result === 'string') {
    var target = result.trim();
    if (target && target !== 'hiker://empty' && target !== 'undefined') {
      __hikerOutput.actionUrl = target;
    }
  }
  return selected;
};
globalThis.addListener = function() { return __hikerCallHost('addListener', Array.prototype.slice.call(arguments)); };
globalThis.registerTask = function() { return __hikerCallHost('registerTask', Array.prototype.slice.call(arguments)); };
globalThis.unRegisterTask = function() { return __hikerCallHost('unRegisterTask', Array.prototype.slice.call(arguments)); };
globalThis.startProxyServer = function(code) { return __hikerCallHost('startProxyServer', [String(code || '')]); };
globalThis.loadJavaClass = function() {
  return __hikerCallHost('loadJavaClass', []);
};
globalThis.findJavaClass = function() {
  return __hikerCallHost('findJavaClass', []);
};
var __hikerStubNames = ${jsonEncode(hikerApiNames)};
__hikerStubNames.forEach(function(name) {
  if (typeof globalThis[name] === 'undefined') {
    globalThis[name] = function() {
      return __hikerCallHost(name, Array.prototype.slice.call(arguments));
    };
  }
});
globalThis.buildWebDav = function(url, user, password) {
  var baseUrl = String(url == null ? '' : url).trim();
  if (baseUrl.indexOf('davs://') === 0) {
    baseUrl = 'https://' + baseUrl.substring(7);
  } else if (baseUrl.indexOf('dav://') === 0) {
    baseUrl = 'http://' + baseUrl.substring(6);
  }
  user = String(user == null ? '' : user);
  password = String(password == null ? '' : password);
  function childUrl(name) {
    return (baseUrl.charAt(baseUrl.length - 1) === '/' ? baseUrl : baseUrl + '/') +
      encodeURIComponent(String(name == null ? '' : name));
  }
  function create(target) {
    return {
      list: function() {
        return __hikerCallHost('webdavList', [target, user, password]);
      },
      download: function(name, path) {
        return __hikerCallHost('webdavDownload', [
          target, user, password, String(name == null ? '' : name),
          String(path == null ? '' : path)
        ]);
      },
      upload: function(name, path) {
        return __hikerCallHost('webdavUpload', [
          target, user, password, String(name == null ? '' : name),
          String(path == null ? '' : path)
        ]);
      },
      child: function(name) {
        return create(childUrl(name));
      },
      makeDir: function(name) {
        __hikerCallHost('webdavMakeDir', [
          target, user, password, String(name == null ? '' : name)
        ]);
        return create(childUrl(name));
      },
      delete: function(name) {
        return __hikerCallHost('webdavDelete', [
          target, user, password, String(name == null ? '' : name)
        ]);
      }
    };
  }
  return create(baseUrl);
};
globalThis.com = {
  example: {
    hikerview: {
      ui: {
        rules: {
          service: {
            require: {
              RequireUtils: {
                generateRequireMap: function() {}
              }
            }
          }
        }
      }
    }
  }
};
try {
$javaShim
globalThis.addListener = function(event, listener) {
  var source = typeof listener === 'function'
    ? String(listener)
    : String(listener == null ? '' : listener);
  return __hikerCallHost('addListener', [String(event || ''), source]);
};
globalThis.listen = globalThis.addListener;
globalThis.registerTask = function(id, time, task) {
  if (typeof time !== 'number') {
    task = time;
    time = 10000;
  }
  var source = typeof task === 'function'
    ? String(task)
    : String(task == null ? '' : task);
  return __hikerCallHost('registerTask', [
    String(id == null ? '' : id),
    Number(time) || 10000,
    source
  ]);
};
globalThis.unRegisterTask = function(id) {
  return __hikerCallHost('unRegisterTask', [String(id == null ? '' : id)]);
};
globalThis.fetchCache = function(url, hours, options) {
  return __hikerCallHost('fetchCache', [String(url || ''), hours == null ? 24 : hours, options || {}]);
};
globalThis.fc = globalThis.fetchCache;

function __hikerPrepareGlobalRequireSource(source) {
  var text = String(source == null ? '' : source);
  if (text.toLowerCase().indexOf('js:') === 0) text = text.substring(3);
  if (!text.trim()) return text;
  return String(__hikerCallHost('prepareEvalSource', [text]));
}

function __hikerLoadRequireSource(modulePath, options, cacheHours) {
  var path = String(modulePath == null ? '' : modulePath);
  if (!path) throw new Error('require地址不能为空');
  if (path.indexOf('hiker://page/') === 0) {
    var pageSource = request(path);
    if (!pageSource) {
      throw new Error('Module "' + path + '" cannot be found.');
    }
    return String(JSON.parse(pageSource).rule || '');
  }
  if (cacheHours !== void 0) {
    return String(fetchCache(path, cacheHours, options || {}) || '');
  }
  if (/^https?:\\/\\//i.test(path)) {
    var cached = 'hiker://files/libs/' + md5(path) + '.js';
    var source = '';
    try {
      if (fileExist(cached)) source = String(request(cached) || '');
    } catch (_) {}
    if (!source.trim()) {
      source = String(request(path, options || {}) || '');
      if (source.trim()) writeFile(cached, source);
    }
    return source;
  }
  return String(request(path, options || {}) || '');
}

// 883 JSEngine's annotated `require` evaluates the fetched script in the
// current global scope. It is not CommonJS; plugin.js later wraps this
// function so schemeless ids go through requirejs while URLs remain global.
globalThis.require = function(modulePath, options, version) {
  var path = String(modulePath == null ? '' : modulePath);
  var source = __hikerLoadRequireSource(path, options, void 0);
  source = __hikerPrepareGlobalRequireSource(source);
  if (!source.trim()) throw new Error('Module "' + path + '" is empty.');
  return (0, eval)(source);
};

globalThis.__hikerDynamicImport = function(modulePath) {
  try {
    return Promise.resolve(globalThis.require(modulePath));
  } catch (error) {
    return Promise.reject(error);
  }
};

globalThis.requireCache = function(url, hours, options, version) {
  var source = __hikerLoadRequireSource(
    String(url == null ? '' : url),
    options || {},
    hours == null ? 24 : hours
  );
  source = __hikerPrepareGlobalRequireSource(source);
  return (0, eval)(source);
};
globalThis.rc = globalThis.requireCache;
globalThis.cacheM3u8 = function(url, options, fileName) {
  return __hikerCallHost('cacheM3u8', [
    String(url || ''),
    options || {},
    String(fileName == null ? '' : fileName)
  ]);
};
globalThis.batchCacheM3u8 = function(params) {
  var results = [];
  var list = Array.isArray(params) ? params : [];
  for (var i = 0; i < list.length; i++) {
    try {
      var item = list[i] || {};
      results.push(cacheM3u8(
        item.url,
        item.options || {},
        item.fileName || item.name || ''
      ));
    } catch (_) {
      results.push(null);
    }
  }
  return JSON.stringify(results);
};
globalThis.bcm = globalThis.batchCacheM3u8;
globalThis.deleteCache = function(value) {
  return __hikerCallHost('deleteCache', [String(value == null ? '-1' : value)]);
};
globalThis.fixM3u8 = function(url, content) {
  try {
    var base = new URL(String(url || MY_URL || ''));
    var lines = String(content || '').split('\\n');
    var output = [];
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];
      var trimmed = line.trim();
      if (!trimmed) {
        output.push(line);
      } else if (trimmed.indexOf('#EXT-X-KEY:') === 0 ||
                 trimmed.indexOf('#EXT-X-MAP:') === 0) {
        output.push(line.replace(/URI="([^"]+)"/, function(_, value) {
          return 'URI="' + new URL(value, base).href + '"';
        }));
      } else if (trimmed.charAt(0) === '#') {
        output.push(line);
      } else {
        output.push(new URL(trimmed, base).href);
      }
    }
    return output.join('\\n');
  } catch (_) {
    return String(content || '');
  }
};
globalThis.createQRCode = function(text, direct) {
  var value = text == null ? '' : String(text);
  __hikerOutput.actionUrl = 'hiker://qrcode?text=' + encodeURIComponent(value) +
    '&direct=' + (direct === false ? '0' : '1');
};
globalThis.createQRCodeToFile = function(text) {
  return __hikerCallHost('createQRCodeToFile', [String(text == null ? '' : text)]);
};
globalThis.getPrivateJS = function(value) {
  return __hikerCallHost('getPrivateJS', [String(value == null ? '' : value)]);
};
globalThis.evalPrivateJS = function(value, callback) {
  var source = __hikerCallHost('evalPrivateJS', [String(value == null ? '' : value)]);
  if (source == null) return undefined;
  if (typeof callback === 'function') {
    try {
      return callback(source);
    } catch (_) {}
  }
  return new Function(source)();
};
globalThis.toCorrectJSONString = function(value) {
  if (value == null) return null;
  var text = String(value);
  if (!text) return '';
  try {
    var parsed = JSON.parse(text);
    if (parsed == null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return 'null';
    }
    return JSON.stringify(parsed);
  } catch (_) {
    return 'null';
  }
};
$qjsHikerHtmlParserJs
globalThis.parseDomForHtml = globalThis.pdfh;
globalThis.parseDomForArray = globalThis.pdfa;
globalThis.parseDom = globalThis.pd;
globalThis._pdfh = globalThis._pdfh || globalThis.pdfh;
globalThis._pdfa = globalThis._pdfa || globalThis.pdfa;
globalThis._pd = globalThis._pd || globalThis.pd;
globalThis._pdfl = globalThis._pdfl || globalThis.pdfl;
function __hikerLegacyDeclarationSource(source) {
  var value = String(source == null ? '' : source);
  var prepared = __hikerCallHost('prepareLegacyDeclaration', [value]);
  if (typeof prepared === 'string' && prepared) return prepared;
  function whitespace(character) {
    return character === ' ' || character === '\\t' ||
      character === '\\n' || character === '\\r';
  }
  function identifierStart(character) {
    if (!character) return false;
    var at = character.charCodeAt(0);
    return at === 36 || at === 95 ||
      (at >= 65 && at <= 90) || (at >= 97 && at <= 122);
  }
  function identifierPart(character) {
    if (!identifierStart(character)) return false;
    var at = character.charCodeAt(0);
    return at >= 48 && at <= 57;
  }
  function scanCodeMask(text) {
    var code = new Array(text.length);
    var canEndExpression = false;
    var index = 0;
    function mark(start, end) {
      for (var at = start; at < end && at < code.length; at++) {
        code[at] = false;
      }
    }
    function digit(character) {
      var at = character.charCodeAt(0);
      return at >= 48 && at <= 57;
    }
    function quotedEnd(start, quote) {
      var at = start + 1;
      while (at < text.length) {
        if (text.charAt(at) === '\\\\') {
          at += 2;
          continue;
        }
        if (text.charAt(at) === quote) return at + 1;
        at++;
      }
      return text.length;
    }
    function regexEnd(start) {
      var inClass = false;
      var at = start + 1;
      while (at < text.length) {
        var character = text.charAt(at);
        if (character === '\\\\') {
          at += 2;
          continue;
        }
        if (character === '[') inClass = true;
        if (character === ']') inClass = false;
        if (character === '/' && !inClass) {
          at++;
          while (at < text.length && identifierPart(text.charAt(at))) at++;
          return at;
        }
        if (character === '\\n' || character === '\\r') return start;
        at++;
      }
      return start;
    }
    for (index = 0; index < text.length; index++) {
      code[index] = true;
    }
    index = 0;
    while (index < text.length) {
      var character = text.charAt(index);
      var next = index + 1 < text.length ? text.charAt(index + 1) : '';
      if (character === '/' && next === '/') {
        var lineEnd = text.indexOf('\\n', index + 2);
        var lineStop = lineEnd < 0 ? text.length : lineEnd;
        mark(index, lineStop);
        index = lineStop;
        continue;
      }
      if (character === '/' && next === '*') {
        var blockEnd = text.indexOf('*/', index + 2);
        var blockStop = blockEnd < 0 ? text.length : blockEnd + 2;
        mark(index, blockStop);
        index = blockStop;
        continue;
      }
      if (character === "'" || character === '"' || character === '`') {
        var quoteStop = quotedEnd(index, character);
        mark(index, quoteStop);
        canEndExpression = true;
        index = quoteStop;
        continue;
      }
      if (character === '/' && !canEndExpression) {
        var literalStop = regexEnd(index);
        if (literalStop > index + 1) {
          mark(index, literalStop);
          canEndExpression = true;
          index = literalStop;
          continue;
        }
      }
      if (identifierStart(character)) {
        var wordStart = index;
        index++;
        while (index < text.length && identifierPart(text.charAt(index))) {
          index++;
        }
        var word = text.substring(wordStart, index);
        canEndExpression = [
          'await', 'case', 'delete', 'do', 'else', 'in', 'instanceof',
          'new', 'of', 'return', 'throw', 'typeof', 'void', 'yield'
        ].indexOf(word) < 0;
        continue;
      }
      if (digit(character)) {
        index++;
        while (index < text.length) {
          var numeric = text.charAt(index);
          if (!(digit(numeric) || /[A-Fa-fxX._]/.test(numeric))) break;
          index++;
        }
        canEndExpression = true;
        continue;
      }
      if (character === ')' || character === ']' || character === '}') {
        canEndExpression = true;
      } else if (!whitespace(character) &&
          character !== '+' && character !== '-') {
        canEndExpression = false;
      }
      index++;
    }
    return code;
  }
  function isCodeRange(mask, start, end) {
    for (var at = start; at < end; at++) {
      if (!mask[at]) return false;
    }
    return true;
  }
  function replaceCode(text, pattern, replacement, anchorOnly) {
    var mask = scanCodeMask(text);
    var output = '';
    var offset = 0;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      if (match[0] === '') {
        pattern.lastIndex++;
        continue;
      }
      var accepted = anchorOnly
        ? (function() {
            var anchor = match.index;
            while (anchor < text.length && whitespace(text.charAt(anchor))) {
              anchor++;
            }
            return anchor < match.index + match[0].length &&
              isCodeRange(mask, anchor, anchor + 1);
          })()
        : isCodeRange(mask, match.index, match.index + match[0].length);
      if (!accepted) continue;
      output += text.substring(offset, match.index);
      output += replacement(match);
      offset = match.index + match[0].length;
    }
    if (!offset) return text;
    return output + text.substring(offset);
  }
  function skipSpace(text, start) {
    var at = start;
    while (at < text.length && whitespace(text.charAt(at))) at++;
    return at;
  }
  function skipSpaceBackward(text, start) {
    var at = start;
    while (at >= 0 && whitespace(text.charAt(at))) at--;
    return at;
  }
  function matchingDelimiter(text, mask, start, open, close) {
    var depth = 0;
    for (var at = start; at < text.length; at++) {
      if (!isCodeRange(mask, at, at + 1)) continue;
      var character = text.charAt(at);
      if (character === open) depth++;
      if (character !== close) continue;
      depth--;
      if (depth === 0) return at;
    }
    return -1;
  }
  function matchingDelimiterBackward(text, mask, start, open, close) {
    var depth = 0;
    for (var at = start; at >= 0; at--) {
      if (!isCodeRange(mask, at, at + 1)) continue;
      var character = text.charAt(at);
      if (character === close) depth++;
      if (character !== open) continue;
      depth--;
      if (depth === 0) return at;
    }
    return -1;
  }
  function topLevelEquals(text) {
    var depth = 0;
    for (var at = 0; at < text.length; at++) {
      var character = text.charAt(at);
      if (character === '(' || character === '[' || character === '{') depth++;
      if (character === ')' || character === ']' || character === '}') depth--;
      if (character === '=' && depth === 0) return at;
    }
    return -1;
  }
  function parameterNames(text) {
    var names = {};
    var start = 0;
    var depth = 0;
    for (var at = 0; at <= text.length; at++) {
      var character = at < text.length ? text.charAt(at) : ',';
      if (character === '(' || character === '[' || character === '{') depth++;
      if (character === ')' || character === ']' || character === '}') depth--;
      if (character !== ',' || depth !== 0) continue;
      var binding = text.substring(start, at).trim();
      start = at + 1;
      if (binding.indexOf('...') === 0) binding = binding.substring(3).trim();
      var equals = topLevelEquals(binding);
      if (equals >= 0) binding = binding.substring(0, equals).trim();
      var namePattern = /[A-Za-z_\$][\\w\$]*/g;
      var match;
      while ((match = namePattern.exec(binding)) !== null) {
        var after = match.index + match[0].length;
        while (after < binding.length && !binding.charAt(after).trim()) after++;
        if (after < binding.length && binding.charAt(after) === ':') continue;
        names[match[0]] = true;
      }
    }
    return names;
  }
  function functionScopeRanges(text, mask) {
    var output = [];
    var pattern = /\\bfunction\\b/g;
    var identifier = /[A-Za-z_\$][\\w\$]*/y;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      if (!isCodeRange(mask, match.index, match.index + match[0].length)) {
        continue;
      }
      var cursor = skipSpace(text, match.index + match[0].length);
      identifier.lastIndex = cursor;
      var name = identifier.exec(text);
      if (name) cursor = skipSpace(text, identifier.lastIndex);
      if (text.charAt(cursor) !== '(') continue;
      var parameterEnd = matchingDelimiter(text, mask, cursor, '(', ')');
      if (parameterEnd < 0) continue;
      var bodyStart = skipSpace(text, parameterEnd + 1);
      if (text.charAt(bodyStart) !== '{') continue;
      var bodyEnd = matchingDelimiter(text, mask, bodyStart, '{', '}');
      if (bodyEnd < 0) continue;
      output.push({
        bodyStart: bodyStart,
        bodyEnd: bodyEnd,
        parameters: text.substring(cursor + 1, parameterEnd)
      });
    }
    var arrowPattern = /=>/g;
    while ((match = arrowPattern.exec(text)) !== null) {
      if (!isCodeRange(mask, match.index, match.index + match[0].length)) {
        continue;
      }
      var parameterEnd = skipSpaceBackward(text, match.index - 1);
      if (parameterEnd < 0) continue;
      var parameters = null;
      if (text.charAt(parameterEnd) === ')') {
        var parameterStart = matchingDelimiterBackward(
          text, mask, parameterEnd, '(', ')'
        );
        if (parameterStart >= 0) {
          parameters = text.substring(parameterStart + 1, parameterEnd);
        }
      } else {
        var parameterStart = parameterEnd;
        while (parameterStart >= 0 &&
            identifierPart(text.charAt(parameterStart))) {
          parameterStart--;
        }
        parameterStart++;
        if (parameterStart <= parameterEnd &&
            identifierStart(text.charAt(parameterStart))) {
          parameters = text.substring(parameterStart, parameterEnd + 1);
        }
      }
      if (parameters == null) continue;
      var bodyStart = skipSpace(text, match.index + match[0].length);
      if (text.charAt(bodyStart) !== '{') continue;
      var bodyEnd = matchingDelimiter(text, mask, bodyStart, '{', '}');
      if (bodyEnd < 0) continue;
      output.push({
        bodyStart: bodyStart,
        bodyEnd: bodyEnd,
        parameters: parameters
      });
    }
    return output;
  }
  function rewriteParameterShadowing(text) {
    var mask = scanCodeMask(text);
    var scopes = functionScopeRanges(text, mask);
    var edits = [];
    for (var scopeIndex = 0; scopeIndex < scopes.length; scopeIndex++) {
      var scope = scopes[scopeIndex];
      var names = parameterNames(scope.parameters);
      if (!Object.keys(names).length) continue;
      var depth = 0;
      for (var at = scope.bodyStart + 1; at < scope.bodyEnd; at++) {
        if (!isCodeRange(mask, at, at + 1)) continue;
        var character = text.charAt(at);
        if (character === '{') {
          depth++;
          continue;
        }
        if (character === '}') {
          if (depth > 0) depth--;
          continue;
        }
        if (depth !== 0) continue;
        var declaration = /\\b(let|const)\\s+([A-Za-z_\$][\\w\$]*)/.exec(
          text.substring(at)
        );
        if (!declaration || declaration.index !== 0 ||
            !names[declaration[2]]) {
          continue;
        }
        edits.push({
          start: at,
          end: at + declaration[1].length
        });
        at += declaration[0].length - 1;
      }
    }
    return applyEdits(text, edits);
  }
  function rewriteImplicitLoopLexicalConflicts(text) {
    var mask = scanCodeMask(text);
    var scopes = functionScopeRanges(text, mask);
    var loopPattern =
      /\\bfor\\s*\\(\\s*([A-Za-z_\$][\\w\$]*)\\s+(?:in|of)\\b/g;
    var declarationPattern =
      /\\b(let|const)\\s+([A-Za-z_\$][\\w\$]*)/g;
    var loops = [];
    var match;
    while ((match = loopPattern.exec(text)) !== null) {
      if (!isCodeRange(mask, match.index, match.index + match[0].length)) {
        continue;
      }
      var containing = [];
      for (var at = 0; at < scopes.length; at++) {
        if (match.index > scopes[at].bodyStart &&
            match.index < scopes[at].bodyEnd) {
          containing.push(scopes[at]);
        }
      }
      containing.sort(function(left, right) {
        return (left.bodyEnd - left.bodyStart) -
          (right.bodyEnd - right.bodyStart);
      });
      loops.push({
        name: match[1],
        nameStart: match.index + match[0].indexOf(match[1]),
        scopeStart: containing.length ? containing[0].bodyStart : 0,
        scopeEnd: containing.length ? containing[0].bodyEnd : text.length
      });
    }
    if (!loops.length) return text;
    var edits = [];
    var rewritten = {};
    loops.forEach(function(loop) {
      var loopKey = loop.scopeStart + ':' + loop.name;
      if (rewritten[loopKey]) return;
      declarationPattern.lastIndex = 0;
      var declaration;
      while ((declaration = declarationPattern.exec(text)) !== null) {
        if (declaration[2] !== loop.name ||
            declaration.index <= loop.nameStart ||
            declaration.index >= loop.scopeEnd ||
            !isCodeRange(
              mask,
              declaration.index,
              declaration.index + declaration[0].length
            )) {
          continue;
        }
        var declarationScopes = [];
        for (var scopeIndex = 0;
            scopeIndex < scopes.length;
            scopeIndex++) {
          if (declaration.index > scopes[scopeIndex].bodyStart &&
              declaration.index < scopes[scopeIndex].bodyEnd) {
            declarationScopes.push(scopes[scopeIndex]);
          }
        }
        declarationScopes.sort(function(left, right) {
          return (left.bodyEnd - left.bodyStart) -
            (right.bodyEnd - right.bodyStart);
        });
        var declarationScopeStart =
          declarationScopes.length ? declarationScopes[0].bodyStart : 0;
        if (declarationScopeStart !== loop.scopeStart) continue;
        rewritten[loopKey] = true;
        edits.push({start: loop.nameStart, end: loop.nameStart, text: 'var '});
        edits.push({
          start: declaration.index,
          end: declaration.index + declaration[1].length,
          text: 'var'
        });
        break;
      }
    });
    return applyImplicitLoopEdits(text, edits);
  }
  function applyImplicitLoopEdits(text, edits) {
    edits.sort(function(left, right) { return right.start - left.start; });
    var output = text;
    for (var at = 0; at < edits.length; at++) {
      output = output.substring(0, edits[at].start) + edits[at].text +
        output.substring(edits[at].end);
    }
    return output;
  }
  function rewriteLexicalVarConflicts(text) {
    var mask = scanCodeMask(text);
    var scopes = functionScopeRanges(text, mask);
    var declarations = [];
    var pattern = /\\b(let|const|var)\\s+([A-Za-z_\$][\\w\$]*)/g;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      if (!isCodeRange(mask, match.index, match.index + match[0].length)) {
        continue;
      }
      var containing = [];
      for (var at = 0; at < scopes.length; at++) {
        if (match.index > scopes[at].bodyStart &&
            match.index < scopes[at].bodyEnd) {
          containing.push(scopes[at]);
        }
      }
      containing.sort(function(left, right) {
        return (left.bodyEnd - left.bodyStart) -
          (right.bodyEnd - right.bodyStart);
      });
      declarations.push({
        keyword: match[1],
        name: match[2],
        start: match.index,
        scopeStart: containing.length ? containing[0].bodyStart : 0,
        scopeEnd: containing.length ? containing[0].bodyEnd : text.length
      });
    }
    var groups = {};
    for (var index = 0; index < declarations.length; index++) {
      var item = declarations[index];
      var key = item.scopeStart + ':' + item.scopeEnd + ':' + item.name;
      (groups[key] || (groups[key] = [])).push(item);
    }
    var edits = [];
    Object.keys(groups).forEach(function(key) {
      var values = groups[key];
      var hasVar = values.some(function(item) { return item.keyword === 'var'; });
      var hasLexical = values.some(function(item) {
        return item.keyword === 'let' || item.keyword === 'const';
      });
      if (!hasVar || !hasLexical) return;
      values.forEach(function(item) {
        if (item.keyword === 'var') return;
        edits.push({
          start: item.start,
          end: item.start + item.keyword.length
        });
      });
    });
    return applyEdits(text, edits);
  }
  function applyEdits(text, edits) {
    edits.sort(function(left, right) { return right.start - left.start; });
    var output = text;
    for (var at = 0; at < edits.length; at++) {
      output = output.substring(0, edits[at].start) + 'var' +
        output.substring(edits[at].end);
    }
    return output;
  }
  value = replaceCode(
    value,
    /([(,]\\s*)\\[([^\\]\\r\\n]+)\\]\\s*=>/g,
    function(match) { return match[1] + '([' + match[2] + ']) =>'; },
    false
  );
  value = replaceCode(
    value,
    /\\b(?:let|const)\\s+([A-Za-z_\$][\\w\$]*)\\s*=\\s*\\1\\b/g,
    function(match) { return match[1] + ' = ' + match[1]; },
    false
  );
  value = replaceCode(
    value,
    /(\\b(?:let|const)\\s+[A-Za-z_\$][\\w\$]*)\\s*,\\s*([A-Za-z_\$][\\w\$]*)\\s*=\\s*\\2\\b/g,
    function(match) { return match[1] + '; ' + match[2] + ' = ' + match[2]; },
    false
  );
  value = replaceCode(
    value,
    /\\b(?:if|while|for)\\s*\\([^)]*\\)\\s*(let|const)\\b/g,
    function(match) {
      var index = match[0].lastIndexOf(match[1]);
      return match[0].substring(0, index) + 'var' +
        match[0].substring(index + match[1].length);
    },
    false
  );
  value = rewriteImplicitLoopLexicalConflicts(value);
  value = rewriteParameterShadowing(value);
  return rewriteLexicalVarConflicts(value);
}
// ---------------------------------------------------------------------------
// 883 execution phase. `allFunctions` (our host APIs + java shim above) has
// already been evaluated. Hikerurl and plugin.js are evaluated only after
// MY_RULE exists, and goPreRule() runs synchronously at Hikerurl's tail.
// ---------------------------------------------------------------------------
const MY_PRE_LINE = $preBodyLineCount;
$allFunctionsPrelude
function __hikerRequireJsForward(modulePath, importParam, headers, time) {
  if (!globalThis.\$ || typeof globalThis.\$.require !== 'function') {
    throw new Error('requirejs 尚未初始化');
  }
  return globalThis.\$.require(modulePath, importParam, headers, time);
}
globalThis.requirejs = __hikerRequireJsForward;
$beforeRulePrelude
$rulePrelude
$hikerUrl
Object.assign(globalThis.requirejs, globalThis.\$.require);
$plugin
$latePrelude
var __hikerUserReturn;
var __hikerUserSource = ${jsonEncode(userScript)};
try {
  // Rhino evaluates Hiker's rule body in the script's top-level scope. A
  // wrapper function changes `var`/`let` visibility and makes an inner
  // eval unable to see values such as `var 网站`.
  __hikerUserReturn = eval(__hikerUserSource);
} catch (__hikerEvalError) {
  var __hikerEvalMessage = String(__hikerEvalError).toLowerCase();
  var __hikerNeedsFunction = (
    __hikerEvalMessage.indexOf('return not in function') >= 0 ||
    __hikerEvalMessage.indexOf('return not in a function') >= 0 ||
    __hikerEvalMessage.indexOf('return outside of function') >= 0 ||
    __hikerEvalMessage.indexOf('return statement') >= 0
  );
  var __hikerNeedsLegacyDeclarations = (
    __hikerEvalMessage.indexOf('invalid redefinition') >= 0 ||
    __hikerEvalMessage.indexOf('redeclaration') >= 0 ||
    __hikerEvalMessage.indexOf('lexical declarations can\\'t appear') >= 0 ||
    __hikerEvalMessage.indexOf('is not initialized') >= 0
  );
  if (!__hikerNeedsFunction && !__hikerNeedsLegacyDeclarations) {
    throw __hikerEvalError;
  }
  var __hikerRetrySource = __hikerNeedsLegacyDeclarations
    ? __hikerLegacyDeclarationSource(__hikerUserSource)
    : __hikerUserSource;
  if (__hikerNeedsFunction) {
    __hikerUserReturn = new Function(__hikerRetrySource).call(globalThis);
  } else {
    __hikerUserReturn = eval(__hikerRetrySource);
  }
}
if (MY_TYPE === 'eval' && !__hikerOutput.resultSet && __hikerUserReturn !== void 0) {
  if (typeof __hikerUserReturn === 'string') {
    var __hikerReturnText = __hikerUserReturn.trim();
    if (__hikerReturnText && __hikerReturnText !== 'hiker://empty') {
      __hikerOutput.actionUrl = __hikerReturnText;
    }
  } else {
    __hikerOutput.result = __hikerUserReturn;
    __hikerOutput.resultSet = true;
  }
}
if (Array.isArray(globalThis.__hikerDeferredCallbacks)) {
  while (globalThis.__hikerDeferredCallbacks.length > 0) {
    var __hikerDeferredCallback =
        globalThis.__hikerDeferredCallbacks.shift();
    if (typeof __hikerDeferredCallback === 'function') {
      __hikerDeferredCallback();
    }
  }
}
if (!__hikerOutput.resultSet && __hikerOutput.preData) {
  __hikerOutput.result = __hikerOutput.preData;
  __hikerOutput.resultSet = true;
  __hikerOutput.preData = null;
}
if (__hikerOutput.reverseItems && __hikerOutput.result &&
    Array.isArray(__hikerOutput.result.data)) {
  __hikerOutput.result.data.reverse();
}
} catch (__hikerError) {
  __hikerOutput.error = String(__hikerError);
  if (__hikerError && __hikerError.stack) {
    __hikerOutput.error += '\\n' + String(__hikerError.stack);
  }
}
JSON.stringify({output: __hikerOutput});
''';
    final scriptLines = script.split('\n');
    final String text;
    if (quickEngine != null) {
      final result = quickEngine.evaluate(script);
      text = result is String ? result : jsonEncode(result);
    } else {
      final result = flutterEngine!.evaluate(script);
      if (result.isError) {
        return jsonEncode({
          'output': {'error': result.stringResult},
          'warnings': warnings,
        });
      }
      text = result.stringResult;
    }
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      final errorText = decoded['output'] is Map
          ? (decoded['output'] as Map)['error']?.toString() ?? ''
          : '';
      final stackLine = RegExp(
        r'script\.js:(\d+):',
      ).firstMatch(errorText)?.group(1);
      final lineNumber = int.tryParse(stackLine ?? '');
      if (lineNumber != null &&
          lineNumber > 0 &&
          lineNumber <= scriptLines.length) {
        decoded['debugLine'] = scriptLines[lineNumber - 1].trim();
      }
      decoded['warnings'] = warnings;
      return jsonEncode(decoded);
    }
    return text;
  } finally {
    quickEngine?.dispose();
    flutterEngine?.dispose();
  }
}

const hikerColumnTypes = <String>[
  'text_1',
  'text_2',
  'text_3',
  'text_4',
  'text_5',
  'text_center_1',
  'movie_1',
  'movie_2',
  'movie_3',
  'movie_1_left_pic',
  'movie_1_vertical_pic',
  'movie_1_vertical_pic_blur',
  'movie_3_marquee',
  'pic_1',
  'pic_2',
  'pic_3',
  'pic_1_full',
  'pic_1_center',
  'pic_3_square',
  'pic_1_card',
  'pic_2_card',
  'icon_1_search',
  'icon_2',
  'icon_2_round',
  'icon_3_round_fill',
  'icon_3_fill',
  'icon_small_3',
  'icon_4',
  'icon_4_card',
  'icon_small_4',
  'icon_round_4',
  'icon_round_small_4',
  'icon_5',
  'icon_5_no_crop',
  'long_text',
  'rich_text',
  'avatar',
  'text_icon',
  'x5_webview_single',
  'video',
  'header',
  'footer',
  'line',
  'line_blank',
  'blank_block',
  'big_blank_block',
  'flex_button',
  'scroll_button',
  'card_pic_2',
  'card_pic_3',
  'card_pic_3_center',
  'card_pic_1',
  'card_pic_2_2',
  'card_pic_2_2_left',
  'input',
  'big_big_blank_block',
  'icon_1_left_pic',
];

const hikerApiNames = <String>[
  '_findItem',
  '_findItemsByCls',
  '_pd',
  '_pdfa',
  '_pdfh',
  '_pdfl',
  'addItemAfter',
  'addItemBefore',
  'addListener',
  'addWebProxyRule',
  'aesDecode',
  'aesEncode',
  'back',
  'backToHome',
  'base64Decode',
  'base64Encode',
  'batchCacheM3u8',
  'batchExecute',
  'batchFetch',
  'bcm',
  'be',
  'bf',
  'buildUrl',
  'buildWebDav',
  'cacheCode0',
  'cacheM3u8',
  'checkPrivacyPassword',
  'clearItem',
  'clearMyVar',
  'clearPublicItem',
  'clearVar',
  'closeMe',
  'confirm',
  'copy',
  'copyFiles',
  'createQRCode',
  'createQRCodeToFile',
  'decodeStr',
  'deleteCache',
  'deleteFile',
  'deleteItem',
  'deleteItemByCls',
  'downloadFile',
  'encodeStr',
  'error',
  'evalPrivateJS',
  'ewr',
  'executeWebRule',
  'exist',
  'fc',
  'fcbw',
  'fetch',
  'fetchCache',
  'fetchCodeByWebView',
  'fetchCookie',
  'fetchPC',
  'fileExist',
  'findJavaClass',
  'fixM3u8',
  'getAppVersion',
  'getCode',
  'getColTypes',
  'getCookie',
  'getCpuAbi',
  'getCryptoJS',
  'getCurrentActivity',
  'getEpubChapters',
  'getEpubContent0',
  'getEpubMetadata',
  'getHome',
  'getHomeSub',
  'getIP',
  'getItem',
  'getJsLazyPlugin',
  'getJsPlugin',
  'getLastRules',
  'getMyVar',
  'getPageTitle',
  'getParam',
  'getPastes',
  'getPath',
  'getPrivacyPasswordLen',
  'getPrivateJS',
  'getPublicItem',
  'getResCode',
  'getRuleCount',
  'getSearchMode',
  'getUaObject',
  'getUrl',
  'getVar',
  'hasHomeSub',
  'hexToBase64',
  'hexToBytes',
  'hideLoading',
  'initChaquopy',
  'ipping',
  'isLogin',
  'isShorthand',
  'isVideoOrMusic',
  'joinUrl',
  'justTestSign',
  'listen',
  'listMyVarKeys',
  'loadJavaClass',
  'log',
  'md5',
  'openAppIntent',
  'parseDom',
  'parseDomForArray',
  'parseDomForHtml',
  'parsePaste',
  'pd',
  'pdfa',
  'pdfh',
  'png2Ts',
  'post',
  'postPC',
  'postRequest',
  'proxyClearM3u8',
  'publishRule',
  'putMyVar',
  'putVar',
  'putVar2',
  'rc',
  'readFile',
  'refresh',
  'refreshPage',
  'refreshReadData',
  'refreshVideoSource',
  'refreshVideoUrl',
  'refreshWebProxyRule',
  'refreshX5Desc',
  'refreshX5WebView',
  'registerDNS',
  'registerTask',
  'removeWebProxyRule',
  'request',
  'require',
  'requireCache',
  'requireDownload',
  'rsaDecrypt',
  'rsaEncrypt',
  'saveFile',
  'saveImage',
  'searchContains',
  'setError',
  'setHomeResult',
  'setItem',
  'setLastChapterResult',
  'setLastChapterRule',
  'setPageParams',
  'setPagePicUrl',
  'setPageReverse',
  'setPageTitle',
  'setPreResult',
  'setPublicItem',
  'setResult',
  'setSearchMode',
  'setSearchResult',
  'setStrResult',
  'shareDirectory',
  'sharePaste',
  'showLoading',
  'showSelectOptions',
  'startProxyServer',
  'startQRScanPage',
  'syncExecute',
  'toast',
  'toCorrectJSONString',
  'unRegisterTask',
  'updateItem',
  'writeFile',
  'writeHexFile',
  'xpa',
  'xpath',
  'xpathArray',
];

Map<String, dynamic> _bridgeRequest(
  int port,
  String token,
  String method,
  List<dynamic> args,
) {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      return _bridgeRequestOnce(port, token, method, args);
    } on SocketException catch (error) {
      final retryable =
          error.message.contains('truncated') &&
          _retryableBridgeMethods.contains(method);
      if (!retryable || attempt > 0) rethrow;
    }
  }
  throw const SocketException('Hiker host request retry exhausted');
}

const _retryableBridgeMethods = <String>{
  'fetch',
  'request',
  'fetchCookie',
  'getResCode',
  'getCode',
  'getCookie',
  'getItem',
  'getPublicItem',
  'getVar',
  'getMyVar',
  'listMyVarKeys',
  'readFile',
  'fileExist',
  'getPath',
  'fetchCache',
  'cacheM3u8',
  'getLastRules',
  'getRuleCount',
  'getIP',
  'getCpuAbi',
  'getAppVersion',
  'getPastes',
  'parsePaste',
};

Map<String, dynamic> _bridgeRequestOnce(
  int port,
  String token,
  String method,
  List<dynamic> args,
) {
  RawSynchronousSocket? socket;
  try {
    socket = RawSynchronousSocket.connectSync('127.0.0.1', port);
    final payload = utf8.encode(
      jsonEncode({'token': token, 'method': method, 'args': args}),
    );
    final lengthBytes = ByteData(4)..setUint32(0, payload.length);
    socket.writeFromSync([...lengthBytes.buffer.asUint8List(), ...payload]);

    final builder = BytesBuilder(copy: true);
    final scratch = Uint8List(16384);
    var emptyReads = 0;
    while (builder.length < 4) {
      final count = socket.readIntoSync(scratch);
      if (count < 0) break;
      if (count == 0) {
        if (++emptyReads > 1000) break;
        sleep(const Duration(milliseconds: 1));
        continue;
      }
      emptyReads = 0;
      builder.add(Uint8List.sublistView(scratch, 0, count));
    }
    final headerBytes = builder.takeBytes();
    if (headerBytes.length < 4) {
      throw const SocketException('Hiker host response frame missing');
    }
    final responseLength = ByteData.sublistView(
      Uint8List.fromList(headerBytes.sublist(0, 4)),
    ).getUint32(0);
    if (responseLength > 64 * 1024 * 1024) {
      throw const SocketException('Hiker host response frame is too large');
    }
    final responseBuilder = BytesBuilder(copy: true)
      ..add(headerBytes.sublist(4));
    emptyReads = 0;
    while (responseBuilder.length < responseLength) {
      final count = socket.readIntoSync(scratch);
      if (count < 0) break;
      if (count == 0) {
        if (++emptyReads > 1000) break;
        sleep(const Duration(milliseconds: 1));
        continue;
      }
      emptyReads = 0;
      final remaining = responseLength - responseBuilder.length;
      responseBuilder.add(
        Uint8List.sublistView(
          scratch,
          0,
          count > remaining ? remaining : count,
        ),
      );
    }
    final responseBytes = responseBuilder.takeBytes();
    if (responseBytes.length < responseLength) {
      throw const SocketException('Hiker host response frame truncated');
    }
    final bodyBytes = Uint8List.sublistView(responseBytes, 0, responseLength);
    final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
    return decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : {'result': decoded};
  } finally {
    socket?.closeSync();
  }
}

int _lineCount(String value) => '\n'.allMatches(value).length + 1;

String? _prefetchUrl(String resolvedUrl) {
  var value = resolvedUrl.trim();
  final separator = value.lastIndexOf('##');
  if (separator >= 0) value = value.substring(separator + 2);
  final spec = HikerUrlCodec.parseRequest(value);
  final requestUrl = HikerUrlCodec.requestUrlWithoutFragment(spec.url);
  final uri = Uri.tryParse(requestUrl);
  if (uri != null &&
      uri.scheme == 'hiker' &&
      (requestUrl.startsWith('hiker://home') ||
          requestUrl == 'hiker://bookmark')) {
    return requestUrl;
  }
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  return value;
}

String _prefetchUserAgent(String value) {
  final normalized = value.trim();
  switch (normalized.toLowerCase()) {
    case '':
    case 'auto':
    case 'mobile':
    case 'mob':
      return HikerScriptBuilder.mobileUa;
    case 'pc':
      return HikerScriptBuilder.pcUa;
    default:
      return normalized;
  }
}

String? _headerValue(Map<String, String> headers, String name) {
  final target = name.toLowerCase();
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == target) {
      final value = entry.value.trim();
      return value.isEmpty ? null : value;
    }
  }
  return null;
}

String _listenerScript(String source, String input) {
  final trimmed = source.trim();
  final isFunction =
      trimmed.startsWith('function') ||
      RegExp(
        r'^(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>',
      ).hasMatch(trimmed);
  if (!isFunction) return trimmed;
  return 'return ($trimmed)(${jsonEncode(input)});';
}

class _HikerListener {
  const _HikerListener(this.context, this.source);

  final HikerExecutionContext context;
  final String source;
}

class _HikerTask {
  _HikerTask(this.context, this.source, this.timer);

  final HikerExecutionContext context;
  final String source;
  final Timer timer;
  bool running = false;
}
