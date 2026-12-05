import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/utils/storage.dart';
import '../models/play_url.dart';
import '../models/video_detail.dart';
import 'i_spider_service.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/t4/services/qjs_catvod_runtime_js.dart';
import 'package:yuanying/utils/error_formatter.dart';
import 'site_switch_result.dart';

/// CatVod runtime used on iOS (and other platforms without QJS).
///
/// JavaScriptCore cannot load ES modules directly, so this service provides the
/// same runtime surface expected by CatVod rules: CatLib globals, static module
/// imports and optional initialization. Import and init failures must not make
/// otherwise usable rules fail before their first API call.
class CatvodOpenService implements ISpiderService {
  String? _currentKey;
  Map<String, dynamic>? _currentExtMap;
  Map<String, String>? _methodMap;

  bool _isBroken = false;
  bool get isBroken => _isBroken;
  String? _lastSwitchError;

  late JavascriptRuntime _runtime;
  final Dio _reqDio = _createReqDio();

  static String? _catLibSource;
  static String? _htmlParserSource;
  bool _runtimeHelpersReady = false;
  final Set<String> _loadedModules = <String>{};
  HttpServer? _proxyServer;
  int _proxyPort = 0;
  Future<void> _operationChain = Future<void>.value();

  String? get proxyUrl =>
      _proxyPort == 0 ? null : 'http://127.0.0.1:$_proxyPort/proxy';

  /// 防止 _resetRuntime 重入的标志
  bool _resetting = false;

  CatvodOpenService() {
    _runtime = getJavascriptRuntime();
    _initRuntime();
    print('[CatvodOpen] Service created, initial runtime created.');
  }

  static Dio _createReqDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()
          ..idleTimeout = const Duration(seconds: 15)
          ..autoUncompress = true
          ..badCertificateCallback = (cert, host, port) => true;
        return client;
      },
    );
    dio.options.validateStatus = (_) => true;
    return dio;
  }

  void _resetRuntime() {
    try {
      _runtime.dispose();
      print('[CatvodOpen] Old runtime disposed.');
    } catch (e) {
      print('[CatvodOpen] Dispose error: $e');
    }
    _runtime = getJavascriptRuntime();
    _initRuntime();
    _runtimeHelpersReady = false;
    _loadedModules.clear();
    print('[CatvodOpen] New runtime created and initialized.');
  }

  void _safeResetRuntime([Object? expectedRuntime]) {
    if (_resetting) return;
    // 如果调用方提供了快照 runtime，且当前 _runtime 已被他人替换，
    // 则不再重置，避免覆盖其他流程刚建立的新 runtime。
    if (expectedRuntime != null && !identical(_runtime, expectedRuntime)) {
      return;
    }
    _resetting = true;
    try {
      _resetRuntime();
    } finally {
      _resetting = false;
    }
  }

  void _initRuntime() {
    _runtime.evaluate('window = globalThis;');

    _runtime.evaluate('''
      (function() {
        globalThis.print = function() {
          console.log.apply(console, arguments);
        };
        globalThis.log = globalThis.print;
        if (typeof sendMessage === 'undefined') {
          window.sendMessage = function(channel, message) {
            console.error('sendMessage not available');
          };
        }

        if (typeof atob === 'undefined') {
          globalThis.atob = function(input) {
            const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
            let output = '';
            let buffer = 0;
            let bits = 0;
            for (let i = 0; i < input.length; i++) {
              const ch = input.charAt(i);
              if (ch === '=') break;
              const value = chars.indexOf(ch);
              if (value < 0 || value >= 64) continue;
              buffer = (buffer << 6) | value;
              bits += 6;
              if (bits >= 8) {
                bits -= 8;
                output += String.fromCharCode((buffer >> bits) & 0xff);
              }
            }
            return output;
          };
        }

        window.req = async function(url, options) {
          console.log('[CatJS] req called with URL:', url);
          return new Promise((resolve) => {
            const id = Date.now() + '_' + Math.random();
            window._reqCallbacks = window._reqCallbacks || {};
            window._reqCallbacks[id] = resolve;
            if (typeof sendMessage === 'function') {
              sendMessage('catReq', JSON.stringify({id, url, options: options || {}}));
            } else {
              resolve({content: '', headers: {}});
            }
          });
        };

        window._localCallbacks = {};
        window.local = {
          get: async (scope, key) => {
            return new Promise((resolve) => {
              const id = Date.now() + '_' + Math.random();
              window._localCallbacks[id] = resolve;
              if (typeof sendMessage === 'function') {
                sendMessage('catLocalGet', JSON.stringify({id, scope, key}));
              } else {
                resolve(null);
              }
            });
          },
          set: async (scope, key, value) => {
            return new Promise((resolve) => {
              const id = Date.now() + '_' + Math.random();
              window._localCallbacks[id] = resolve;
              if (typeof sendMessage === 'function') {
                sendMessage('catLocalSet', JSON.stringify({id, scope, key, value}));
              } else {
                resolve(null);
              }
            });
          },
          delete: async (scope, key) => {
            return new Promise((resolve) => {
              const id = Date.now() + '_' + Math.random();
              window._localCallbacks[id] = resolve;
              if (typeof sendMessage === 'function') {
                sendMessage('catLocalDelete', JSON.stringify({id, scope, key}));
              } else {
                resolve(null);
              }
            });
          }
        };

        globalThis.req = window.req;
        globalThis.local = window.local;

        // 二进制响应经 JSON 桥传入时先恢复为 Uint8Array。
        window.__catNormalizeResponse = function(value) {
          if (value && value.buffer === 1 && typeof value.content === 'string') {
            const binary = atob(value.content);
            const bytes = new Uint8Array(binary.length);
            for (let i = 0; i < binary.length; i++) {
              bytes[i] = binary.charCodeAt(i);
            }
            value.content = bytes;
          }
          return value;
        };

        var BaseSpider = class BaseSpider {
          constructor() {}
          async fetch(url, options = {}, headers = {}) {
            const reqOptions = {
              method: options.method || 'GET',
              headers: headers || {},
              body: options.body || null,
              timeout: options.timeout || 15000,
            };
            if (reqOptions.method === 'POST' && typeof reqOptions.body === 'object') {
              reqOptions.body = JSON.stringify(reqOptions.body);
              reqOptions.headers['Content-Type'] = 'application/json';
            }
            const response = await req(url, reqOptions);
            let data;
            try {
              data = JSON.parse(response.content);
            } catch(e) {
              data = { content: response.content };
            }
            return { data };
          }
          formatCount(num) {
            if (num > 1e8) return (num / 1e8).toFixed(2) + '亿';
            if (num > 1e4) return (num / 1e4).toFixed(2) + '万';
            return num.toString();
          }
          getSafe(obj, path, defaultValue = '') {
            if (!obj || typeof obj !== 'object') return defaultValue;
            try {
              return path.split('.').reduce((o, key) => {
                if (o == null) return defaultValue;
                return o[key];
              }, obj) ?? defaultValue;
            } catch {
              return defaultValue;
            }
          }
        };
        window.BaseSpider = BaseSpider;
        globalThis.BaseSpider = BaseSpider;
        console.log('[CatJS] BaseSpider defined as global class');
      })();
    ''');

    _runtime.onMessage('catReq', (args) {
      dynamic payload = args;
      if (args is List && args.isNotEmpty) payload = args.first;
      if (payload is Map) payload = jsonEncode(payload);
      if (payload is String && payload.isNotEmpty) handleCatReq(payload);
      return null;
    });
    _runtime.onMessage('catLocalGet', (args) {
      dynamic payload = args;
      if (args is List && args.isNotEmpty) payload = args.first;
      if (payload is Map) payload = jsonEncode(payload);
      if (payload is String && payload.isNotEmpty) {
        unawaited(handleCatLocalGet(payload));
      }
      return null;
    });
    _runtime.onMessage('catLocalSet', (args) {
      dynamic payload = args;
      if (args is List && args.isNotEmpty) payload = args.first;
      if (payload is Map) payload = jsonEncode(payload);
      if (payload is String && payload.isNotEmpty) {
        unawaited(handleCatLocalSet(payload));
      }
      return null;
    });
    _runtime.onMessage('catLocalDelete', (args) {
      dynamic payload = args;
      if (args is List && args.isNotEmpty) payload = args.first;
      if (payload is Map) payload = jsonEncode(payload);
      if (payload is String && payload.isNotEmpty) {
        unawaited(handleCatLocalDelete(payload));
      }
      return null;
    });
  }

  Future<void> _ensureRuntimeHelpers() async {
    if (_runtimeHelpersReady) return;
    _runtimeHelpersReady = true;

    try {
      _catLibSource ??= await rootBundle.loadString('assets/js/lib/cat.js');
      _runtime.evaluate('(function() {\n${_catLibSource!}\n})();');
      _runtime.evaluate('''
        globalThis.cheerio = globalThis.cheerio ||
          (globalThis.cat && globalThis.cat.cheerio) || null;
      ''');
    } catch (error) {
      debugPrint('[CatvodOpen] CatLib 兼容层加载失败: $error');
    }

    try {
      _htmlParserSource ??= qjsCatVodHtmlParserJs;
      _runtime.evaluate(_htmlParserSource!);
    } catch (error) {
      debugPrint('[CatvodOpen] HTML 解析兼容层加载失败: $error');
    }

    try {
      _runtime.evaluate(r'''
        if (typeof globalThis.request === 'undefined') {
          globalThis.request = async function(url, options) {
            const response = await req(url, options || {});
            return response && response.content != null
              ? response.content
              : '';
          };
        }

        if (typeof globalThis.batchFetch === 'undefined') {
          globalThis.batchFetch = async function(items) {
            const list = Array.isArray(items) ? items : [items];
            return Promise.all(list.map(async function(item) {
              if (typeof item === 'string') return request(item);
              const url = item && (item.url || item.href);
              return request(url, item && (item.options || item));
            }));
          };
        }

        if (typeof globalThis.URLSearchParams === 'undefined') {
          globalThis.URLSearchParams = class URLSearchParams {
            constructor(init) {
              this._data = {};
              if (typeof init === 'string') {
                init.replace(/^\?/, '').split('&').forEach((part) => {
                  if (!part) return;
                  const index = part.indexOf('=');
                  const key = index < 0 ? part : part.slice(0, index);
                  const value = index < 0 ? '' : part.slice(index + 1);
                  this.append(decodeURIComponent(key), decodeURIComponent(value));
                });
              } else if (init && typeof init === 'object') {
                Object.keys(init).forEach((key) => this.append(key, init[key]));
              }
            }
            append(key, value) {
              const k = String(key);
              const v = String(value == null ? '' : value);
              if (this._data[k] === undefined) {
                this._data[k] = [v];
              } else {
                this._data[k].push(v);
              }
            }
            set(key, value) {
              this._data[String(key)] = [String(value == null ? '' : value)];
            }
            get(key) {
              const values = this._data[String(key)];
              return values && values.length ? values[0] : null;
            }
            getAll(key) {
              return (this._data[String(key)] || []).slice();
            }
            has(key) {
              return Object.prototype.hasOwnProperty.call(this._data, String(key));
            }
            delete(key) {
              delete this._data[String(key)];
            }
            forEach(callback) {
              Object.keys(this._data).forEach((key) => {
                this._data[key].forEach((value) => callback(value, key, this));
              });
            }
            entries() {
              const values = [];
              this.forEach((value, key) => values.push([key, value]));
              return values[Symbol.iterator]();
            }
            keys() {
              const values = [];
              this.forEach((value, key) => values.push(key));
              return values[Symbol.iterator]();
            }
            values() {
              const values = [];
              this.forEach((value) => values.push(value));
              return values[Symbol.iterator]();
            }
            toString() {
              const values = [];
              this.forEach((value, key) => values.push(
                encodeURIComponent(key) + '=' + encodeURIComponent(value)
              ));
              return values.join('&');
            }
          };
        }

        if (typeof globalThis.getProxy === 'undefined') {
          globalThis.getProxy = function() {
            return globalThis.__catProxyUrl || '';
          };
          globalThis.getProxyUrl = globalThis.getProxy;
        }
        if (typeof globalThis.js2Proxy === 'undefined') {
          globalThis.js2Proxy = async function() { return ''; };
        }
        if (typeof globalThis.md5X === 'undefined' &&
            globalThis.Crypto && globalThis.Crypto.MD5) {
          globalThis.md5X = function(value) {
            return globalThis.Crypto.MD5(String(value)).toString();
          };
          globalThis.md5 = globalThis.md5X;
        }

        var __catLodashBase = globalThis._ || {};
        var __catLodash = function(value) {
          return typeof __catLodashBase === 'function'
            ? __catLodashBase(value)
            : value;
        };
        Object.getOwnPropertyNames(__catLodashBase).forEach(function(key) {
          if (key === 'length' || key === 'name' || key === 'prototype') return;
          try { __catLodash[key] = __catLodashBase[key]; } catch (e) {}
        });
        globalThis._ = __catLodash;
        if (typeof globalThis._.random !== 'function') {
          globalThis._.random = function(min, max) {
            if (max === undefined) { max = min; min = 0; }
            min = Math.ceil(Number(min) || 0);
            max = Math.floor(Number(max) || 0);
            return min + Math.floor(Math.random() * (max - min + 1));
          };
        }
        if (typeof globalThis._.map !== 'function') {
          globalThis._.map = function(collection, callback) {
            if (collection == null) return [];
            if (Array.isArray(collection)) return collection.map(callback);
            return Object.keys(collection).map(function(key) {
              return callback(collection[key], key, collection);
            });
          };
        }
        if (typeof globalThis._.each !== 'function') {
          globalThis._.each = function(collection, callback) {
            globalThis._.map(collection, callback);
            return collection;
          };
          globalThis._.forEach = globalThis._.each;
        }
        if (typeof globalThis._.filter !== 'function') {
          globalThis._.filter = function(collection, callback) {
            if (collection == null) return [];
            if (Array.isArray(collection)) return collection.filter(callback);
            return Object.keys(collection).filter(function(key) {
              return callback(collection[key], key, collection);
            }).map(function(key) { return collection[key]; });
          };
        }
        if (typeof globalThis._.get !== 'function') {
          globalThis._.get = function(object, path, defaultValue) {
            var current = object;
            var parts = Array.isArray(path)
              ? path
              : String(path || '').replace(/\[(\d+)\]/g, '.$1').split('.');
            for (var i = 0; i < parts.length; i++) {
              if (current == null) return defaultValue;
              current = current[parts[i]];
            }
            return current === undefined ? defaultValue : current;
          };
        }
        globalThis.__catModules = globalThis.__catModules || {};
      ''');
    } catch (error) {
      debugPrint('[CatvodOpen] 运行时兼容函数加载失败: $error');
    }
  }

  @override
  String? get currentKey => _currentKey;

  void handleCatReq(String payload) {
    String id = '';
    try {
      final data = jsonDecode(payload);
      id = data['id'] as String;
      final url = data['url'] as String;
      final options = data['options'] as Map<String, dynamic>? ?? {};
      _executeReq(id, url, options);
    } catch (e) {
      if (id.isNotEmpty) {
        _runtime.evaluate('''
          (function() {
            const cb = window._reqCallbacks && window._reqCallbacks["$id"];
            if (cb) {
              cb({ content: '', headers: {} });
              delete window._reqCallbacks["$id"];
            }
          })();
        ''');
      }
    }
  }

  Future<void> handleCatLocalGet(String payload) async {
    try {
      final data = jsonDecode(payload);
      final id = data['id'] as String;
      final scope = data['scope'] as String;
      final key = data['key'] as String;
      final fullKey = 'cat_${scope}_$key';
      final value = GStorage.setting.get(fullKey);
      final encoded = _encodeLocalValue(value);
      _runtime.evaluate('''
        (function() {
          const cb = window._localCallbacks && window._localCallbacks["$id"];
          if (cb) {
            cb($encoded);
            delete window._localCallbacks["$id"];
          }
        })();
      ''');
    } catch (e) {}
  }

  String _encodeLocalValue(dynamic value) {
    if (value == null) return 'null';
    try {
      return jsonEncode(value);
    } catch (_) {
      return jsonEncode(value.toString());
    }
  }

  Future<void> handleCatLocalSet(String payload) async {
    try {
      final data = jsonDecode(payload);
      final id = data['id'] as String;
      final scope = data['scope'] as String;
      final key = data['key'] as String;
      final value = data['value'];
      final fullKey = 'cat_${scope}_$key';
      await GStorage.setting.put(fullKey, value);
      _runtime.evaluate('''
        (function() {
          const cb = window._localCallbacks && window._localCallbacks["$id"];
          if (cb) {
            cb(null);
            delete window._localCallbacks["$id"];
          }
        })();
      ''');
    } catch (e) {}
  }

  Future<void> handleCatLocalDelete(String payload) async {
    try {
      final data = jsonDecode(payload);
      final id = data['id'] as String;
      final scope = data['scope'] as String;
      final key = data['key'] as String;
      final fullKey = 'cat_${scope}_$key';
      await GStorage.setting.delete(fullKey);
      _runtime.evaluate('''
        (function() {
          const cb = window._localCallbacks && window._localCallbacks["$id"];
          if (cb) {
            cb(null);
            delete window._localCallbacks["$id"];
          }
        })();
      ''');
    } catch (e) {}
  }

  Future<void> _executeReq(
    String id,
    String url,
    Map<String, dynamic> options,
  ) async {
    var method = 'GET';
    final headers = <String, String>{};
    String? body;
    String? loggedRequestId;
    DateTime? requestStartedAt;
    try {
      method = (options['method']?.toString() ?? 'GET').toUpperCase();
      final rawHeaders = options['headers'];
      if (rawHeaders is Map) {
        rawHeaders.forEach((key, value) {
          if (value == null) return;
          final name = key.toString();
          final lower = name.toLowerCase();
          if (lower == 'host' ||
              lower == 'content-length' ||
              lower == 'connection') {
            return;
          }
          headers[name] = value is List ? value.join(', ') : value.toString();
        });
      }

      final rawBody = options['body'];
      if (rawBody is String) {
        body = rawBody;
      } else if (rawBody is Map || rawBody is List) {
        body = jsonEncode(rawBody);
        headers.putIfAbsent('Content-Type', () => 'application/json');
      }

      final data = options['data'];
      if (data != null) {
        if (data is Map) {
          body = Uri(queryParameters: Map.from(data)).query;
          headers['Content-Type'] = 'application/x-www-form-urlencoded';
        } else if (data is String) {
          body = data;
        } else {
          body = jsonEncode(data);
          headers['Content-Type'] = 'application/json';
        }
      }

      loggedRequestId = DebugLogService.instance.logRequest(
        method: method,
        url: url,
        headers: headers,
        requestBody: body,
        source: 'catvod',
      );

      requestStartedAt = DateTime.now();
      final startTime = requestStartedAt;
      final response = await _reqDio.request<List<int>>(
        url,
        options: Options(
          method: method,
          headers: headers,
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
        ),
        data: body,
      );
      final duration = DateTime.now().difference(startTime).inMilliseconds;
      final bytes = response.data ?? const <int>[];
      final rawBufferType = options['buffer'];
      final bufferType = rawBufferType is num
          ? rawBufferType.toInt()
          : int.tryParse(rawBufferType?.toString() ?? '');
      final content = bufferType == 1 || bufferType == 2
          ? base64Encode(bytes)
          : utf8.decode(bytes, allowMalformed: true);
      final resultHeaders = response.headers.map.map(
        (key, value) => MapEntry(key, value.join(',')),
      );

      DebugLogService.instance.logResponse(
        requestId: loggedRequestId,
        url: url,
        method: method,
        statusCode: response.statusCode,
        responseHeaders: resultHeaders,
        responseBody: utf8.decode(bytes, allowMalformed: true),
        responseSize: bytes.length,
        source: 'catvod',
        durationMs: duration,
      );

      _resolveReq(
        id,
        content: content,
        headers: resultHeaders,
        statusCode: response.statusCode,
        responseUrl: response.realUri.toString(),
        bufferType: bufferType,
      );
    } catch (error) {
      DebugLogService.instance.logResponse(
        requestId: loggedRequestId,
        url: url,
        method: method,
        statusCode: null,
        responseBody: error.toString(),
        error: error.toString(),
        source: 'catvod',
        durationMs: requestStartedAt == null
            ? null
            : DateTime.now().difference(requestStartedAt).inMilliseconds,
      );
      _resolveReq(
        id,
        content: '',
        headers: {'error': error.toString()},
        statusCode: 500,
        responseUrl: url,
      );
    }
  }

  void _resolveReq(
    String id, {
    required String content,
    required Map<String, String> headers,
    required int? statusCode,
    required String responseUrl,
    dynamic bufferType,
  }) {
    final status = statusCode ?? 500;
    final result = <String, dynamic>{
      'content': content,
      'headers': headers,
      'status': status,
      'statusCode': status,
      'url': responseUrl,
      'ok': status >= 200 && status < 300,
      if (bufferType != null) 'buffer': bufferType,
    };
    _runtime.evaluate('''
      (function() {
        const cb = window._reqCallbacks && window._reqCallbacks["$id"];
        if (cb) {
          cb(window.__catNormalizeResponse(${jsonEncode(result)}));
          delete window._reqCallbacks["$id"];
        }
      })();
    ''');
  }

  Future<String> _rewriteStaticImports(
    String source, {
    String? sourceUri,
  }) async {
    final output = <String>[];
    for (final line in source.split('\n')) {
      final trimmed = line.trim();
      if (!RegExp(r'^import(?:\s|\{)').hasMatch(trimmed)) {
        output.add(line);
        continue;
      }

      final prefix = RegExp(
        r'''^\s*import\s*(?:.*?\s*from\s*)?["'][^"']+["']\s*;?''',
      ).firstMatch(line);
      if (prefix == null) {
        output.add(line);
        continue;
      }

      final replacement = await _importReplacement(
        prefix.group(0)!,
        sourceUri,
      );
      final remainder = line.substring(prefix.end).trim();
      final combined = [
        if (replacement != null && replacement.isNotEmpty) replacement,
        if (remainder.isNotEmpty) remainder,
      ].join(' ');
      if (combined.isNotEmpty) {
        output.add(combined);
      }
    }
    return output.join('\n');
  }

  Future<String?> _importReplacement(
    String importLine,
    String? parentSource,
  ) async {
    final importPattern = RegExp(
      r'''^\s*import\s*(.*?)\s*from\s*['"]([^'"]+)['"]\s*;?\s*$''',
    );
    final sideEffectPattern = RegExp(
      r'''^\s*import\s*['"]([^'"]+)['"]\s*;?\s*$''',
    );

    final match =
        importPattern.firstMatch(importLine) ??
        sideEffectPattern.firstMatch(importLine);
    if (match == null) return null;

    final hasFrom = match.groupCount >= 2 && match.group(2) != null;
    final clause = hasFrom ? (match.group(1) ?? '').trim() : '';
    final specifier = hasFrom ? match.group(2)! : match.group(1)!;

    if (specifier == 'assets://js/lib/cat.js') {
      return _importDeclaration(
        clause,
        'globalThis.cat || globalThis',
        skipSameNames: true,
      );
    }
    if (specifier == 'assets://js/lib/crypto-js.js') {
      return null;
    }
    if (specifier == 'assets://js/lib/cheerio.min.js') {
      final name = clause.split(',').first.trim();
      return name.isEmpty
          ? null
          : 'var $name = (globalThis.cat && globalThis.cat.cheerio) || '
                'globalThis.cheerio;';
    }

    final loaded = await _loadModule(specifier, parentSource);
    if (clause.isEmpty) return null;
    final moduleKey = _moduleKey(specifier, parentSource);
    if (!loaded) {
      debugPrint('[CatvodOpen] 未能加载静态依赖: $specifier');
    }
    return _importDeclaration(
      clause,
      'globalThis.__catModules[${jsonEncode(moduleKey)}] || {}',
    );
  }

  String? _importDeclaration(
    String clause,
    String sourceExpression, {
    bool skipSameNames = false,
  }) {
    if (clause.isEmpty) return null;
    if (!clause.contains('{')) {
      final name = clause.split(',').first.trim();
      return name.isEmpty ? null : 'var $name = $sourceExpression;';
    }
    final namedMatch = RegExp(r'\{([\s\S]*?)\}').firstMatch(clause);
    if (namedMatch == null) return null;
    final declarations = <String>[];
    for (final raw in (namedMatch.group(1) ?? '').split(',')) {
      final parts = raw.trim().split(RegExp(r'\s+as\s+'));
      if (parts.isEmpty || parts.first.trim().isEmpty) continue;
      final sourceName = parts.first.trim();
      final localName = parts.length > 1 ? parts[1].trim() : sourceName;
      if (skipSameNames && sourceName == localName) continue;
      declarations.add(
        'var $localName = ($sourceExpression)[${jsonEncode(sourceName)}];',
      );
    }
    return declarations.isEmpty ? null : declarations.join(' ');
  }

  String _moduleKey(String specifier, String? parentSource) {
    if (specifier.startsWith('http://') ||
        specifier.startsWith('https://') ||
        specifier.startsWith('assets://')) {
      return specifier;
    }
    if (parentSource != null && parentSource.startsWith('http')) {
      return Uri.parse(parentSource).resolve(specifier).toString();
    }
    if (parentSource != null && File(parentSource).existsSync()) {
      return path.normalize(
        path.join(File(parentSource).parent.path, specifier),
      );
    }
    return specifier;
  }

  Future<bool> _loadModule(String specifier, String? parentSource) async {
    final key = _moduleKey(specifier, parentSource);
    if (_loadedModules.contains(key)) return true;
    _loadedModules.add(key);

    try {
      final source = await _readModuleSource(specifier, key);
      if (source == null || source.trim().isEmpty) return false;

      final rewritten = await _rewriteStaticImports(
        source,
        sourceUri: key,
      );
      final moduleCode = _transformModuleExports(rewritten);
      _runtime.evaluate('''
        globalThis.__catModules[${jsonEncode(key)}] = (function() {
          $moduleCode
        })();
      ''');
      return true;
    } catch (error) {
      debugPrint('[CatvodOpen] 加载静态依赖失败 $key: $error');
      _loadedModules.remove(key);
      return false;
    }
  }

  Future<String?> _readModuleSource(
    String specifier,
    String resolvedKey,
  ) async {
    if (specifier.startsWith('assets://')) {
      final assetPath = specifier.replaceFirst('assets://', 'assets/');
      try {
        return await rootBundle.loadString(assetPath);
      } catch (_) {
        return null;
      }
    }
    if (resolvedKey.startsWith('http://') ||
        resolvedKey.startsWith('https://')) {
      final response = await _reqDio.get(
        resolvedKey,
        options: Options(responseType: ResponseType.plain),
      );
      if (response.statusCode != 200) return null;
      return response.data?.toString();
    }
    final file = File(
      resolvedKey.startsWith('file:')
          ? Uri.parse(resolvedKey).toFilePath()
          : resolvedKey,
    );
    return file.existsSync() ? file.readAsString() : null;
  }

  String _transformModuleExports(String source) {
    final exports = <String, String>{};
    final exportBlock = RegExp(r'export\s*\{([\s\S]*?)\}\s*;?');
    var code = source.replaceAllMapped(exportBlock, (match) {
      for (final raw in (match.group(1) ?? '').split(',')) {
        final parts = raw.trim().split(RegExp(r'\s+as\s+'));
        if (parts.isEmpty || parts.first.trim().isEmpty) continue;
        final local = parts.first.trim();
        final exported = parts.length > 1 ? parts[1].trim() : local;
        exports[exported] = local;
      }
      return '';
    });

    final exportDeclaration = RegExp(
      r'export\s+(function|const|let|var)\s+([A-Za-z_$][\w$]*)',
    );
    code = code.replaceAllMapped(exportDeclaration, (match) {
      final name = match.group(2)!;
      exports[name] = name;
      return '${match.group(1)} $name';
    });
    code = code.replaceAll(RegExp(r'export\s+default\s+'), '');

    final returned = exports.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join(', ');
    return '$code\nreturn {$returned};';
  }

  bool _isCompleteExportExpression(String source) {
    final text = source.trim();
    if (text.isEmpty) return false;

    var braces = 0;
    var parentheses = 0;
    var brackets = 0;
    String? quote;
    var escaped = false;
    var lineComment = false;
    var blockComment = false;

    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      final next = i + 1 < text.length ? text[i + 1] : '';

      if (lineComment) {
        if (char == '\n') lineComment = false;
        continue;
      }
      if (blockComment) {
        if (char == '*' && next == '/') {
          blockComment = false;
          i++;
        }
        continue;
      }
      if (quote != null) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        continue;
      }

      if (char == '/' && next == '/') {
        lineComment = true;
        i++;
        continue;
      }
      if (char == '/' && next == '*') {
        blockComment = true;
        i++;
        continue;
      }
      if (char == "'" || char == '"' || char == '`') {
        quote = char;
        continue;
      }
      if (char == '{') {
        braces++;
      } else if (char == '}') {
        braces--;
      } else if (char == '(') {
        parentheses++;
      } else if (char == ')') {
        parentheses--;
      } else if (char == '[') {
        brackets++;
      } else if (char == ']') {
        brackets--;
      }
    }

    return braces == 0 &&
        parentheses == 0 &&
        brackets == 0 &&
        quote == null &&
        !blockComment &&
        (text.endsWith(';') || text.endsWith('}') || text.endsWith(')'));
  }

  Future<void> _loadRule(
    String ruleContent, {
    String? sourceUri,
  }) async {
    _runtime.evaluate('''
      (function() {
        window.__defaultExports = null;
        window.__jsEvalReturn = null;
        window.Spider = undefined;
        window._catApi = null;
        window._reqCallbacks = {};
        window._localCallbacks = {};
        delete window.Spider;
      })();
    ''');
    await _ensureRuntimeHelpers();

    try {
      final rewrittenRule = await _rewriteStaticImports(
        ruleContent,
        sourceUri: sourceUri,
      );
      var lines = rewrittenRule.split('\n');
      var outputLines = <String>[];
      var inDefaultExport = false;
      var buffer = <String>[];

      for (var line in lines) {
        var trimmed = line.trim();

        if (trimmed.startsWith('export function __jsEvalReturn')) {
          line = line.replaceFirst(
            'export function ',
            'window.__jsEvalReturn = function ',
          );
          outputLines.add(line);
          continue;
        }

        if (trimmed.startsWith('export default ')) {
          var rest = line.replaceFirst('export default ', '');
          if (_isCompleteExportExpression(rest)) {
            outputLines.add('window.__defaultExports = $rest');
          } else {
            inDefaultExport = true;
            buffer.add(rest);
          }
          continue;
        }

        if (inDefaultExport) {
          buffer.add(line);
          var combined = buffer.join('\n');
          if (_isCompleteExportExpression(combined)) {
            outputLines.add('window.__defaultExports = $combined');
            inDefaultExport = false;
            buffer.clear();
          }
          continue;
        }

        if (trimmed.contains('export')) {
          if (trimmed.startsWith('export function ')) {
            line = line.replaceFirst('export function ', 'function ');
          } else if (trimmed.startsWith('export const ')) {
            line = line.replaceFirst('export const ', 'const ');
          } else if (trimmed.startsWith('export let ')) {
            line = line.replaceFirst('export let ', 'let ');
          } else if (trimmed.startsWith('export var ')) {
            line = line.replaceFirst('export var ', 'var ');
          } else if (trimmed.startsWith('export {')) {
            continue;
          } else {
            line = line.replaceAll('export', '');
          }
        }
        if (line.isNotEmpty) outputLines.add(line);
      }
      if (inDefaultExport && buffer.isNotEmpty) {
        outputLines.add('window.__defaultExports = ' + buffer.join('\n'));
      }

      final processed = outputLines.join('\n');
      final finalCode = 'var req = window.req;\n' + processed;

      try {
        final evaluation = _runtime.evaluate(finalCode);
        if (evaluation.stringResult.contains('Error:')) {
          debugPrint(
            '[CatvodOpen] Rule evaluation error: ${evaluation.stringResult}',
          );
        }
      } catch (e) {
        debugPrint('[CatvodOpen] Rule evaluate error: $e');
        rethrow;
      }

      var defType = _runtime.evaluate('typeof window.__defaultExports');
      var defVal = _runtime.evaluate('window.__defaultExports');
      if (defType.stringResult != 'object' || defVal.stringResult == 'null') {
        var jsEvalType = _runtime.evaluate('typeof window.__jsEvalReturn');
        if (jsEvalType.stringResult == 'function') {
          _runtime.evaluate('''
            (function() {
              try {
                var obj = window.__jsEvalReturn();
                if (obj && typeof obj === 'object') {
                  window.__defaultExports = obj;
                }
              } catch(e) {}
            })();
          ''');
        }
      }

      final result = _runtime.evaluate('''
        (function() {
          var standardNames = [
            'init', 'home', 'homeVod', 'category', 'detail', 'play',
            'search', 'proxy', 'action'
          ];
          var altNames = {
            home: ['home', 'homeContent'],
            homeVod: ['homeVod', 'homeVodContent'],
            category: ['category', 'categoryContent'],
            detail: ['detail', 'detailContent'],
            play: ['play', 'playerContent'],
            search: ['search', 'searchContent']
          };
          var apiObj = null;
          var methodMap = {};

          if (typeof window.__defaultExports !== 'undefined' && window.__defaultExports !== null) {
            var val = window.__defaultExports;
            if (typeof val === 'function') {
              try { apiObj = val(); } catch(e) {}
            } else if (typeof val === 'object') {
              apiObj = val;
            }
          }

          if (!apiObj && typeof window.__jsEvalReturn !== 'undefined' && window.__jsEvalReturn !== null) {
            var val = window.__jsEvalReturn;
            if (typeof val === 'function') {
              try { apiObj = val(); } catch(e) {}
            } else if (typeof val === 'object') {
              apiObj = val;
            }
          }

          if (!apiObj && typeof window.Spider === 'function') {
            try { apiObj = new window.Spider(); } catch(e) {}
          }

          if (!apiObj || typeof apiObj !== 'object' || apiObj === null) {
            return null;
          }

          for (var i = 0; i < standardNames.length; i++) {
            var std = standardNames[i];
            var candidates = altNames[std] || [std];
            for (var j = 0; j < candidates.length; j++) {
              var name = candidates[j];
              if (typeof apiObj[name] === 'function') {
                methodMap[std] = name;
                break;
              }
            }
          }
          if (Object.keys(methodMap).length === 0) {
            return null;
          }

          window._catApi = apiObj;
          return JSON.stringify(methodMap);
        })();
      ''');

      if (result.stringResult == 'null' || result.stringResult.isEmpty) {
        debugPrint(
          '[CatvodOpen] No API: default=${defType.stringResult}, '
          'defaultValue=${defVal.stringResult}, '
          'eval=${_runtime.evaluate('typeof window.__jsEvalReturn').stringResult}',
        );
        throw Exception('No Cat API functions found');
      }

      final methodMap = jsonDecode(result.stringResult) as Map<String, dynamic>;
      if (methodMap.isEmpty) throw Exception('API object has no methods');

      _methodMap = Map<String, String>.from(
        methodMap.map((k, v) => MapEntry(k, v.toString())),
      );
      print('[CatvodOpen] ✅ Rule loaded, method map: $_methodMap');
    } catch (e) {
      print('[CatvodOpen] ❌ Rule load error: $e');
      rethrow;
    }
  }

  @override
  void setBaseUrl(String url) {}

  @override
  Future<void> switchSite(String apiUrl, String siteKey, {dynamic ext}) {
    return _serial(
      () => _switchSiteInternal(apiUrl, siteKey, ext: ext),
    );
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final previous = _operationChain;
    final completer = Completer<T>();
    _operationChain = () async {
      try {
        await previous;
      } catch (_) {}
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    }();
    return completer.future;
  }

  @override
  Future<SiteSwitchResult> switchSiteSafe(
    String apiUrl,
    String siteKey, {
    dynamic ext,
  }) async {
    try {
      await switchSite(apiUrl, siteKey, ext: ext);
      if (_isBroken) {
        return SiteSwitchResult.failure(
          _lastSwitchError ?? '规则加载失败',
          siteKey: siteKey,
        );
      }
      return SiteSwitchResult.success(siteKey: siteKey);
    } catch (e) {
      return SiteSwitchResult.failure(e.toString(), siteKey: siteKey);
    }
  }

  Future<void> _startProxyServer() async {
    if (_proxyServer != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _proxyServer = server;
    _proxyPort = server.port;
    server.listen(_handleProxyRequest);
  }

  Future<void> _handleProxyRequest(HttpRequest request) async {
    if (request.uri.path != '/proxy') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    try {
      final params = Map<String, String>.from(request.uri.queryParameters);
      final result = await _serial(() => _callProxy(params));
      await _writeProxyResult(request, result);
    } catch (error) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('CatVod proxy failed: $error');
      } finally {
        await request.response.close();
      }
    }
  }

  Future<List<dynamic>> _callProxy(Map<String, String> params) async {
    if (_currentKey == null || !(_methodMap?.containsKey('proxy') ?? false)) {
      return [
        HttpStatus.notFound,
        'text/plain',
        'proxy method unavailable',
      ];
    }

    try {
      final result = await _invokeRaw('proxy', [params]);
      if (result is List) return List<dynamic>.from(result);
      if (result is Map && result['error'] != null) {
        return [
          HttpStatus.internalServerError,
          'text/plain',
          result['error'].toString(),
        ];
      }
      return [
        HttpStatus.internalServerError,
        'text/plain',
        'invalid proxy result',
      ];
    } catch (error) {
      return [
        HttpStatus.internalServerError,
        'text/plain',
        'proxy call failed: $error',
      ];
    }
  }

  Future<dynamic> _invokeRaw(String method, List<dynamic> args) async {
    final runtime = _runtime;
    final actualMethod = _methodMap?[method];
    if (actualMethod == null) {
      throw StateError('Method not found: $method');
    }
    final argsJson = jsonEncode(args);
    final jsCode =
        '''
      (function() {
        try {
          var api = window._catApi || window.__defaultExports;
          if (!api) throw new Error('API not ready');
          var fn = api[${jsonEncode(actualMethod)}];
          if (typeof fn !== 'function') throw new Error('Method not found');
          var result = fn.apply(api, $argsJson);
          if (result && typeof result.then === 'function') {
            return result.then(function(value) {
              return JSON.stringify(value === undefined || value === null
                ? null
                : value);
            }).catch(function(error) {
              return JSON.stringify({
                error: error && error.message
                  ? String(error.message)
                  : String(error)
              });
            });
          }
          return JSON.stringify(result);
        } catch (error) {
          return JSON.stringify({
            error: error && error.message
              ? String(error.message)
              : String(error)
          });
        }
      })();
    ''';

    final jsResult = await runtime.evaluateAsync(jsCode);
    runtime.executePendingJob();
    final finalResult = await runtime
        .handlePromise(jsResult)
        .timeout(const Duration(seconds: 30));
    dynamic parsed = jsonDecode(finalResult.stringResult);
    if (parsed is String) parsed = jsonDecode(parsed);
    return parsed;
  }

  Future<void> _writeProxyResult(
    HttpRequest request,
    List<dynamic> result,
  ) async {
    if (result.length < 3) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write('invalid proxy result');
      await request.response.close();
      return;
    }

    final status = (result[0] as num?)?.toInt() ?? HttpStatus.notFound;
    final contentType = result[1]?.toString() ?? 'application/octet-stream';
    final content = result[2];
    final extraHeaders = result.length > 3 && result[3] is Map
        ? Map<String, String>.from(
            (result[3] as Map).map(
              (key, value) => MapEntry(
                key.toString(),
                value is List ? value.join(', ') : '$value',
              ),
            ),
          )
        : <String, String>{};
    final responseMode = result.length > 4 ? result[4] : null;

    request.response.statusCode = status;
    try {
      request.response.headers.contentType = ContentType.parse(contentType);
    } catch (_) {
      request.response.headers.contentType = ContentType.binary;
    }
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    for (final entry in extraHeaders.entries) {
      final key = entry.key.toLowerCase();
      if (key == 'content-length' ||
          key == 'transfer-encoding' ||
          key == 'connection') {
        continue;
      }
      request.response.headers.set(entry.key, entry.value);
    }

    if ((responseMode == 1 || responseMode == true) && content is String) {
      try {
        request.response.add(base64Decode(content));
      } catch (_) {
        request.response.statusCode = HttpStatus.internalServerError;
      }
      await request.response.close();
      return;
    }
    if (responseMode == 2 && content is String) {
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader, content);
      await request.response.close();
      return;
    }
    if (responseMode == 3 && content is String) {
      try {
        final range = request.headers.value(HttpHeaders.rangeHeader);
        final upstream = await _reqDio.get<ResponseBody>(
          content,
          options: Options(
            responseType: ResponseType.stream,
            headers: {if (range != null) HttpHeaders.rangeHeader: range},
          ),
        );
        request.response.statusCode = upstream.statusCode ?? HttpStatus.ok;
        final upstreamType = upstream.headers.value(
          HttpHeaders.contentTypeHeader,
        );
        if (upstreamType != null && upstreamType.isNotEmpty) {
          try {
            request.response.headers.contentType = ContentType.parse(
              upstreamType,
            );
          } catch (_) {}
        }
        await request.response.addStream(
          (upstream.data as ResponseBody).stream,
        );
      } catch (_) {
        request.response.statusCode = HttpStatus.badGateway;
      }
      await request.response.close();
      return;
    }

    if (content is Uint8List) {
      request.response.add(content);
    } else if (content is List<int>) {
      request.response.add(content);
    } else {
      request.response.write(content?.toString() ?? '');
    }
    await request.response.close();
  }

  Future<void> _disposeProxyServer() async {
    try {
      await _proxyServer?.close(force: true);
    } catch (_) {}
    _proxyServer = null;
    _proxyPort = 0;
  }

  Future<void> _switchSiteInternal(
    String apiUrl,
    String siteKey, {
    dynamic ext,
  }) async {
    print('[CatvodOpen] 🔄 switchSite: $siteKey');

    // 保存旧 runtime 引用，用于成功后 dispose
    final oldRuntime = _runtime;

    // 直接创建新 runtime 并切换，不保存其他旧状态
    final newRuntime = getJavascriptRuntime();
    _runtime = newRuntime;
    _initRuntime();
    _runtimeHelpersReady = false;
    _loadedModules.clear();
    try {
      await _startProxyServer();
      _runtime.evaluate(
        'globalThis.__catProxyUrl = ${jsonEncode(proxyUrl ?? '')};',
      );
    } catch (error) {
      debugPrint('[CatvodOpen] 本地代理启动失败: $error');
    }

    // 直接更新为新站点状态
    _currentKey = siteKey;
    _methodMap = null;
    _isBroken = false;
    _lastSwitchError = null;

    if (ext is String && ext.isNotEmpty) {
      try {
        _currentExtMap = jsonDecode(ext) as Map<String, dynamic>;
      } catch (_) {
        _currentExtMap = null;
      }
    } else {
      _currentExtMap = null;
    }

    try {
      // 加载规则
      if (apiUrl.startsWith('http')) {
        final response = await _reqDio.get(
          apiUrl,
          options: Options(responseType: ResponseType.plain),
        );
        if (response.statusCode != 200) {
          throw Exception('规则下载失败: HTTP ${response.statusCode}');
        }
        final content = response.data as String? ?? '';
        if (content.isEmpty) {
          throw Exception('规则内容为空');
        }
        await _loadRule(content, sourceUri: apiUrl);
      } else if (File(apiUrl).existsSync()) {
        // 本地文件源
        final content = await File(apiUrl).readAsString();
        if (content.isEmpty) {
          throw Exception('本地规则文件为空: $apiUrl');
        }
        print('[CatvodOpen] 本地源文件: $apiUrl (${content.length} chars)');
        await _loadRule(content, sourceUri: apiUrl);
      } else {
        await _loadRule(apiUrl);
      }

      if (_methodMap?.containsKey('init') == true) {
        final initResult = await _callAsync('init', [
          <String, dynamic>{
            'stype': 4,
            'skey': siteKey,
            'sourceKey': siteKey,
            'ext': ext ?? '',
          },
        ], optional: true);
        final initError = initResult['error']?.toString() ?? '';
        if (initError.isNotEmpty) {
          // Many CatVod rules perform optional warm-up in init. Keep loading
          // the source even if that warm-up fails; methods can retry lazily.
          debugPrint('[CatvodOpen] init 非致命错误: $initError');
        }
      }

      // 成功：dispose 旧 runtime
      try {
        oldRuntime.dispose();
        print('[CatvodOpen] Old runtime disposed after successful switch.');
      } catch (e) {
        print('[CatvodOpen] Old runtime dispose error: $e');
      }

      _isBroken = false;
      print('[CatvodOpen] ✅ switchSite completed');
    } catch (e) {
      // 失败：不回滚，标记为 broken
      print('[CatvodOpen] ❌ switchSite error: $e，标记为 broken（不回滚）');

      // 新 runtime 保留（虽然规则加载失败，但 runtime 可用）
      // _currentKey 保持为新站点
      // _methodMap 保持 null（规则未加载成功）
      _isBroken = true;
      _lastSwitchError = e.toString();

      // dispose 旧 runtime，避免资源泄漏
      try {
        oldRuntime.dispose();
      } catch (_) {}

      // 不 rethrow：让调用方正常继续
      // 后续 _callApi 检查 _isBroken，返回错误给 UI
      print('[CatvodOpen] ⚠️ 已进入 broken 状态，key=$siteKey');
    }
  }

  Future<Map<String, dynamic>> _callAsync(
    String method,
    List<dynamic> args, {
    bool optional = false,
  }) async {
    final runtime = _runtime;
    final methodMap = _methodMap;
    if (methodMap == null || !methodMap.containsKey(method)) {
      return {'error': ErrorFormatter.formatScriptError('方法不存在: $method')};
    }

    final actualMethod = methodMap[method]!;
    final argsJson = jsonEncode(args);

    final jsCode =
        '''
      (function() {
        const errorMessage = (e) => {
          if (e && e.message) return String(e.message);
          if (e === undefined || e === null) return '未知脚本错误';
          return String(e);
        };
        try {
          if (typeof window.req === 'undefined') {
            window.req = async function(url, options) {
              return new Promise((resolve) => {
                if (typeof sendMessage !== 'function') {
                  resolve({content: '', headers: {}});
                  return;
                }
                const id = Date.now() + '_' + Math.random();
                window._reqCallbacks = window._reqCallbacks || {};
                window._reqCallbacks[id] = resolve;
                sendMessage('catReq', JSON.stringify({id, url, options: options || {}}));
              });
            };
          }

          var api = window._catApi || window.__defaultExports;
          if (!api) throw new Error('API not ready');

          var fn = api['$actualMethod'];
          if (typeof fn !== 'function') throw new Error('Method not found: $actualMethod');

          var result = fn.apply(api, $argsJson);
          if (result && typeof result.then === 'function') {
            return result
              .then(r => JSON.stringify(r === undefined || r === null ? {} : r))
              .catch(e => JSON.stringify({error: errorMessage(e)}));
          }
          if (result === undefined || result === null) {
            return JSON.stringify({});
          }
          return JSON.stringify(result);
        } catch(e) {
          return JSON.stringify({error: errorMessage(e)});
        }
      })();
    ''';

    try {
      final jsResult = await runtime.evaluateAsync(jsCode);
      runtime.executePendingJob();

      // 关键：handlePromise 加超时，防止挂起的 Promise 永久阻塞业务调用
      final finalResult = await runtime
          .handlePromise(jsResult)
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw TimeoutException('JS Promise 超时（20s）'),
          );

      final raw = finalResult.stringResult;
      try {
        dynamic parsed = _decodeNestedJson(raw);
        parsed = _unwrapDataEnvelope(method, parsed);
        if (parsed is Map) {
          final resultMap = parsed.map(
            (key, value) => MapEntry(key.toString(), value),
          );
          _normalizeContainerFields(resultMap);
          if (resultMap.containsKey('error')) {
            final error = resultMap['error']?.toString().trim() ?? '';
            if (error.isNotEmpty) return {'error': error};
          }
          return resultMap;
        }
        if (parsed is List) {
          return {'list': parsed};
        }
        if (method == 'init' || parsed == null) {
          return const {};
        }
        return {'data': parsed};
      } catch (e) {
        debugPrint('[CatvodOpen] Invalid script result: $raw');
        return {'error': '脚本执行失败：响应解析失败'};
      }
    } on TimeoutException catch (e) {
      debugPrint('[CatvodOpen] _callAsync 超时: $e');
      if (!optional) {
        // 挂起的 Promise 会污染当前 runtime，标记 broken 并重建
        _isBroken = true;
        _safeResetRuntime(runtime);
      }
      return {'error': ErrorFormatter.formatScriptError('脚本执行超时')};
    } catch (e) {
      if (e is String) {
        return {
          'error': e.startsWith('脚本执行失败：') ? e : '脚本执行失败：$e',
        };
      }
      return {'error': ErrorFormatter.formatScriptError(e)};
    }
  }

  dynamic _decodeNestedJson(dynamic value) {
    var current = value;
    for (var depth = 0; depth < 4 && current is String; depth++) {
      final text = current.trim();
      if (!(text.startsWith('{') ||
          text.startsWith('[') ||
          text.startsWith('"'))) {
        break;
      }
      try {
        current = jsonDecode(text);
      } catch (_) {
        break;
      }
    }
    return current;
  }

  dynamic _unwrapDataEnvelope(String method, dynamic value) {
    if (const {
          'home',
          'homeVod',
          'category',
          'detail',
          'search',
        }.contains(method) &&
        value is Map &&
        value.length == 1 &&
        value.containsKey('data')) {
      return _decodeNestedJson(value['data']);
    }
    return value;
  }

  void _normalizeContainerFields(Map<String, dynamic> result) {
    for (final key in const ['class', 'list', 'filters']) {
      final value = result[key];
      if (value is! String) continue;
      final decoded = _decodeNestedJson(value);
      if (decoded is List || decoded is Map) result[key] = decoded;
    }
  }

  Future<Map<String, dynamic>> _callApi(
    String method, {
    List<dynamic> args = const [],
  }) async {
    return _serial(() async {
      if (_isBroken) {
        return {'error': '脚本执行失败：规则未加载，请切换其他源'};
      }
      try {
        return await _callAsync(method, args);
      } catch (error) {
        return {'error': error.toString()};
      }
    });
  }

  @override
  Future<Map<String, dynamic>> fetchHome({int filter = 1}) async {
    final result = await _callApi('home', args: [filter]);
    if (!result.containsKey('error') && !result.containsKey('class')) {
      final preview = result.toString();
      debugPrint(
        '[CatvodOpen] home 缺少 class，keys=${result.keys.toList()} '
        'value=${preview.substring(0, preview.length.clamp(0, 500))}',
      );
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>> fetchCate(
    String cateId,
    int page, {
    String? ext,
  }) async {
    // 快照 _currentExtMap，避免 await 期间被 switchSite 替换
    final extend = Map<String, dynamic>.from(_currentExtMap ?? {});
    if (ext != null && ext.isNotEmpty) {
      try {
        String decodedStr = ext;
        try {
          final decodedBytes = base64Decode(ext);
          decodedStr = utf8.decode(decodedBytes);
        } catch (_) {}
        final parsed = jsonDecode(decodedStr) as Map<String, dynamic>;
        extend.addAll(parsed);
      } catch (_) {}
    }
    return await _callApi('category', args: [cateId, page, null, extend]);
  }

  @override
  Future<Map<String, dynamic>> search(
    String wd,
    int page, {
    int quick = 0,
  }) async {
    return await _callApi('search', args: [wd, quick, page]);
  }

  @override
  Future<VideoDetail?> getDetail({
    required String vodId,
    required String pwd,
  }) async {
    final map = await _callApi('detail', args: [vodId]);
    final list = map['list'];
    if (list is List && list.isNotEmpty) {
      final dataMap = list[0] as Map<String, dynamic>;
      try {
        return VideoDetail.fromJson(dataMap);
      } catch (e) {
        return VideoDetail(
          vodId: dataMap['vod_id']?.toString() ?? vodId,
          vodName: dataMap['vod_name']?.toString() ?? '未命名',
          vodPic: dataMap['vod_pic']?.toString() ?? '',
          vodContent: dataMap['vod_content']?.toString(),
          playSources: _parsePlaySources(dataMap),
        );
      }
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>> fetchDetail(String ids) async {
    return await _callApi('detail', args: [ids]);
  }

  @override
  Future<PlayUrl?> getPlayUrl({
    required String playParams,
    required String flag,
    required String pwd,
  }) async {
    final map = await _callApi('play', args: [flag, playParams, []]);
    final playData = _normalizePlayData(_extractPlayData(map));
    if (playData.containsKey('error') ||
        (!playData.containsKey('parse') &&
            !playData.containsKey('url') &&
            !playData.containsKey('urls'))) {
      return null;
    }
    try {
      final playUrl = PlayUrl.fromJson(playData);
      final url = playUrl.defaultUrl?.trim() ?? '';
      return url.isEmpty ? null : playUrl;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> fetchPlayUrl(String play, {String? flag}) async {
    final map = await _callApi('play', args: [flag ?? '', play, []]);
    return _normalizePlayData(_extractPlayData(map));
  }

  @override
  Future<Map<String, dynamic>> searchDirect({
    required String baseUrl,
    required dynamic ext,
    required String wd,
    required int page,
    int quick = 0,
  }) {
    return search(wd, page, quick: quick);
  }

  List<PlaySource> _parsePlaySources(Map<String, dynamic> map) {
    final from = map['vod_play_from']?.toString() ?? '';
    final url = map['vod_play_url']?.toString() ?? '';
    if (from.isEmpty || url.isEmpty) return [];
    final fromList = from.split('\$\$\$');
    final urlList = url.split('\$\$\$');
    final sources = <PlaySource>[];
    for (int i = 0; i < fromList.length && i < urlList.length; i++) {
      final episodes = _parseEpisodes(urlList[i]);
      if (episodes.isNotEmpty) {
        sources.add(PlaySource(name: fromList[i], episodes: episodes));
      }
    }
    return sources;
  }

  List<Episode> _parseEpisodes(String urlStr) {
    final episodes = <Episode>[];
    for (final part in urlStr.split('#')) {
      if (part.trim().isEmpty) continue;
      final parts = part.split('\$');
      if (parts.length == 2) {
        episodes.add(Episode(name: parts[0], url: parts[1]));
      }
    }
    return episodes;
  }

  Map<String, dynamic> _extractPlayData(Map<String, dynamic> result) {
    dynamic data = result['data'];
    if (data is String && data.trim().isNotEmpty) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }
    if (data is Map) return data.cast<String, dynamic>();
    return result;
  }

  Map<String, dynamic> _normalizePlayData(Map<String, dynamic> data) {
    final normalized = Map<String, dynamic>.from(data);
    for (final key in const ['parse', 'jx', 'isDash', 'is_dash', 'dash']) {
      final value = normalized[key];
      if (value is bool) {
        normalized[key] = value ? 1 : 0;
      } else if (value is num) {
        normalized[key] = value.toInt();
      } else if (value is String) {
        final text = value.trim().toLowerCase();
        if (text == 'true') {
          normalized[key] = 1;
        } else if (text == 'false') {
          normalized[key] = 0;
        } else {
          final parsed = int.tryParse(text);
          if (parsed != null) normalized[key] = parsed;
        }
      }
    }
    final header = normalized['header'] ?? normalized['headers'];
    if (header is Map) {
      normalized['header'] = header.map(
        (key, value) => MapEntry(
          key.toString(),
          value is List ? value.join(', ') : '$value',
        ),
      );
    }
    return normalized;
  }

  void dispose() {
    unawaited(_disposeProxyServer());
    try {
      _runtime.dispose();
    } catch (e) {}
  }
}
