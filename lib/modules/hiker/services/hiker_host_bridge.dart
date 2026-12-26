import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as path;
import 'package:pointycastle/api.dart' as pc;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/desede_engine.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/block/modes/cfb.dart';
import 'package:pointycastle/block/modes/ctr.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/block/modes/ofb.dart';
import 'package:pointycastle/ecc/api.dart' as ecc;
import 'package:pointycastle/ecc/curves/secp256r1.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/ec_key_generator.dart';
import 'package:pointycastle/random/fortuna_random.dart';
import 'package:pointycastle/stream/ctr.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_builtin_assets.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_directory_share_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_esm_adapter.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_digest.dart';
import 'package:yuanying/modules/hiker/services/hiker_legacy_file_repair.dart';
import 'package:yuanying/modules/hiker/services/hiker_private_js_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_proxy_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_qr_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_variables.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_webdav_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

part 'hiker_host_crypto.dart';
part 'hiker_host_elliptic.dart';
part 'hiker_host_encoding.dart';
part 'hiker_host_file_service.dart';
part 'hiker_host_network_codec.dart';
part 'hiker_host_network_service.dart';
part 'hiker_host_paths.dart';
part 'hiker_host_state_store.dart';

class HikerPrefetchResult {
  const HikerPrefetchResult({
    required this.body,
    required this.statusCode,
    required this.headers,
    this.virtualResponse = false,
  });

  final String body;
  final int statusCode;
  final Map<String, String> headers;
  final bool virtualResponse;

  bool get needsHtmlFallback {
    if (virtualResponse || (statusCode != 400 && statusCode != 403)) {
      return false;
    }
    if (body.trim().isEmpty) return true;
    final lower = body.toLowerCase();
    return lower.contains('<title>just a moment...</title>') ||
        lower.contains('cf-mitigated') ||
        lower.contains('/cdn-cgi/challenge-platform/');
  }
}

typedef HikerHostUiAction =
    Future<Object?> Function(String method, List<dynamic> args);

class HikerHostBridge {
  HikerHostBridge._({
    required this.store,
    required this.ruleTitle,
    required this.token,
    required this.server,
    required this.dio,
    this.onListener,
    this.onRegisterTask,
    this.onUnregisterTask,
    this.onStartProxyServer,
    this.onSelectFile,
    this.onUiAction,
    this.loadingOwner,
    this.isUiVisible,
    this.activityStore,
    Set<String>? approvedExternalPaths,
    this.hikerUrlSource = '',
    this.lazyPluginSource = '',
    this.cryptoJsSource = '',
    this.hikerPopSource = '',
  }) : approvedExternalPaths = approvedExternalPaths ?? <String>{};

  final HikerRuleStore store;
  final String ruleTitle;
  final String token;
  final ServerSocket server;
  final Dio dio;
  final void Function(String event, String source)? onListener;
  final void Function(String id, int intervalMs, String source)? onRegisterTask;
  final void Function(String id)? onUnregisterTask;
  final Future<String> Function(String source)? onStartProxyServer;
  final Future<String?> Function(String fileType, int pattern)? onSelectFile;
  final HikerHostUiAction? onUiAction;
  final String? loadingOwner;
  final bool Function()? isUiVisible;
  final HikerContentActivityStore? activityStore;
  final Set<String> approvedExternalPaths;
  final String hikerUrlSource;
  final String lazyPluginSource;
  final String cryptoJsSource;
  final String hikerPopSource;
  final List<String> warnings = [];
  final Set<String> _failedNetworkAuthorities = <String>{};
  String _lastResponseBody = '';
  String actionUrl = '';
  late final HikerHostPathResolver _pathResolver = HikerHostPathResolver(
    paths: store.paths,
    ruleTitle: ruleTitle,
    approvedExternalPaths: approvedExternalPaths,
  );
  late final HikerHostFileService _fileService = HikerHostFileService(
    pathResolver: _pathResolver,
  );
  late final HikerHostStateStore _stateStore = HikerHostStateStore(
    settingsBox: store.settingsBox,
  );
  late final HikerHostNetworkService _networkService = HikerHostNetworkService(
    dio: dio,
    store: store,
    ruleTitle: ruleTitle,
    fileService: _fileService,
    stateStore: _stateStore,
    // getResCode() is the response of this page request only. In 883 it lives
    // in a per-run resCodeMap and later fetch()/request() calls cannot replace
    // it. Arbitrary network responses are therefore not written here.
    onResponseBody: (_) {},
    activityStore: activityStore,
  );
  late final HikerWebDavService _webDav = HikerWebDavService(
    dio: dio,
    resolvePath: _resolvePath,
  );
  int get port => server.port;

  static Future<HikerHostBridge> open(
    HikerRuleStore store,
    String ruleTitle, {
    Dio? dio,
    void Function(String event, String source)? onListener,
    void Function(String id, int intervalMs, String source)? onRegisterTask,
    void Function(String id)? onUnregisterTask,
    Future<String> Function(String source)? onStartProxyServer,
    Future<String?> Function(String fileType, int pattern)? onSelectFile,
    HikerHostUiAction? onUiAction,
    String? loadingOwner,
    bool Function()? isUiVisible,
    HikerContentActivityStore? activityStore,
    Set<String>? approvedExternalPaths,
    String hikerUrlSource = '',
    String lazyPluginSource = '',
    String cryptoJsSource = '',
    String hikerPopSource = '',
  }) async {
    final random = Random.secure();
    final token = List<int>.generate(
      24,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final bridge = HikerHostBridge._(
      store: store,
      ruleTitle: ruleTitle,
      token: token,
      server: server,
      dio: dio ?? HttpClientFactory.http11Dio,
      onListener: onListener,
      onRegisterTask: onRegisterTask,
      onUnregisterTask: onUnregisterTask,
      onStartProxyServer: onStartProxyServer,
      onSelectFile: onSelectFile,
      onUiAction: onUiAction,
      loadingOwner: loadingOwner,
      isUiVisible: isUiVisible,
      activityStore: activityStore,
      approvedExternalPaths: approvedExternalPaths ?? <String>{},
      hikerUrlSource: hikerUrlSource,
      lazyPluginSource: lazyPluginSource,
      cryptoJsSource: cryptoJsSource,
      hikerPopSource: hikerPopSource,
    );
    server.listen(bridge._handleSocket);
    return bridge;
  }

  Future<void> close() async {
    await server.close();
  }

  Future<HikerPrefetchResult> prefetch(
    String url, {
    String? userAgent,
    Map<String, String> defaultHeaders = const <String, String>{},
  }) async {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.scheme == 'hiker' &&
        url.startsWith('hiker://home')) {
      final separator = url.indexOf('@');
      if (separator >= 0) {
        final title = _decodeHikerHomeTitle(url.substring(separator + 1));
        _lastResponseBody = jsonEncode(store.rule(title)?.toShareJson());
      } else {
        _lastResponseBody = jsonEncode([
          for (final rule in store.allRules) rule.toShareJson(),
        ]);
      }
      return HikerPrefetchResult(
        body: _lastResponseBody,
        statusCode: 200,
        headers: const <String, String>{},
        virtualResponse: true,
      );
    }
    if (uri != null &&
        uri.scheme == 'hiker' &&
        url.split('#').first == 'hiker://bookmark') {
      _lastResponseBody = '{}';
      return const HikerPrefetchResult(
        body: '',
        statusCode: 200,
        headers: <String, String>{},
        virtualResponse: true,
      );
    }
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const HikerPrefetchResult(
        body: '',
        statusCode: 0,
        headers: <String, String>{},
        virtualResponse: true,
      );
    }
    final targetHeaders = HikerUrlCodec.parseRequest(url).headers;
    final headers = <String, String>{
      ...defaultHeaders,
      ...targetHeaders,
    };
    if (!headers.keys.any(
      (name) => name.toLowerCase() == 'referer',
    )) {
      headers['Referer'] = _sameOriginReferer(uri);
    }
    if (!headers.keys.any(
          (name) => name.toLowerCase() == 'user-agent',
        ) &&
        userAgent != null &&
        userAgent.isNotEmpty) {
      headers['User-Agent'] = userAgent;
    }
    final rawResult = await _network('fetch', [
      url,
      {
        'headers': headers,
        'withHeaders': true,
        'withStatusCode': true,
      },
    ]);
    try {
      final envelope = jsonDecode(rawResult?.toString() ?? '');
      if (envelope is Map) {
        final body = envelope['body']?.toString() ?? '';
        _lastResponseBody = body;
        return HikerPrefetchResult(
          body: body,
          statusCode:
              int.tryParse(envelope['statusCode']?.toString() ?? '') ?? 0,
          headers: Map<String, String>.unmodifiable(headers),
        );
      }
    } on FormatException {
      // Keep the plain response as a successful prefetch for unusual adapters.
    }
    final body = rawResult?.toString() ?? '';
    _lastResponseBody = body;
    return HikerPrefetchResult(
      body: body,
      statusCode: 200,
      headers: Map<String, String>.unmodifiable(headers),
    );
  }

  void replacePrefetchedResponse(String body) {
    _lastResponseBody = body;
  }

  @visibleForTesting
  Future<Object?> handleForTesting(String method, List<dynamic> args) =>
      _dispatch(method, args);

  static String _sameOriginReferer(Uri uri) =>
      HikerHostNetworkCodec.sameOriginReferer(uri);

  Future<void> _handleSocket(Socket socket) async {
    Object? result;
    String? error;
    try {
      final request = await _readRequest(socket);
      if (request.token != token) {
        throw const FormatException('Hiker host token rejected');
      }
      final payload = (jsonDecode(request.body) as Map).cast<String, dynamic>();
      result = await _dispatch(
        payload['method']?.toString() ?? '',
        (payload['args'] as List?) ?? const [],
      );
    } catch (caught) {
      error = caught.toString();
    }
    final responseBody = <String, Object?>{'warnings': warnings};
    if (error == null) {
      responseBody['result'] = result;
    } else {
      responseBody['error'] = error;
    }
    final body = utf8.encode(jsonEncode(responseBody));
    final length = ByteData(4)..setUint32(0, body.length);
    try {
      socket.add([...length.buffer.asUint8List(), ...body]);
      await socket.flush();
      if (body.length > 64 * 1024) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    } finally {
      await socket.close();
    }
  }

  Future<_RawHostRequest> _readRequest(Socket socket) async {
    final bytes = <int>[];
    var contentLength = -1;
    await for (final chunk in socket) {
      bytes.addAll(chunk);
      if (contentLength < 0 && bytes.length >= 4) {
        contentLength = ByteData.sublistView(
          Uint8List.fromList(bytes.sublist(0, 4)),
        ).getUint32(0);
      }
      if (contentLength >= 0 && bytes.length >= contentLength + 4) {
        break;
      }
      if (bytes.length > 8 * 1024 * 1024) {
        throw const FormatException('Hiker host request is too large');
      }
    }
    if (contentLength < 0) {
      throw const FormatException('Hiker host frame length missing');
    }
    final body = utf8.decode(
      bytes.sublist(
        4,
        (contentLength + 4).clamp(4, bytes.length),
      ),
      allowMalformed: true,
    );
    final payload = jsonDecode(body);
    return _RawHostRequest(
      token: payload is Map ? payload['token']?.toString() ?? '' : '',
      body: body,
    );
  }

  Future<Object?> _dispatch(String method, List<dynamic> args) async {
    if (method == 'hikerPopCompatSource') return hikerPopSource;
    if (method == 'hikerPagePreResult' || method == 'hikerPageResultSnapshot') {
      final handler = onUiAction;
      if (handler == null) return null;
      return handler(method, args);
    }
    if (method.startsWith('hikerPopUi')) {
      final handler = onUiAction;
      if (handler == null) return '';
      return handler(method, args);
    }
    switch (method) {
      case 'fetch':
      case 'request':
      case 'post':
      case 'postRequest':
      case 'fetchCookie':
      case 'fetchPC':
      case 'postPC':
        return _network(method, args);
      case 'prepareEvalRule':
        return HikerEsmAdapter.transformEvalRule(_arg(args, 0));
      case 'prepareLegacyDeclaration':
        return HikerEsmAdapter.transformLegacyDeclarations(_arg(args, 0));
      case 'exposeModuleGlobals':
        return HikerEsmAdapter.exposeModuleGlobals(_arg(args, 0));
      case 'prepareEvalSource':
        return HikerEsmAdapter.transformEvalRule(
          HikerEsmAdapter.transformLegacyDeclarations(_arg(args, 0)),
        );
      case 'digest':
        return _digest(args);
      case 'hmac':
        return _hmac(args);
      case 'pbkdf2':
        return _pbkdf2(args);
      case 'cryptoTransform':
        return _cryptoTransform(args);
      case 'rsaSign':
        return _rsaSign(args);
      case 'rsaVerify':
        return _rsaVerify(args);
      case 'gzipEncode':
        return base64Encode(gzip.encode(_decodeBase64(_arg(args, 0))));
      case 'gzipDecode':
        return base64Encode(gzip.decode(_decodeBase64(_arg(args, 0))));
      case 'zlibEncode':
        return base64Encode(
          ZLibCodec(raw: true).encode(_decodeBase64(_arg(args, 0))),
        );
      case 'zlibDecode':
        return base64Encode(
          ZLibCodec(raw: true).decode(_decodeBase64(_arg(args, 0))),
        );
      case 'randomBytes':
        return _randomBytes(args);
      case 'bigIntModInverse':
        return _bigIntModInverse(args);
      case 'ecGenerateKey':
        return HikerHostElliptic.generateKeyJson();
      case 'ecAgreement':
        return HikerHostElliptic.agreementSecretBase64(
          privateHex: _arg(args, 0),
          publicXHex: _arg(args, 1),
          publicYHex: _arg(args, 2),
        );
      case 'decodeStr':
        return _decodeHikerString(args);
      case 'encodeStr':
        return _encodeHikerString(args);
      case 'aesEncode':
        return _aesCrypto(args, encryptMode: true);
      case 'aesDecode':
        return _aesCrypto(args, encryptMode: false);
      case 'rsaEncrypt':
        return _rsaCrypto(args, encryptMode: true);
      case 'rsaDecrypt':
        return _rsaCrypto(args, encryptMode: false);
      case 'getResCode':
      case 'getCode':
        return _lastResponseBody;
      case 'getCookie':
        final uri = Uri.tryParse(_arg(args, 0));
        return uri == null ? '' : _cookieHeader(uri.host);
      case 'fetchCache':
        return _fetchCache(args);
      case 'cacheM3u8':
        return _cacheM3u8(args);
      case 'deleteCache':
        await _deleteCache(args);
        return null;
      case 'shareDirectory':
        return _shareDirectory(args);
      case 'fetchCodeByWebView':
      case 'fcbw':
        final options = _options(args, 1);
        return HikerWebViewRunner.fetchCode(
          _arg(args, 0),
          headers: _stringHeaders(options['headers']),
          userAgent:
              options['userAgent']?.toString() ?? options['ua']?.toString(),
          timeout: _timeout(options),
        );
      case 'executeWebRule':
      case 'ewr':
        final options = _options(args, 2);
        return HikerWebViewRunner.executeRule(
          _arg(args, 0),
          _arg(args, 1),
          headers: _stringHeaders(options['headers']),
          userAgent:
              options['userAgent']?.toString() ?? options['ua']?.toString(),
          timeout: _timeout(options),
        );
      case 'getItem':
        return _getValue(_globalKey(args, 0), args.length > 1 ? args[1] : '');
      case 'setItem':
      case 'setPublicItem':
        await _setValue(_globalKey(args, 0), _arg(args, 1));
        return null;
      case 'clearItem':
      case 'clearPublicItem':
        await store.settingsBox.delete(_globalKey(args, 0));
        return null;
      case 'getPublicItem':
        return _getValue(_globalKey(args, 0), args.length > 1 ? args[1] : '');
      case 'getVar':
      case 'getMyVar':
        final key = _variableKey(method, args, 0);
        return _stateStore.getVariable(
          key,
          args.length > 1 ? args[1] : '',
        );
      case 'putVar':
      case 'putVar2':
      case 'putMyVar':
        final key = _variableKey(method, args, 0);
        _stateStore.putVariable(key, args.length > 1 ? args[1] : '');
        return null;
      case 'clearVar':
      case 'clearMyVar':
        _stateStore.clearVariable(_variableKey(method, args, 0));
        return null;
      case 'listMyVarKeys':
        return _stateStore.listMyVarKeys(ruleTitle);
      case 'readFile':
        return _readFile(args, base64Mode: false);
      case 'readFileBase64':
        return _readFile(args, base64Mode: true);
      case 'writeFile':
      case 'saveFile':
        await _writeFile(args);
        return null;
      case 'writeBinaryFile':
        await _writeBinaryFile(args);
        return null;
      case 'appendBinaryFile':
        await _appendBinaryFile(args);
        return null;
      case 'writeHexFile':
        await _writeHexFile(args);
        return null;
      case 'fileExist':
        return _resolveFile(_arg(args, 0)).existsSync();
      case 'fileInfo':
        return _fileInfo(_arg(args, 0));
      case 'listFiles':
        return _listFiles(_arg(args, 0));
      case 'scanMediaFiles':
        return _scanMediaFiles(_arg(args, 0));
      case 'createDirectory':
        final directory = Directory(_resolvePath(_arg(args, 0)));
        await directory.create(recursive: true);
        return directory.path;
      case 'renameFile':
        return _renameFile(_arg(args, 0), _arg(args, 1));
      case 'deleteFile':
        final file = _resolveFile(_arg(args, 0));
        if (file.existsSync()) await file.delete();
        return null;
      case 'getPath':
        final requestedPath = _arg(args, 0);
        if (requestedPath.startsWith('file://')) return requestedPath;
        if (requestedPath.startsWith('hiker://files')) {
          final relative = requestedPath
              .substring('hiker://files'.length)
              .replaceAll('\\', '/')
              .replaceFirst(RegExp(r'^/+'), '');
          return relative.isEmpty
              ? '/storage/emulated/0/'
              : '/storage/emulated/0/$relative';
        }
        return _resolveFile(requestedPath).path;
      case 'copyFiles':
        return _copyFiles(args);
      case 'globalMapContainsKey':
        return _stateStore.hasGlobal(_arg(args, 0));
      case 'globalMapGet':
        return _stateStore.getGlobal(_arg(args, 0));
      case 'globalMapPut':
        return _stateStore.putGlobal(
          _arg(args, 0),
          args.length > 1 ? args[1] : null,
        );
      case 'globalMapRemove':
        return _stateStore.removeGlobal(_arg(args, 0));
      case 'globalMapEntries':
        return _stateStore.globalEntries();
      case 'downloadFile':
        await _downloadFile(args);
        return null;
      case 'saveImage':
        return _saveImage(args);
      case 'createQRCodeToFile':
        return HikerQrService.createFile(store.paths.temp, _arg(args, 0));
      case 'getPrivateJS':
        return HikerPrivateJsCodec.encrypt(_arg(args, 0));
      case 'evalPrivateJS':
        return HikerPrivateJsCodec.decrypt(_arg(args, 0));
      case 'getJsPlugin':
        return hikerUrlSource;
      case 'getJsLazyPlugin':
        return lazyPluginSource;
      case 'getCryptoJS':
        return cryptoJsSource;
      case 'startProxyServer':
        final source = _arg(args, 0);
        if (onStartProxyServer != null) {
          return onStartProxyServer!(source);
        }
        if (source.trim().isNotEmpty) {
          warnings.add('startProxyServer 未提供自定义 JS 执行器，已降级为直连/HLS 转发');
        }
        return HikerProxyService.instance.start();
      case 'proxyClearM3u8':
        return _arg(args, 0);
      case 'getPastes':
        return HikerCloudPasteService.getPastes();
      case 'parsePaste':
        return HikerCloudPasteService().parsePaste(_arg(args, 0));
      case 'sharePaste':
        return HikerCloudPasteService().sharePaste(
          _arg(args, 0),
          provider: args.length > 1 && _arg(args, 1).trim().isNotEmpty
              ? _arg(args, 1)
              : HikerCloudPasteService.defaultProviderName,
        );
      case 'getLastRules':
        return [
          for (final rule in store.recentlyUsedRules(
            count: _integer(args, 0, 12),
          ))
            rule.toShareJson(),
        ];
      case 'getRuleCount':
        return store.allRules.length.toString();
      case 'getIP':
        return _localIpv4();
      case 'getCpuAbi':
        return Platform.isWindows ? 'x86_64' : 'arm64-v8a';
      case 'getAppVersion':
        return 883;
      case 'getUaObject':
        return jsonEncode({
          'mobileUa': HikerScriptBuilder.mobileUa,
          'pcUa': HikerScriptBuilder.pcUa,
        });
      case 'isLogin':
        return true;
      case 'getSearchMode':
        return _integer(
          [store.settingsBox.get('hiker.search.mode') ?? 0],
          0,
          0,
        );
      case 'setSearchMode':
        await store.settingsBox.put('hiker.search.mode', _integer(args, 0, 0));
        return null;
      case 'getPrivacyPasswordLen':
        return 0;
      case 'checkPrivacyPassword':
        return true;
      case 'searchContains':
        final text = _arg(args, 0);
        final key = _arg(args, 1);
        return args.length > 2 && args[2] == true
            ? text.toLowerCase().contains(key.toLowerCase())
            : text.contains(key);
      case 'toast':
        try {
          SmartDialog.showToast(_arg(args, 0));
        } catch (_) {
          // Headless audits and background executions may not mount an overlay.
        }
        return null;
      case 'open':
        final payload = _arg(args, 0).trim();
        if (payload.isNotEmpty) {
          try {
            final decoded = jsonDecode(payload);
            if (decoded is Map && decoded['url'] != null) {
              actionUrl = decoded['url'].toString();
            } else {
              actionUrl = payload;
            }
          } on FormatException {
            actionUrl = payload;
          }
        }
        return null;
      case 'log':
        if (kDebugMode) {
          debugPrint('[Hiker][script] ${_arg(args, 0)}');
        }
        return null;
      case 'cacheCode0':
        return _arg(args, 0);
      case 'justTestSign':
        return false;
      case 'showLoading':
        if (onUiAction != null) {
          return onUiAction!('showLoading', args);
        }
        showOwnedHikerLoading(
          _arg(args, 0),
          owner: loadingOwner,
          canShow: isUiVisible?.call() ?? true,
        );
        return null;
      case 'hideLoading':
        if (onUiAction != null) {
          return onUiAction!('hideLoading', args);
        }
        await hideHikerLoading(owner: loadingOwner);
        return null;
      case 'confirm':
        return _confirm(args);
      case 'showSelectOptions':
        return _selectOption(args);
      case 'addListener':
      case 'listen':
        final event = _arg(args, 0).trim();
        final source = _arg(args, 1);
        if (event.isNotEmpty && source.isNotEmpty) {
          onListener?.call(event, source);
        }
        return null;
      case 'registerTask':
        final id = _arg(args, 0);
        final interval = _integer(args, 1, 10000);
        final source = _arg(args, 2);
        if (id.isNotEmpty && source.isNotEmpty) {
          onRegisterTask?.call(id, interval, source);
        }
        return null;
      case 'unRegisterTask':
        final id = _arg(args, 0);
        if (id.isNotEmpty) onUnregisterTask?.call(id);
        return null;
      case 'refreshPage':
      case 'refresh':
      case 'setPageTitle':
      case 'setPagePicUrl':
      case 'registerDNS':
      case 'setLastChapterRule':
        return null;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: _arg(args, 0)));
        return null;
      case 'getClipboard':
        try {
          return (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
        } catch (_) {
          return '';
        }
      case 'selectFile':
        final pattern = _integer(args, 1, 0);
        final selector = onSelectFile;
        String? selected;
        if (selector != null) {
          selected = await selector(_arg(args, 0), pattern);
        } else if (pattern == 1) {
          selected = await FilePicker.getDirectoryPath(dialogTitle: '选择目录');
        } else {
          selected = (await FilePicker.pickFile(type: FileType.any))?.path;
        }
        final normalized = await _approveSelectedPath(selected);
        if (normalized.isEmpty || pattern == 1) return normalized;
        return Uri.file(normalized).toString();
      case 'isVideoOrMusic':
        return _isVideoOrMusic(_arg(args, 0));
      case 'ipping':
        return _ipReachable(
          _arg(args, 0),
          _integer(args, 1, 3000),
        );
      case 'xpath':
        return _xpath(args);
      case 'xpathArray':
      case 'xpa':
        return jsonEncode(_xpathValues(args, forArray: true));
      case 'getHomeSub':
        return '[]';
      case 'hasHomeSub':
        final wanted = _arg(args, 0).trim();
        return wanted.isNotEmpty &&
            store.allRules.any((rule) => rule.url.trim() == wanted);
      case 'setPageParams':
      case 'setPageReverse':
      case 'refreshX5Desc':
      case 'refreshX5WebView':
      case 'refreshVideoSource':
      case 'refreshVideoUrl':
      case 'refreshReadData':
      case 'refreshWebProxyRule':
      case 'addWebProxyRule':
      case 'removeWebProxyRule':
        return null;
      case 'png2Ts':
        return _png2Ts(args);
      case 'getEpubChapters':
        return _epubChapters(_arg(args, 0));
      case 'getEpubMetadata':
        return _epubMetadata(_arg(args, 0));
      case 'getEpubContent0':
        return _epubContent(_arg(args, 0), _arg(args, 1));
      case 'publishRule':
      case 'startQRScanPage':
      case 'openAppIntent':
        warnings.add('$method 已提供类型安全降级，但当前平台不执行宿主能力');
        if (method == 'openAppIntent') return 'false';
        return null;
      case 'buildWebDav':
        return null;
      case 'webdavList':
        return _webDav.list(_arg(args, 0), _arg(args, 1), _arg(args, 2));
      case 'webdavDownload':
        return _webDav.download(
          _arg(args, 0),
          _arg(args, 1),
          _arg(args, 2),
          _arg(args, 3),
          _arg(args, 4),
        );
      case 'webdavUpload':
        return _webDav.upload(
          _arg(args, 0),
          _arg(args, 1),
          _arg(args, 2),
          _arg(args, 3),
          _arg(args, 4),
        );
      case 'webdavDelete':
        return _webDav.delete(
          _arg(args, 0),
          _arg(args, 1),
          _arg(args, 2),
          _arg(args, 3),
        );
      case 'webdavMakeDir':
        return _webDav.makeDir(
          _arg(args, 0),
          _arg(args, 1),
          _arg(args, 2),
          _arg(args, 3),
        );
      case 'loadJavaClass':
      case 'findJavaClass':
      case 'initChaquopy':
        warnings.add('$method 不受支持：Java/.dex/.so 运行时在源影中不可用');
        return null;
      default:
        warnings.add('尚未实现的 Hiker API：$method');
        return null;
    }
  }

  Future<Object?> _network(String method, List<dynamic> args) async {
    final rawUrl = args.isEmpty ? '' : args.first?.toString() ?? '';
    final requestUrl = rawUrl.split(';').first.trim();
    final uri = Uri.tryParse(requestUrl);
    final authority =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https')
        ? uri.authority.toLowerCase()
        : '';
    // 883 fetch0 会捕获网络异常并返回空字符串，而不是让整个规则模块失败。
    // 同一轮执行里同一失效源站不重复等待超时，避免批量补图标时卡住几十次。
    if (authority.isNotEmpty && _failedNetworkAuthorities.contains(authority)) {
      return '';
    }
    try {
      return await _networkService.handle(method, args);
    } on Object catch (error) {
      if (authority.isNotEmpty) {
        _failedNetworkAuthorities.add(authority);
      }
      warnings.add('$method $requestUrl: $error');
      return '';
    }
  }

  static String _decodeHikerHomeTitle(String value) =>
      HikerHostStringCodec.decodeHomeTitle(value);

  Future<String> _fetchCache(List<dynamic> args) async {
    final url = _arg(args, 0);
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('缓存地址必须是 HTTP(S)');
    }
    final hours = _integer(args, 1, 24);
    final options = _options(args, 2);
    final directory = _dependencyCacheDirectory;
    await directory.create(recursive: true);
    final target = File(path.join(directory.path, '${_cacheDigest(url)}.js'));
    if (target.existsSync() && hours > 0) {
      final age = DateTime.now().difference(target.lastModifiedSync());
      if (age < Duration(hours: hours)) {
        return target.readAsString();
      }
    }
    final source = (await _network('fetch', [
      url,
      {...options, 'headers': _stringHeaders(options['headers'])},
    ])).toString();
    await target.writeAsString(source, flush: true);
    return source;
  }

  Future<String> _cacheM3u8(List<dynamic> args) async {
    final url = _arg(args, 0);
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.toLowerCase().contains('.m3u8')) {
      return url;
    }
    final options = _options(args, 1);
    final source = (await _network('fetch', [
      url,
      {...options, 'headers': _stringHeaders(options['headers'])},
    ])).toString();
    if (!source.contains('#EXT')) return url;
    var fileName = _arg(args, 2);
    if (fileName.isEmpty || fileName == 'a') {
      fileName = '${_cacheDigest(url)}.m3u8';
    } else {
      fileName = HikerPaths.safeSegment(path.basename(fileName));
    }
    final directory = Directory(path.join(store.paths.cache.path, 'hls'));
    await directory.create(recursive: true);
    final target = File(path.join(directory.path, fileName));
    await target.writeAsString(source, flush: true);
    return '${target.uri}##$url';
  }

  Future<void> _deleteCache(List<dynamic> args) async {
    final value = _arg(args, 0).trim();
    if (value.isEmpty || value == '-1') {
      final directory = _dependencyCacheDirectory;
      if (directory.existsSync()) await directory.delete(recursive: true);
      return;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('缓存地址必须是 HTTP(S) 或 -1');
    }
    final digest = _cacheDigest(value);
    for (final directory in [
      _dependencyCacheDirectory,
      Directory(path.join(store.paths.cache.path, 'hls')),
    ]) {
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync()) {
        if (entity is File && path.basename(entity.path).startsWith(digest)) {
          await entity.delete();
        }
      }
    }
  }

  Future<String> _shareDirectory(List<dynamic> args) async {
    final raw = _arg(args, 0);
    if (raw.isEmpty) throw const FileSystemException('文件夹路径不能为空');
    final target = await HikerDirectoryShareService.createArchive(
      source: Directory(_resolvePath(raw)),
      cache: store.paths.cache,
      zipName: _arg(args, 1),
    );
    if (!HikerDirectoryShareService.suppressSystemShareForTests) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(target.path)]),
      );
    }
    return target.uri.toString();
  }

  Directory get _dependencyCacheDirectory => Directory(
    path.join(
      store.paths.cache.path,
      'deps',
      HikerPaths.safeSegment(ruleTitle),
    ),
  );

  String _digest(List<dynamic> args) => HikerHostDigest.digestBase64(
    algorithm: _arg(args, 0),
    input: _decodeBase64(_arg(args, 1)),
  );

  String _hmac(List<dynamic> args) => HikerHostDigest.hmacBase64(
    algorithm: _arg(args, 0),
    input: _decodeBase64(_arg(args, 1)),
    key: _decodeBase64(_arg(args, 2)),
  );

  String _pbkdf2(List<dynamic> args) => HikerHostDigest.pbkdf2Base64(
    algorithm: _arg(args, 0),
    password: _decodeBase64(_arg(args, 1)),
    salt: _decodeBase64(_arg(args, 2)),
    iterations: _integer(args, 3, 1),
    keyLength: _integer(args, 4, 32),
  );

  String _randomBytes(List<dynamic> args) {
    final length = _integer(args, 0, 16).clamp(1, 1024).toInt();
    final random = Random.secure();
    return base64Encode(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  String _bigIntModInverse(List<dynamic> args) {
    try {
      var value = BigInt.parse(_arg(args, 0), radix: 16);
      var modulus = BigInt.parse(_arg(args, 1), radix: 16).abs();
      if (modulus == BigInt.zero) return 'error';
      value %= modulus;
      if (value.isNegative) value += modulus;
      var oldR = modulus;
      var r = value;
      var oldT = BigInt.zero;
      var t = BigInt.one;
      while (r != BigInt.zero) {
        final quotient = oldR ~/ r;
        final nextR = oldR - quotient * r;
        oldR = r;
        r = nextR;
        final nextT = oldT - quotient * t;
        oldT = t;
        t = nextT;
      }
      if (oldR != BigInt.one) return 'error';
      if (oldT.isNegative) oldT += modulus;
      return oldT.toRadixString(16);
    } on Object {
      return 'error';
    }
  }

  String _cryptoTransform(List<dynamic> args) {
    final transformation = _arg(args, 0).toUpperCase();
    final operation = _arg(args, 1).toLowerCase();
    final input = _decodeBase64(_arg(args, 2));
    final key = _decodeBase64(_arg(args, 3));
    final iv = _decodeBase64(_arg(args, 4));
    final tagLength = _integer(args, 5, 128);
    if (transformation.contains('RSA')) {
      if (operation != 'encrypt') {
        throw UnsupportedError('海阔 Java 兼容层当前只支持 RSA 公钥加密');
      }
      return base64Encode(_rsaEncryptPkcs1(input, key));
    }
    return HikerHostCryptoTransform.symmetricBase64(
      transformation: transformation,
      operation: operation,
      input: input,
      key: key,
      iv: iv,
      tagLength: tagLength,
    );
  }

  String _rsaSign(List<dynamic> args) {
    final algorithm = _arg(args, 0);
    final data = _decodeBase64(_arg(args, 1));
    final pkcs8 = _decodeBase64(_arg(args, 2));
    final key = _parseRsaPrivateKey(pkcs8);
    final encoded = _rsaSignatureEncodedMessage(algorithm, data, key.modulus);
    final blockSize = (key.modulus.bitLength + 7) ~/ 8;
    var value = _unsignedBigInt(encoded).modPow(
      key.privateExponent,
      key.modulus,
    );
    final signature = Uint8List(blockSize);
    for (var index = blockSize - 1; index >= 0; index--) {
      signature[index] = (value & BigInt.from(0xFF)).toInt();
      value >>= 8;
    }
    return base64Encode(signature);
  }

  bool _rsaVerify(List<dynamic> args) {
    final algorithm = _arg(args, 0);
    final data = _decodeBase64(_arg(args, 1));
    final signature = _decodeBase64(_arg(args, 2));
    final spki = _decodeBase64(_arg(args, 3));
    final key = _parseRsaPublicKey(spki);
    final blockSize = (key.modulus.bitLength + 7) ~/ 8;
    if (signature.length != blockSize) return false;
    final expected = _rsaSignatureEncodedMessage(
      algorithm,
      data,
      key.modulus,
    );
    final recoveredValue = _unsignedBigInt(signature).modPow(
      key.exponent,
      key.modulus,
    );
    final recovered = Uint8List(blockSize);
    var value = recoveredValue;
    for (var index = blockSize - 1; index >= 0; index--) {
      recovered[index] = (value & BigInt.from(0xFF)).toInt();
      value >>= 8;
    }
    var difference = recovered.length ^ expected.length;
    for (var index = 0; index < expected.length; index++) {
      difference |= recovered[index] ^ expected[index];
    }
    return difference == 0;
  }

  Uint8List _rsaSignatureEncodedMessage(
    String algorithm,
    Uint8List data,
    BigInt modulus,
  ) {
    final normalized = algorithm.toUpperCase().replaceAll(
      RegExp(r'[\s_-]'),
      '',
    );
    final separator = normalized.indexOf('WITHRSA');
    if (separator <= 0) {
      throw UnsupportedError('不支持的 RSA 签名算法：$algorithm');
    }
    final digestName = normalized.substring(0, separator);
    final digest = _decodeBase64(
      HikerHostDigest.digestBase64(algorithm: digestName, input: data),
    );
    final prefixHex = switch (digestName) {
      'MD5' => '3020300c06082a864886f70d020505000410',
      'SHA1' || 'SHA' => '3021300906052b0e03021a05000414',
      'SHA224' => '302d300d06096086480165030402040500041c',
      'SHA256' => '3031300d060960864801650304020105000420',
      'SHA384' => '3041300d060960864801650304020205000430',
      'SHA512' => '3051300d060960864801650304020305000440',
      _ => throw UnsupportedError('不支持的 RSA 签名摘要：$algorithm'),
    };
    final prefix = <int>[
      for (var index = 0; index < prefixHex.length; index += 2)
        int.parse(prefixHex.substring(index, index + 2), radix: 16),
    ];
    final digestInfo = Uint8List.fromList([...prefix, ...digest]);
    final blockSize = (modulus.bitLength + 7) ~/ 8;
    final paddingLength = blockSize - digestInfo.length - 3;
    if (paddingLength < 8) {
      throw const FormatException('RSA 密钥长度不足以容纳 PKCS#1 v1.5 签名');
    }
    final encoded = Uint8List(blockSize);
    encoded[0] = 0;
    encoded[1] = 1;
    encoded.fillRange(2, 2 + paddingLength, 0xFF);
    encoded[2 + paddingLength] = 0;
    encoded.setRange(3 + paddingLength, blockSize, digestInfo);
    return encoded;
  }

  String _decodeHikerString(List<dynamic> args) => HikerHostStringCodec.decode(
    raw: _arg(args, 0),
    charset: _arg(args, 1),
  );

  String _encodeHikerString(List<dynamic> args) => HikerHostStringCodec.encode(
    raw: _arg(args, 0),
    charset: _arg(args, 1),
  );

  String? _aesCrypto(List<dynamic> args, {required bool encryptMode}) {
    final key = _arg(args, 0);
    final input = _arg(args, 1);
    if (key.isEmpty || input.isEmpty) {
      return encryptMode ? '' : null;
    }
    if (key.length > 32) return encryptMode ? '' : null;
    try {
      final keyBytes = utf8.encode(
        key.padRight(32, '0'),
      );
      final transformed = _cryptoTransform([
        'AES/ECB/PKCS5Padding',
        encryptMode ? 'encrypt' : 'decrypt',
        encryptMode ? base64Encode(utf8.encode(input)) : input,
        base64Encode(keyBytes),
        '',
      ]);
      if (encryptMode) return transformed;
      return utf8.decode(base64Decode(transformed), allowMalformed: true);
    } on Object {
      return encryptMode ? '' : null;
    }
  }

  String _rsaCrypto(List<dynamic> args, {required bool encryptMode}) {
    final data = _arg(args, 0);
    final key = _arg(args, 1);
    final options = _options(args, 2);
    if (data.isEmpty || key.isEmpty) return '';
    final type = int.tryParse(options['type']?.toString() ?? '1') ?? 1;
    try {
      final transformation =
          options['config']?.toString() ?? 'RSA/ECB/PKCS1Padding';
      if (transformation.toUpperCase() != 'RSA/ECB/PKCS1PADDING') return '';
      final der = Uint8List.fromList(base64Decode(key));
      final publicOperation = encryptMode ? type == 1 : type == 2;
      if (encryptMode) {
        return base64Encode(
          _rsaEncryptMessage(
            Uint8List.fromList(utf8.encode(data)),
            der,
            publicKey: publicOperation,
          ),
        );
      }
      return utf8.decode(
        _rsaDecryptMessage(
          Uint8List.fromList(base64Decode(data)),
          der,
          publicKey: publicOperation,
        ),
        allowMalformed: true,
      );
    } on Object {
      return '';
    }
  }

  Object? _xpath(List<dynamic> args) {
    final type = _arg(args, 2).trim().toLowerCase();
    final values = _xpathValues(args, forArray: false);
    if (type == 'nodeset') return values;
    if (type == 'number') {
      return num.tryParse(values.isEmpty ? '' : values.first) ?? 0;
    }
    if (type == 'boolean') return values.isNotEmpty;
    return values.isEmpty ? '' : values.first;
  }

  List<String> _xpathValues(
    List<dynamic> args, {
    required bool forArray,
  }) {
    final source = _arg(args, 0);
    final expression = _arg(args, 1).trim();
    if (source.isEmpty || expression.isEmpty) return const [];
    final document = html_parser.parse(source);
    final unwrapped = expression
        .replaceFirst(RegExp(r'^string\((.*)\)$'), r'$1')
        .replaceFirst(RegExp(r'^number\((.*)\)$'), r'$1')
        .replaceFirst(RegExp(r'^boolean\((.*)\)$'), r'$1')
        .trim();
    final wantsText =
        unwrapped.toLowerCase().endsWith('/text()') ||
        unwrapped.toLowerCase().endsWith('text()');
    final attributeMatch = RegExp(
      r'''/@([A-Za-z_:][-A-Za-z0-9_:.]*)$''',
    ).firstMatch(unwrapped);
    var selectorSource = unwrapped
        .replaceFirst(RegExp(r'/text\(\)$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'/@[^/]+$'), '')
        .trim();
    final idMatch = RegExp(
      r'''//[^/\[]+\[@id\s*=\s*["']([^"']+)["']\]$''',
    ).firstMatch(selectorSource);
    final classMatch = RegExp(
      r'''//([^/\[]+)\[@class\s*=\s*["']([^"']+)["']\]$''',
    ).firstMatch(selectorSource);
    final tagMatch = RegExp(r'//([^/\[\]]+)$').firstMatch(selectorSource);
    final String selector;
    if (idMatch != null) {
      selector = '#${idMatch.group(1)}';
    } else if (classMatch != null) {
      selector =
          '${classMatch.group(1)}.${classMatch.group(2)!.split(' ').first}';
    } else if (tagMatch != null) {
      selector = tagMatch.group(1)!;
    } else {
      selectorSource = selectorSource
          .replaceAll('//', ' ')
          .replaceAll('/', ' ')
          .replaceAll('*', '')
          .trim();
      selector = selectorSource;
    }
    if (selector.isEmpty) return const [];
    final html_dom.Element? scope = document.documentElement ?? document.body;
    if (scope == null) return const [];
    final nodes = scope.querySelectorAll(selector);
    return [
      for (final node in nodes)
        if (attributeMatch != null)
          node.attributes[attributeMatch.group(1)!]?.trim() ?? ''
        else
          (wantsText || !forArray ? node.text : node.outerHtml).trim(),
    ].where((value) => value.isNotEmpty).toList(growable: false);
  }

  bool _isVideoOrMusic(String raw) {
    final value = raw.trim();
    final lower = value.toLowerCase();
    if (lower.contains('isvideo=true') || lower.contains('ismusic=true')) {
      return true;
    }
    if (lower.contains('ignorevideo=true') ||
        lower.contains('ignoremusic=true')) {
      return false;
    }
    if (lower.startsWith('x5play://') ||
        lower.startsWith('rtmp://') ||
        lower.startsWith('rtsp://') ||
        lower.contains('video://')) {
      return true;
    }
    if (lower.contains('@rule=') || lower.contains('@lazyrule=')) return false;
    if (lower.contains('.mp4.jp') ||
        lower.contains('.mp4.png') ||
        lower.endsWith('.avif')) {
      return false;
    }
    final extension = path.extension(Uri.tryParse(value)?.path ?? value);
    const audioExtensions = {
      '.mp3',
      '.wav',
      '.ogg',
      '.flac',
      '.m4a',
      '.aac',
      '.opus',
      '.wma',
    };
    const videoExtensions = {
      '.mp4',
      '.m3u8',
      '.flv',
      '.avi',
      '.3gp',
      '.mpeg',
      '.wmv',
      '.mov',
      '.rmvb',
      '.mkv',
      '.webm',
      '.m4v',
    };
    return audioExtensions.contains(extension.toLowerCase()) ||
        videoExtensions.contains(extension.toLowerCase());
  }

  Future<String> _png2Ts(List<dynamic> args) async {
    final raw = _arg(args, 0);
    if (raw.isEmpty) return '';
    final uri = Uri.tryParse(raw);
    final List<int> source;
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      final response = await dio.get<List<int>>(
        raw,
        options: Options(responseType: ResponseType.bytes),
      );
      source = response.data ?? const [];
    } else {
      final file = File(_resolvePath(raw));
      if (!file.existsSync()) return raw;
      source = file.readAsBytesSync();
    }
    final isPng =
        source.length >= 8 &&
        source[0] == 0x89 &&
        source[1] == 0x50 &&
        source[2] == 0x4E &&
        source[3] == 0x47;
    final isBmp = source.length >= 14 && source[0] == 0x42 && source[1] == 0x4D;
    if (!isPng && !isBmp) return raw;
    final offset = isPng ? 8 : 14;
    final directory = Directory(path.join(store.paths.cache.path, '_cache'));
    await directory.create(recursive: true);
    final stem = path.basenameWithoutExtension(uri?.path ?? 'image');
    final target = File(path.join(directory.path, '$stem.ts'));
    await target.writeAsBytes(source.sublist(offset), flush: true);
    return target.uri.toString();
  }

  String _epubChapters(String rawPath) {
    final package = _loadEpub(rawPath);
    if (package == null) return '[]';
    return jsonEncode([
      for (var index = 0; index < package.chapters.length; index++)
        {
          'title': package.chapters[index].title,
          'url': package.chapters[index].href,
          'index': index,
          'startFragmentId': '',
          'endFragmentId': '',
          'nextUrl': index + 1 < package.chapters.length
              ? package.chapters[index + 1].href
              : '',
        },
    ]);
  }

  String _epubMetadata(String rawPath) {
    final package = _loadEpub(rawPath);
    if (package == null || package.metadata.isEmpty) return 'null';
    return jsonEncode(package.metadata);
  }

  String _epubContent(String rawPath, String href) {
    final package = _loadEpub(rawPath);
    if (package == null || href.trim().isEmpty) return '';
    final normalized = _normalizeEpubHref(href);
    final entry = package.entries[normalized];
    if (entry == null) return '';
    return utf8.decode(entry, allowMalformed: true);
  }

  _EpubPackage? _loadEpub(String rawPath) {
    if (rawPath.trim().isEmpty) return null;
    final file = File(_resolvePath(rawPath));
    if (!file.existsSync()) return null;
    try {
      final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
      final files = <String, List<int>>{};
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        files[_normalizeEpubHref(entry.name)] = entry.content;
      }
      final opfPath = files.keys.firstWhere(
        (name) => name.toLowerCase().endsWith('.opf'),
        orElse: () => '',
      );
      if (opfPath.isEmpty) return null;
      final opfBytes = files[opfPath]!;
      final opf = XmlDocument.parse(
        utf8.decode(opfBytes, allowMalformed: true),
      );
      final opfDirectory = path.posix.dirname(opfPath);
      final metadataNode = opf.descendants
          .whereType<XmlElement>()
          .where((node) => node.localName == 'metadata')
          .firstOrNull;
      final metadata = <String, dynamic>{};
      if (metadataNode != null) {
        for (final node in metadataNode.childElements) {
          final key = node.localName;
          if (key.isEmpty || metadata.containsKey(key)) continue;
          metadata[key] = node.innerText.trim();
        }
      }
      final manifest = <String, String>{};
      final manifestNode = opf.descendants
          .whereType<XmlElement>()
          .where((node) => node.localName == 'manifest')
          .firstOrNull;
      if (manifestNode != null) {
        for (final item in manifestNode.childElements.where(
          (node) => node.localName == 'item',
        )) {
          final id = item.getAttribute('id')?.trim() ?? '';
          final href = item.getAttribute('href')?.trim() ?? '';
          if (id.isEmpty || href.isEmpty) continue;
          manifest[id] = _normalizeEpubHref(
            opfDirectory == '.' ? href : path.posix.join(opfDirectory, href),
          );
        }
      }
      final titleByHref = <String, String>{};
      final ncxPath = files.keys.firstWhere(
        (name) => name.toLowerCase().endsWith('.ncx'),
        orElse: () => '',
      );
      if (ncxPath.isNotEmpty) {
        final ncx = XmlDocument.parse(
          utf8.decode(files[ncxPath]!, allowMalformed: true),
        );
        final ncxDirectory = path.posix.dirname(ncxPath);
        for (final point in ncx.descendants.whereType<XmlElement>().where(
          (node) => node.localName == 'navPoint',
        )) {
          final label = point.descendants
              .whereType<XmlElement>()
              .where((node) => node.localName == 'text')
              .firstOrNull
              ?.innerText
              .trim();
          final source = point.descendants
              .whereType<XmlElement>()
              .where((node) => node.localName == 'content')
              .firstOrNull
              ?.getAttribute('src')
              ?.trim();
          if (label == null ||
              label.isEmpty ||
              source == null ||
              source.isEmpty) {
            continue;
          }
          final target = source.split('#').first;
          titleByHref[_normalizeEpubHref(
                ncxDirectory == '.'
                    ? target
                    : path.posix.join(ncxDirectory, target),
              )] =
              label;
        }
      }
      final spineNode = opf.descendants
          .whereType<XmlElement>()
          .where((node) => node.localName == 'spine')
          .firstOrNull;
      final chapters = <_EpubChapter>[];
      if (spineNode != null) {
        for (final item in spineNode.childElements.where(
          (node) => node.localName == 'itemref',
        )) {
          final id = item.getAttribute('idref')?.trim() ?? '';
          final href = manifest[id];
          if (href == null || !files.containsKey(href)) continue;
          chapters.add(
            _EpubChapter(
              title:
                  titleByHref[href] ??
                  path.posix.basenameWithoutExtension(href),
              href: href,
            ),
          );
        }
      }
      return _EpubPackage(
        metadata: metadata,
        entries: files,
        chapters: chapters,
      );
    } on Object {
      return null;
    }
  }

  String _normalizeEpubHref(String value) {
    final clean = value.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
    return path.posix.normalize(Uri.decodeComponent(clean));
  }

  Future<bool> _ipReachable(String value, int timeoutMs) async {
    if (value.trim().isEmpty) return false;
    try {
      final socket = await Socket.connect(
        value.trim(),
        80,
        timeout: Duration(
          milliseconds: timeoutMs.clamp(500, 10000).toInt(),
        ),
      );
      await socket.close();
      return true;
    } on Object {
      return false;
    }
  }

  Future<String> _localIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            return address.address;
          }
        }
      }
    } on Object {
      // Fall through to loopback so the caller still gets a usable URL.
    }
    return '127.0.0.1';
  }

  Uint8List _rsaEncryptPkcs1(Uint8List message, Uint8List publicKey) {
    final key = _parseRsaPublicKey(publicKey);
    return _rsaEncryptBlock(message, key.modulus, key.exponent);
  }

  Uint8List _rsaEncryptMessage(
    Uint8List message,
    Uint8List der, {
    required bool publicKey,
  }) {
    final BigInt modulus;
    final BigInt exponent;
    if (publicKey) {
      final key = _parseRsaPublicKey(der);
      modulus = key.modulus;
      exponent = key.exponent;
    } else {
      final key = _parseRsaPrivateKey(der);
      modulus = key.modulus;
      exponent = key.privateExponent;
    }
    final blockSize = (modulus.bitLength + 7) ~/ 8;
    final maxBlock = blockSize - 11;
    if (maxBlock <= 0) throw const FormatException('RSA 密钥长度无效');
    final output = BytesBuilder(copy: false);
    for (var offset = 0; offset < message.length; offset += maxBlock) {
      final end = min(offset + maxBlock, message.length);
      output.add(
        _rsaEncryptBlock(message.sublist(offset, end), modulus, exponent),
      );
    }
    return output.takeBytes();
  }

  Uint8List _rsaDecryptMessage(
    Uint8List ciphertext,
    Uint8List der, {
    required bool publicKey,
  }) {
    final BigInt modulus;
    final BigInt exponent;
    if (publicKey) {
      final key = _parseRsaPublicKey(der);
      modulus = key.modulus;
      exponent = key.exponent;
    } else {
      final key = _parseRsaPrivateKey(der);
      modulus = key.modulus;
      exponent = key.privateExponent;
    }
    final blockSize = (modulus.bitLength + 7) ~/ 8;
    if (ciphertext.isEmpty || ciphertext.length % blockSize != 0) {
      throw const FormatException('RSA 密文长度无效');
    }
    final output = BytesBuilder(copy: false);
    for (var offset = 0; offset < ciphertext.length; offset += blockSize) {
      output.add(
        _rsaDecryptBlock(
          ciphertext.sublist(offset, offset + blockSize),
          modulus,
          exponent,
        ),
      );
    }
    return output.takeBytes();
  }

  Uint8List _rsaEncryptBlock(
    Uint8List message,
    BigInt modulus,
    BigInt exponent,
  ) {
    final blockSize = (modulus.bitLength + 7) ~/ 8;
    final paddingLength = blockSize - message.length - 3;
    if (paddingLength < 8) throw const FormatException('RSA 消息过长');
    final random = Random.secure();
    final encoded = Uint8List(blockSize);
    encoded[0] = 0;
    encoded[1] = 2;
    for (var index = 0; index < paddingLength; index++) {
      var value = 0;
      while (value == 0) {
        value = random.nextInt(256);
      }
      encoded[index + 2] = value;
    }
    encoded[2 + paddingLength] = 0;
    encoded.setRange(3 + paddingLength, blockSize, message);
    final encrypted = _unsignedBigInt(encoded).modPow(exponent, modulus);
    final output = Uint8List(blockSize);
    var value = encrypted;
    for (var index = blockSize - 1; index >= 0; index--) {
      output[index] = (value & BigInt.from(0xFF)).toInt();
      value >>= 8;
    }
    return output;
  }

  Uint8List _rsaDecryptBlock(
    Uint8List ciphertext,
    BigInt modulus,
    BigInt exponent,
  ) {
    final blockSize = (modulus.bitLength + 7) ~/ 8;
    final decrypted = _unsignedBigInt(ciphertext).modPow(exponent, modulus);
    final encoded = Uint8List(blockSize);
    var value = decrypted;
    for (var index = blockSize - 1; index >= 0; index--) {
      encoded[index] = (value & BigInt.from(0xFF)).toInt();
      value >>= 8;
    }
    if (encoded.length < 11 || encoded[0] != 0 || encoded[1] != 2) {
      throw const FormatException('RSA PKCS#1 填充无效');
    }
    var separator = -1;
    for (var index = 2; index < encoded.length; index++) {
      if (encoded[index] == 0) {
        separator = index;
        break;
      }
    }
    if (separator < 10) throw const FormatException('RSA PKCS#1 填充无效');
    return Uint8List.sublistView(encoded, separator + 1);
  }

  ({BigInt modulus, BigInt exponent}) _parseRsaPublicKey(Uint8List der) {
    final root = _DerReader(der).readToken();
    if (root.tag != 0x30) throw const FormatException('RSA 公钥不是 SEQUENCE');
    var rsaValue = root.value;
    final probe = _DerReader(root.value).readToken();
    if (probe.tag == 0x30) {
      final spki = _DerReader(root.value)..readToken();
      final bitString = spki.readToken();
      if (bitString.tag != 0x03 || bitString.value.isEmpty) {
        throw const FormatException('RSA 公钥缺少 BIT STRING');
      }
      final rsaRoot = _DerReader(bitString.value.sublist(1)).readToken();
      if (rsaRoot.tag != 0x30) {
        throw const FormatException('RSA 公钥不是 PKCS#1 SEQUENCE');
      }
      rsaValue = rsaRoot.value;
    }
    final rsa = _DerReader(rsaValue);
    final modulusToken = rsa.readToken();
    final exponentToken = rsa.readToken();
    if (modulusToken.tag != 0x02 || exponentToken.tag != 0x02) {
      throw const FormatException('RSA 公钥整数格式无效');
    }
    return (
      modulus: _unsignedBigInt(modulusToken.value),
      exponent: _unsignedBigInt(exponentToken.value),
    );
  }

  _RsaPrivateKey _parseRsaPrivateKey(Uint8List der) {
    final root = _DerReader(der).readToken();
    if (root.tag != 0x30) throw const FormatException('RSA 私钥不是 SEQUENCE');
    var rsaValue = root.value;
    final probeReader = _DerReader(root.value);
    final version = probeReader.readToken();
    if (version.tag != 0x02) {
      throw const FormatException('RSA 私钥版本无效');
    }
    if (probeReader.offset < probeReader.bytes.length &&
        probeReader.bytes[probeReader.offset] == 0x30) {
      probeReader.readToken();
      final payload = probeReader.readToken();
      if (payload.tag != 0x04) {
        throw const FormatException('RSA 私钥缺少 PKCS#1 OCTET STRING');
      }
      final rsaRoot = _DerReader(payload.value).readToken();
      if (rsaRoot.tag != 0x30) {
        throw const FormatException('RSA 私钥不是 PKCS#1 SEQUENCE');
      }
      rsaValue = rsaRoot.value;
    }
    final rsa = _DerReader(rsaValue);
    final values = <List<int>>[];
    while (rsa.offset < rsa.bytes.length && values.length < 4) {
      final token = rsa.readToken();
      if (token.tag != 0x02) {
        throw const FormatException('RSA 私钥整数格式无效');
      }
      values.add(token.value);
    }
    if (values.length < 4) throw const FormatException('RSA 私钥字段不完整');
    return _RsaPrivateKey(
      modulus: _unsignedBigInt(values[1]),
      exponent: _unsignedBigInt(values[2]),
      privateExponent: _unsignedBigInt(values[3]),
    );
  }

  Uint8List _decodeBase64(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) return Uint8List(0);
    return base64Decode(normalized);
  }

  BigInt _unsignedBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final byte in bytes) {
      result = (result << 8) | BigInt.from(byte & 0xFF);
    }
    return result;
  }

  String _cacheDigest(String value) => HikerHostDigest.cacheKey(value);

  Object? _getValue(String key, Object? fallback) =>
      _stateStore.getStored(key, fallback);

  Future<void> _setValue(String key, Object? value) =>
      _stateStore.setStored(key, value);

  String _globalKey(List<dynamic> args, int index) =>
      'hiker.var.global.${_arg(args, index)}';

  String _variableKey(String method, List<dynamic> args, int index) {
    final key = _arg(args, index);
    if (method.contains('My')) return 'hiker.var.my.$ruleTitle@$key';
    return 'hiker.var.global.$key';
  }

  Object? _readFile(List<dynamic> args, {required bool base64Mode}) =>
      _fileService.read(rawPath: _arg(args, 0), base64Mode: base64Mode);

  Future<void> _writeFile(List<dynamic> args) =>
      _fileService.writeText(_arg(args, 0), _arg(args, 1));

  Future<void> _writeBinaryFile(List<dynamic> args) => _fileService.writeBinary(
    _arg(args, 0),
    _decodeBase64(_arg(args, 1)),
  );

  Future<void> _appendBinaryFile(List<dynamic> args) =>
      _fileService.appendBinary(
        _arg(args, 0),
        _decodeBase64(_arg(args, 1)),
      );

  Future<void> _writeHexFile(List<dynamic> args) =>
      _fileService.writeHex(_arg(args, 0), _arg(args, 1));

  int _copyFiles(List<dynamic> args) =>
      _fileService.copyFiles(_arg(args, 0), _arg(args, 1));

  Future<void> _downloadFile(List<dynamic> args) async {
    final url = _arg(args, 0);
    final target = File(
      _resolvePath(
        args.length > 1 && _arg(args, 1).isNotEmpty ? _arg(args, 1) : url,
      ),
    );
    final response = await dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    await target.parent.create(recursive: true);
    await target.writeAsBytes(response.data ?? const [], flush: true);
  }

  Future<String> _saveImage(List<dynamic> args) async {
    final url = _arg(args, 0);
    if (url.isEmpty) throw const FileSystemException('图片地址为空');
    final uri = Uri.tryParse(url);
    final urlName = uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last
        : 'image_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final name = path.basename(urlName).isEmpty
        ? 'image_${DateTime.now().millisecondsSinceEpoch}.jpg'
        : path.basename(urlName);
    final rawTarget = args.length > 1 ? _arg(args, 1).trim() : '';
    // 883 的 saveImage(url, file) 第二参是目标文件；主题导入图标脚本
    // 依赖该路径落盘后再用 fileExist 判断。只有缺省时才保存到下载目录。
    final target = rawTarget.isEmpty
        ? File(path.join(store.paths.downloads.path, name))
        : _resolveFile(rawTarget);
    final response = await dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    await target.parent.create(recursive: true);
    await target.writeAsBytes(response.data ?? const [], flush: true);
    return target.path;
  }

  Future<bool?> _confirm(List<dynamic> args) async {
    final context = Get.context;
    if (context == null) return false;
    final event = args.isNotEmpty && args.first is Map
        ? Map<String, dynamic>.from(args.first as Map)
        : <String, dynamic>{
            'title': _arg(args, 0),
            'content': _arg(args, 1),
          };
    final title = event['title']?.toString().trim() ?? '';
    final content = event['content']?.toString().trim() ?? '';
    final confirmText = event['confirmText']?.toString().trim() ?? '';
    final cancelText = event['cancelText']?.toString().trim() ?? '';
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: Text(title.isEmpty ? '请确认' : title),
        content: content.isEmpty ? null : Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancelText.isEmpty ? '取消' : cancelText),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmText.isEmpty ? '确定' : confirmText),
          ),
        ],
      ),
    );
  }

  Future<Object?> _selectOption(List<dynamic> args) async {
    if (args.isEmpty || args.first is! Map) return null;
    final event = Map<String, dynamic>.from(args.first as Map);
    final options = event['options'];
    if (options is! List || options.isEmpty) return null;
    final context = Get.context;
    if (context == null) return null;
    final labels = [
      for (final option in options)
        if (option is Map)
          (option['title'] ?? option['name'] ?? '').toString()
        else
          option?.toString() ?? '',
    ];
    final icons = [
      for (final option in options)
        if (option is Map)
          (option['icon'] ?? option['img'] ?? option['pic_url'] ?? '')
              .toString()
        else
          '',
    ];
    final largeList = options.length > 24;
    final selectedIndexHint = (event['selectedIndex'] as num?)?.toInt() ?? -1;
    final selected = await showHikerChoiceGridDialog<int>(
      context: context,
      title: event['title']?.toString() ?? '请选择',
      searchHint: largeList ? '搜索' : null,
      entries: [
        for (var index = 0; index < labels.length; index++)
          HikerChoiceEntry<int>(
            value: index,
            label: labels[index],
            selected:
                index >= 0 &&
                index < labels.length &&
                index == selectedIndexHint,
            builder: icons[index].trim().isNotEmpty
                ? (tileContext) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipOval(
                          child: Image.network(
                            icons[index],
                            width: 24,
                            height: 24,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.public, size: 22),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            labels[index],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    );
                  }
                : null,
          ),
      ],
    );
    // Hiker 883 的 showSelectOptions 异步事件只传选中下标和原始 options；
    // 由脚本侧依据 MY_INDEX 取回对象，不能把 Map 转成 "[object Object]"。
    return selected;
  }

  File _resolveFile(String value) => File(_resolvePath(value));

  String _resolvePath(String value) => _pathResolver.resolve(value);

  Future<String> _approveSelectedPath(String? value) async {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return '';
    String resolved;
    try {
      resolved = Uri.tryParse(raw)?.scheme == 'file'
          ? File.fromUri(Uri.parse(raw)).absolute.path
          : File(raw).absolute.path;
    } on Object {
      resolved = File(raw).absolute.path;
    }
    approvedExternalPaths.add(path.normalize(resolved));
    final grants = approvedExternalPaths.toList(growable: false);
    await store.settingsBox.put(
      HikerStorageKeys.externalFileGrantsKey,
      grants.length <= 64 ? grants : grants.sublist(grants.length - 64),
    );
    return resolved.replaceAll('\\', '/');
  }

  Map<String, Object?> _fileInfo(String rawPath) =>
      _fileService.fileInfo(rawPath);

  List<Map<String, Object?>> _listFiles(String rawPath) =>
      _fileService.listFiles(rawPath);

  List<Map<String, Object?>> _scanMediaFiles(String kind) {
    final normalizedKind = kind.trim().toLowerCase();
    final audio = normalizedKind != 'video';
    final extensions = audio
        ? const {
            '.mp3',
            '.m4a',
            '.aac',
            '.flac',
            '.wav',
            '.ogg',
            '.opus',
            '.wma',
          }
        : const {
            '.mp4',
            '.mkv',
            '.m3u8',
            '.flv',
            '.mov',
            '.webm',
            '.avi',
            '.m4v',
          };
    final roots = <Directory>[];
    final userProfile = Platform.environment['USERPROFILE']?.trim() ?? '';
    if (userProfile.isNotEmpty) {
      roots.addAll([
        Directory(path.join(userProfile, audio ? 'Music' : 'Videos')),
        Directory(path.join(userProfile, 'Downloads')),
      ]);
    }
    roots.add(store.paths.downloads);
    final seenRoots = <String>{};
    final seenFiles = <String>{};
    final files = <File>[];
    for (final root in roots) {
      final normalizedRoot = path.normalize(root.absolute.path);
      if (!seenRoots.add(normalizedRoot) || !root.existsSync()) continue;
      try {
        for (final entity in root.listSync(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is! File || files.length >= 5000) continue;
          if (!extensions.contains(path.extension(entity.path).toLowerCase())) {
            continue;
          }
          final normalizedFile = path.normalize(entity.absolute.path);
          if (seenFiles.add(normalizedFile)) files.add(entity);
        }
      } on FileSystemException {
        // A user directory may be unreadable; continue with the remaining roots.
      }
    }
    files.sort((left, right) {
      DateTime leftTime;
      DateTime rightTime;
      try {
        leftTime = left.lastModifiedSync();
      } catch (_) {
        leftTime = DateTime.fromMillisecondsSinceEpoch(0);
      }
      try {
        rightTime = right.lastModifiedSync();
      } catch (_) {
        rightTime = DateTime.fromMillisecondsSinceEpoch(0);
      }
      return rightTime.compareTo(leftTime);
    });
    return [
      {
        'title': audio ? '本地音乐' : '本地视频',
        'path': '',
        'size': '${files.length}个文件',
        'type': audio ? 'audio' : 'video',
        'children': [
          for (final file in files) _scannedMediaInfo(file, audio: audio),
        ],
      },
    ];
  }

  Map<String, Object?> _scannedMediaInfo(File file, {required bool audio}) {
    final normalizedPath = file.absolute.path.replaceAll('\\', '/');
    final fileUri = 'file://$normalizedPath';
    final extension = path.extension(file.path);
    final stem = file.path.substring(0, file.path.length - extension.length);
    final lyric = File('$stem.lrc');
    String coverPath = '';
    for (final suffix in const ['.jpg', '.jpeg', '.png', '.webp']) {
      final candidate = File('$stem$suffix');
      if (candidate.existsSync()) {
        coverPath = 'file://${candidate.absolute.path.replaceAll('\\', '/')}';
        break;
      }
    }
    var size = 0;
    try {
      size = file.lengthSync();
    } on FileSystemException {
      // Keep the scan result even when metadata cannot be read.
    }
    return {
      'title': path.basenameWithoutExtension(file.path),
      'path': fileUri,
      'size': _formatFileSize(size),
      'type': audio ? 'audio' : 'video',
      'lrc': lyric.existsSync()
          ? 'file://${lyric.absolute.path.replaceAll('\\', '/')}'
          : '',
      'pic': coverPath,
    };
  }

  String _formatFileSize(int bytes) => HikerHostFileService.formatSize(bytes);

  String _renameFile(String sourcePath, String newName) =>
      _fileService.rename(sourcePath, newName);

  String _cookieHeader(String host) => _stateStore.cookieHeader(host);

  String _arg(List<dynamic> args, int index) =>
      index < args.length ? args[index]?.toString() ?? '' : '';

  int _integer(List<dynamic> args, int index, int fallback) {
    if (index >= args.length) return fallback;
    final value = args[index];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  Map<String, dynamic> _options(List<dynamic> args, int index) {
    if (index >= args.length || args[index] is! Map) {
      return const {};
    }
    return Map<String, dynamic>.from(args[index] as Map);
  }

  Map<String, String> _stringHeaders(Object? value) =>
      HikerHostNetworkCodec.stringHeaders(value);

  Duration _timeout(Map<String, dynamic> options) =>
      HikerHostNetworkCodec.timeout(options);
}

class _RawHostRequest {
  const _RawHostRequest({
    required this.token,
    required this.body,
  });

  final String token;
  final String body;
}

class _EpubPackage {
  const _EpubPackage({
    required this.metadata,
    required this.entries,
    required this.chapters,
  });

  final Map<String, dynamic> metadata;
  final Map<String, List<int>> entries;
  final List<_EpubChapter> chapters;
}

class _EpubChapter {
  const _EpubChapter({required this.title, required this.href});

  final String title;
  final String href;
}

extension _HikerFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
