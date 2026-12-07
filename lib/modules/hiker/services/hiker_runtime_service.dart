import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qjs_ultra/qjs_ultra.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/t4/services/qjs_catvod_runtime_js.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

class HikerRuntimeService {
  HikerRuntimeService(
    this.store, {
    this.libraryPathOverride,
  });

  final HikerRuleStore store;
  final String? libraryPathOverride;

  String? _hikerUrlSource;
  String? _pluginSource;

  Future<HikerExecutionResult> execute(
    HikerExecutionContext context,
  ) async {
    if (!Platform.isWindows && !Platform.isAndroid) {
      return const HikerExecutionResult(
        error: '当前平台尚未启用 Hiker JavaScript 后端',
      );
    }
    final libraryPath = await _resolveLibraryPath();
    final sources = await _loadSources();
    final program = HikerScriptBuilder.build(context);
    final bridge = await HikerHostBridge.open(store, context.rule.title);
    final hostPort = bridge.port;
    final hostToken = bridge.token;
    try {
      final result = await Isolate.run(
        () => _runScriptWorker({
          'libraryPath': libraryPath,
          'hostPort': hostPort,
          'hostToken': hostToken,
          'program': program.script,
          'userLine': program.userLine,
          'hikerUrl': sources.$1,
          'plugin': sources.$2,
        }),
      );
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
        actionUrl: output['actionUrl']?.toString(),
        error: outputError == null
            ? null
            : [
                outputError,
                if (debugLine != null) '出错脚本行：$debugLine',
                if (allWarnings.isNotEmpty) ...allWarnings,
              ].join('\n'),
        warnings: allWarnings,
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

  Future<(String, String)> _loadSources() async {
    _hikerUrlSource ??= await rootBundle.loadString(
      'assets/hiker/Hikerurl.compat.js',
    );
    _pluginSource ??= await rootBundle.loadString('assets/hiker/plugin.js');
    return (_hikerUrlSource!, _pluginSource!);
  }
}

Future<String> _runScriptWorker(Map<String, dynamic> payload) async {
  final engine = QuickjsEngine.createWith(
    const JsEngineConfig(
      stackSize: 1024 * 1024,
      memoryLimit: 192 * 1024 * 1024,
      timeoutMs: 90 * 1000,
    ),
    libPath: payload['libraryPath'] as String,
  );
  final hostPort = payload['hostPort'] as int;
  final hostToken = payload['hostToken'] as String;
  final warnings = <String>[];
  try {
    engine
      ..setConsoleSink((message) {
        if (!message.contains('[GTRACE]')) {
          debugPrint('[Hiker][console] $message');
          if (warnings.length < 20) {
            warnings.add('console: $message');
          }
        }
      })
      ..installTimers()
      ..registerFunction('__hikerHostBridge', (args) {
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
          debugPrint('[Hiker][host:$method] $message');
          throw StateError(message);
        }
        return response['result'];
      });

    final programLines = (payload['program'] as String).split('\n');
    final userLine = payload['userLine'] as int;
    final prelude = programLines.take(userLine - 1).join('\n');
    final userScript = programLines.skip(userLine - 1).join('\n');
    final hikerUrl = payload['hikerUrl'] as String;
    final plugin = payload['plugin'] as String;
    final injectedLineCount =
        _lineCount(hikerUrl) +
        _lineCount(plugin) +
        _lineCount(qjsCatVodHtmlParserJs);
    final adjustedPrelude = prelude.replaceFirst(
      RegExp(r'const MY_PRE_LINE = \d+;'),
      'const MY_PRE_LINE = ${userLine - 1 + injectedLineCount};',
    );
    final script =
        '''
var __hikerOutput = {
  result: null,
  resultSet: false,
  preData: null,
  pageTitle: '',
  pagePic: '',
  actionUrl: '',
  error: null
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
}
function setHomeResult(value) { setResult(value); }
function setSearchResult(value) { setResult(value); }
function setPreResult(value) {
  if (MY_TYPE === 'lastChapter' || MY_TYPE === 'search') return;
  __hikerOutput.preData = Array.isArray(value) ? {data: value} : value;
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
  if (!result || !Array.isArray(result.data)) {
    if (!create) return null;
    result = {data: []};
    __hikerOutput.result = result;
    __hikerOutput.resultSet = true;
  }
  return result.data;
}
function __hikerItems(value) {
  if (Array.isArray(value)) return value;
  return value == null ? [] : [value];
}
globalThis._findItem = function(url) {
  var data = __hikerResultData(false) || [];
  for (var i = 0; i < data.length; i++) {
    if (String(data[i] && data[i].url || '') === String(url || '')) return data[i];
  }
  return null;
};
globalThis._findItemsByCls = function(cls) {
  var data = __hikerResultData(false) || [];
  return data.filter(function(item) {
    return String(item && (item.col_type || item.type) || '') === String(cls || '');
  });
};
globalThis.addItemAfter = function(url, value) {
  var data = __hikerResultData(true);
  var index = data.findIndex(function(item) {
    return String(item && item.url || '') === String(url || '');
  });
  var at = index < 0 ? data.length : index + 1;
  data.splice.apply(data, [at, 0].concat(__hikerItems(value)));
  return value;
};
globalThis.addItemBefore = function(url, value) {
  var data = __hikerResultData(true);
  var index = data.findIndex(function(item) {
    return String(item && item.url || '') === String(url || '');
  });
  data.splice.apply(data, [index < 0 ? data.length : index, 0].concat(__hikerItems(value)));
  return value;
};
globalThis.updateItem = function(url, value) {
  var data = __hikerResultData(true);
  for (var i = 0; i < data.length; i++) {
    if (String(data[i] && data[i].url || '') === String(url || '')) {
      data[i] = Object.assign({}, data[i], value || {});
      return data[i];
    }
  }
  return null;
};
globalThis.deleteItem = function(url) {
  var data = __hikerResultData(false);
  if (!data) return;
  for (var i = data.length - 1; i >= 0; i--) {
    if (String(data[i] && data[i].url || '') === String(url || '')) data.splice(i, 1);
  }
};
globalThis.deleteItemByCls = function(cls) {
  var data = __hikerResultData(false);
  if (!data) return;
  for (var i = data.length - 1; i >= 0; i--) {
    if (String(data[i] && (data[i].col_type || data[i].type) || '') === String(cls || '')) data.splice(i, 1);
  }
};
globalThis.findItem = globalThis._findItem;
globalThis.findItemsByCls = globalThis._findItemsByCls;
globalThis.toast = function(value) {
  __hikerCallHost('toast', [String(value == null ? '' : value)]);
};
globalThis.log = function() {
  var text = Array.prototype.map.call(arguments, function(value) {
    return String(value);
  }).join(' ');
  __hikerCallHost('log', [text]);
};
globalThis.print = globalThis.log;
function __hikerPageSource(url) {
  var target = String(url || '');
  if (target.indexOf('hiker://page/') !== 0) return null;
  var path = target.substring('hiker://page/'.length).split('?')[0].split('#')[0];
  if (path === 'fileSelection') {
    return JSON.stringify({
      rule: "js:\$.exports={fileSelection:function(configs){configs=configs||{};var pattern=Number(configs.pattern||0);if(pattern===1){toast('源影桌面端暂不支持目录选择');return 'hiker://empty';}try{var selected=__hikerCallHost('selectFile',[String(configs.fileType||''),pattern]);if(!selected){toast('已取消选择');return 'hiker://empty';}globalThis.PATH=String(selected);input=String(selected);var result='';var callback=String(configs.callback||'');if(callback){var fn=eval('('+callback+')');result=fn();}if(typeof result==='string'&&result){__hikerOutput.actionUrl=result;}return result||'hiker://empty';}catch(e){toast('文件选择失败：'+String(e));return 'hiker://empty';}}};"
    });
  }
  try {
    var pages = MY_RULE && MY_RULE.pages;
    if (typeof pages === 'string') pages = JSON.parse(pages || '[]');
    if (Array.isArray(pages)) {
      for (var i = 0; i < pages.length; i++) {
        if (String(pages[i].path || '') === path) {
          return JSON.stringify({rule: String(pages[i].rule || '')});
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
globalThis.fetchPC = globalThis.fetch;
globalThis.postPC = globalThis.post;
globalThis.getItem = function(key, fallback) {
  return __hikerCallHost('getItem', [String(key), fallback]);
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
  try {
    var target = new URL(url || MY_URL || '');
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
globalThis.base64Encode = function(value) {
  return btoa(unescape(encodeURIComponent(String(value == null ? '' : value))));
};
globalThis.base64Decode = function(value) {
  try { return decodeURIComponent(escape(atob(String(value || '')))); }
  catch (_) { return ''; }
};
globalThis.md5 = function(value) {
  try { return crypto.createHash('md5').update(String(value || '')).digest('hex'); }
  catch (_) { return ''; }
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
globalThis.getPastes = function() { return __hikerCallHost('getPastes', []); };
globalThis.parsePaste = function(url) { return __hikerCallHost('parsePaste', [String(url)]); };
globalThis.sharePaste = function(content, provider) {
  return __hikerCallHost('sharePaste', [String(content), String(provider || '')]);
};
globalThis.getLastRules = function(count) { return __hikerCallHost('getLastRules', [count || 20]); };
globalThis.getRuleCount = function() { return __hikerCallHost('getRuleCount', []); };
globalThis.getColTypes = function() { return ${jsonEncode(hikerColumnTypes)}; };
globalThis.getIP = function() { return __hikerCallHost('getIP', []); };
globalThis.getCookie = function(url) {
  return __hikerCallHost('getCookie', [String(url || MY_URL || '')]);
};
globalThis.getCpuAbi = function() { return __hikerCallHost('getCpuAbi', []); };
globalThis.getAppVersion = function() { return __hikerCallHost('getAppVersion', []); };
globalThis.isLogin = function() { return false; };
globalThis.getSearchMode = function() { return 0; };
globalThis.setSearchMode = function(value) { return __hikerCallHost('setSearchMode', [value]); };
globalThis.searchContains = function(text, key, ignoreCase) {
  return __hikerCallHost('searchContains', [String(text || ''), String(key || ''), ignoreCase === true]);
};
globalThis.isVideoOrMusic = function(url) { return __hikerCallHost('isVideoOrMusic', [String(url)]); };
globalThis.getPrivacyPasswordLen = function() { return 0; };
globalThis.checkPrivacyPassword = function() { return true; };
globalThis.getJsPlugin = function() { return ''; };
globalThis.getJsLazyPlugin = function() { return ''; };
globalThis.getCryptoJS = function() { return globalThis.crypto; };
globalThis.getCurrentActivity = function() { return {}; };
globalThis.__hikerImportDefault = function(module) {
  if (module && typeof module === 'object' && module.default !== undefined) {
    return module.default;
  }
  return module;
};
globalThis.closeMe = function() {};
globalThis.showLoading = function(message) { return __hikerCallHost('showLoading', [String(message || '')]); };
globalThis.hideLoading = function() { return __hikerCallHost('hideLoading', []); };
globalThis.refreshPage = function() {};
globalThis.back = function() {};
globalThis.backToHome = function() {};
globalThis.copy = function(value) { return __hikerCallHost('copy', [String(value || '')]); };
globalThis.confirm = function(title, content) { return __hikerCallHost('confirm', [String(title || ''), String(content || '')]); };
globalThis.showSelectOptions = function(event) { return __hikerCallHost('showSelectOptions', [event || {}]); };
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
$adjustedPrelude
$hikerUrl
if (typeof globalThis.requirejs === 'undefined' && globalThis.\$ && typeof globalThis.\$.require === 'function') {
  globalThis.requirejs = globalThis.\$.require;
  globalThis.require = globalThis.\$.require;
}
$plugin
$qjsCatVodHtmlParserJs
globalThis.parseDomForHtml = globalThis.pdfh;
globalThis.parseDomForArray = globalThis.pdfa;
globalThis.parseDom = globalThis.pd;
globalThis._pdfh = globalThis.pdfh;
globalThis._pdfa = globalThis.pdfa;
globalThis._pd = globalThis.pd;
globalThis._pdfl = globalThis.pdfl;
$userScript
} catch (__hikerError) {
  __hikerOutput.error = String(__hikerError && __hikerError.stack ? __hikerError.stack : __hikerError);
}
JSON.stringify({output: __hikerOutput});
''';
    final scriptLines = script.split('\n');
    final result = engine.evaluate(script);
    final text = result is String ? result : jsonEncode(result);
    if (scriptLines.length >= 243) {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        decoded['debugLine'] = scriptLines[242];
      }
      if (decoded is Map) {
        decoded['warnings'] = warnings;
      }
      return jsonEncode(decoded);
    }
    return text;
  } finally {
    engine.dispose();
  }
}

const hikerColumnTypes = <String>[
  'text_1',
  'text_2',
  'text_3',
  'text_4',
  'text_5',
  'text_center_1',
  'long_text',
  'rich_text',
  'avatar',
  'text_icon',
  'movie_1',
  'movie_2',
  'movie_3',
  'movie_1_left_pic',
  'movie_1_vertical_pic',
  'movie_1_vertical_pic_blur',
  'movie_3_marquee',
  'pic_1',
  'pic_1_full',
  'pic_1_center',
  'pic_1_card',
  'pic_2',
  'pic_2_card',
  'pic_3',
  'pic_3_square',
  'icon_4',
  'icon_4_card',
  'icon_small_4',
  'icon_round_4',
  'icon_round_small_4',
  'icon_5',
  'icon_5_no_crop',
  'icon_2',
  'icon_2_round',
  'icon_small_3',
  'icon_3_fill',
  'icon_3_round_fill',
  'icon_1_search',
  'icon_1_left_pic',
  'card_pic_1',
  'card_pic_2',
  'card_pic_3',
  'card_pic_3_center',
  'card_pic_2_2',
  'card_pic_2_2_left',
  'flex_button',
  'scroll_button',
  'input',
  'line',
  'line_blank',
  'blank_block',
  'big_blank_block',
  'big_big_blank_block',
  'header',
  'footer',
  'x5_webview_single',
  'video',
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
  RawSynchronousSocket? socket;
  try {
    socket = RawSynchronousSocket.connectSync('127.0.0.1', port);
    final payload = utf8.encode(
      jsonEncode({'token': token, 'method': method, 'args': args}),
    );
    final lengthBytes = ByteData(4)..setUint32(0, payload.length);
    socket.writeFromSync([...lengthBytes.buffer.asUint8List(), ...payload]);

    final builder = BytesBuilder(copy: false);
    final scratch = Uint8List(16384);
    while (true) {
      final count = socket.readIntoSync(scratch);
      if (count <= 0) break;
      builder.add(Uint8List.sublistView(scratch, 0, count));
    }
    final responseBytes = builder.takeBytes();
    if (responseBytes.length < 4) {
      throw const SocketException('Hiker host response frame missing');
    }
    final responseLength = ByteData.sublistView(
      Uint8List.fromList(responseBytes.sublist(0, 4)),
    ).getUint32(0);
    if (responseBytes.length < responseLength + 4) {
      throw const SocketException('Hiker host response frame truncated');
    }
    final bodyBytes = Uint8List.sublistView(
      responseBytes,
      4,
      responseLength + 4,
    );
    final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
    return decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : {'result': decoded};
  } finally {
    socket?.closeSync();
  }
}

int _lineCount(String value) => '\n'.allMatches(value).length + 1;
