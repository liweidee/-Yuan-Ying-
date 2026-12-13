import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as path;
import 'package:pointycastle/api.dart' as pc;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/desede_engine.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/block/modes/cfb.dart';
import 'package:pointycastle/block/modes/ctr.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/block/modes/ofb.dart';
import 'package:pointycastle/digests/sha1.dart';
import 'package:pointycastle/digests/md2.dart';
import 'package:pointycastle/digests/sha224.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/digests/sha384.dart';
import 'package:pointycastle/digests/sha512.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/stream/ctr.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_builtin_assets.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_directory_share_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_esm_adapter.dart';
import 'package:yuanying/modules/hiker/services/hiker_private_js_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_proxy_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_qr_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_webdav_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';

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
    Set<String>? approvedExternalPaths,
    this.hikerUrlSource = '',
    this.lazyPluginSource = '',
    this.cryptoJsSource = '',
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
  final Set<String> approvedExternalPaths;
  final String hikerUrlSource;
  final String lazyPluginSource;
  final String cryptoJsSource;
  final List<String> warnings = [];
  String _lastResponseBody = '';
  String actionUrl = '';
  late final HikerWebDavService _webDav = HikerWebDavService(
    dio: dio,
    resolvePath: _resolvePath,
  );
  static final Map<String, Map<String, String>> _cookies = {};
  static final Map<String, String> _variables = {};
  static final Map<String, Object?> _globalMap = {};
  static final Dio _hikerTlsCompatibilityDio = Dio()
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..idleTimeout = const Duration(seconds: 15)
        ..autoUncompress = true
        ..badCertificateCallback = (cert, host, port) => true,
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
    Set<String>? approvedExternalPaths,
    String hikerUrlSource = '',
    String lazyPluginSource = '',
    String cryptoJsSource = '',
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
      approvedExternalPaths: approvedExternalPaths ?? <String>{},
      hikerUrlSource: hikerUrlSource,
      lazyPluginSource: lazyPluginSource,
      cryptoJsSource: cryptoJsSource,
    );
    server.listen(bridge._handleSocket);
    return bridge;
  }

  Future<void> close() async {
    await server.close();
  }

  Future<void> prefetch(String url, {String? userAgent}) async {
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
      return;
    }
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return;
    }
    final headers = <String, String>{
      if (userAgent != null && userAgent.isNotEmpty) 'User-Agent': userAgent,
      'Referer': _sameOriginReferer(uri),
    };
    await _network('fetch', [
      url,
      {
        'headers': headers,
      },
    ]);
  }

  static String _sameOriginReferer(Uri uri) {
    if (!uri.hasAuthority || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '';
    }
    return '${uri.scheme}://${uri.authority}/';
  }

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
        return _variables[key] ?? (args.length > 1 ? args[1] : '');
      case 'putVar':
      case 'putVar2':
      case 'putMyVar':
        final key = _variableKey(method, args, 0);
        if (key.isNotEmpty) {
          final value = args.length > 1 ? args[1] : '';
          _variables[key] = value is String ? value : jsonEncode(value);
        }
        return null;
      case 'clearVar':
      case 'clearMyVar':
        _variables.remove(_variableKey(method, args, 0));
        return null;
      case 'listMyVarKeys':
        final prefix = '$ruleTitle@';
        return [
          for (final key in _variables.keys)
            if (key.startsWith(prefix)) key,
        ].map((key) => key.substring(prefix.length)).toList(growable: false);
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
        return _globalMap.containsKey(_arg(args, 0));
      case 'globalMapGet':
        return _globalMap[_arg(args, 0)];
      case 'globalMapPut':
        _globalMap[_arg(args, 0)] = args.length > 1 ? args[1] : null;
        return args.length > 1 ? args[1] : null;
      case 'globalMapRemove':
        return _globalMap.remove(_arg(args, 0));
      case 'globalMapEntries':
        return [
          for (final entry in _globalMap.entries)
            {'key': entry.key, 'value': entry.value},
        ];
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
          for (final rule in store.allRules.take(_integer(args, 0, 20)))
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
        try {
          SmartDialog.showLoading(msg: _arg(args, 0));
        } catch (_) {
          // A host without a mounted overlay cannot display loading UI.
        }
        return null;
      case 'hideLoading':
        try {
          await SmartDialog.dismiss(status: SmartStatus.loading);
        } catch (_) {
          // Keep the runtime result intact when no dialog overlay exists.
        }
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
    final migrated = _migrateLegacyHikerUrl(_arg(args, 0));
    if (migrated.startsWith('hiker://home')) {
      final raw = migrated.split('#').first;
      final separator = raw.indexOf('@');
      if (separator >= 0 && separator + 1 < raw.length) {
        final encoded = raw.substring(separator + 1);
        final title = _decodeHikerHomeTitle(encoded);
        final rule = store.rule(title);
        return rule == null ? 'null' : jsonEncode(rule.toShareJson());
      }
      return jsonEncode([
        for (final rule in store.allRules) rule.toShareJson(),
      ]);
    }
    final spec = HikerUrlCodec.parseRequest(migrated);
    final url = HikerUrlCodec.requestUrlWithoutFragment(spec.url);
    final uri = Uri.tryParse(url);
    if (uri == null) return '';
    if (uri.scheme == 'hiker' && uri.host == 'page') {
      return _hikerPageResponse(uri);
    }
    if (uri.scheme == 'file' || uri.scheme == 'hiker') {
      if (uri.scheme == 'hiker' && uri.host == 'assets') {
        final name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
        final assetPath = switch (name.toLowerCase()) {
          'crypto-java.js' => 'assets/hiker/cryptojs.compat.js',
          'hikerurl.js' => HikerBuiltinAssets.hikerUrl.assetPath,
          'plugin.js' => HikerBuiltinAssets.plugin.assetPath,
          _ => '',
        };
        if (assetPath.isNotEmpty) {
          return rootBundle.loadString(assetPath);
        }
      }
      final content = _readFile([url], base64Mode: false);
      return content;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return '';

    final rawOptions = args.length > 1 && args[1] is Map
        ? Map<String, dynamic>.from(args[1] as Map)
        : <String, dynamic>{};
    final requestMethod = method.toLowerCase().contains('post')
        ? 'POST'
        : (rawOptions['method']?.toString().toUpperCase() ?? spec.method);
    final headers = <String, String>{...spec.headers};
    final rawHeaders = rawOptions['headers'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final value = entry.value;
        if (value == null) continue;
        headers[entry.key.toString()] = value is List
            ? value.join(', ')
            : value.toString();
      }
    }
    if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] = HikerScriptBuilder.mobileUa;
    }
    final cookie = _cookieHeader(uri.host);
    if (cookie.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'cookie')) {
      headers['Cookie'] = cookie;
    }
    var body = rawOptions['body'] ?? rawOptions['data'];
    final bodyBase64 = rawOptions['bodyBase64']?.toString() ?? '';
    if (bodyBase64.isNotEmpty) {
      body = base64Decode(bodyBase64);
    } else {
      final encoded = HikerRequestBodyCodec.encodePost(body);
      body = encoded.value;
      if (encoded.contentType != null) {
        headers.putIfAbsent('Content-Type', () => encoded.contentType!);
      }
    }
    final timeout = _timeout(rawOptions);

    final requestOptions = Options(
      method: requestMethod,
      headers: headers,
      responseType: ResponseType.bytes,
      followRedirects: rawOptions['followRedirects'] != false,
      validateStatus: (_) => true,
      sendTimeout: timeout,
      receiveTimeout: timeout,
    );
    Response<List<int>> response;
    try {
      response = await dio.request<List<int>>(
        url,
        data: body,
        options: requestOptions,
      );
    } on DioException catch (error) {
      if (!_isTlsHandshakeFailure(error)) rethrow;
      try {
        response = await HttpClientFactory.http11Dio.request<List<int>>(
          url,
          data: body,
          options: requestOptions,
        );
      } on DioException catch (retryError) {
        if (!_isTlsHandshakeFailure(retryError)) rethrow;
        response = await _hikerTlsCompatibilityDio.request<List<int>>(
          url,
          data: body,
          options: requestOptions,
        );
      }
    }
    final bytes = response.data ?? const <int>[];
    final toHex = rawOptions['toHex'] == true;
    final binary =
        rawOptions['buffer'] == true || rawOptions['inputStream'] == true;
    var content = binary || toHex
        ? (toHex
              ? bytes
                    .map((value) => value.toRadixString(16).padLeft(2, '0'))
                    .join()
              : base64Encode(bytes))
        : _decodeResponse(
            bytes,
            response.headers.value(Headers.contentTypeHeader),
          );
    if (!binary && !toHex && uri.path.toLowerCase().endsWith('.js')) {
      content = HikerEsmAdapter.transform(content);
    }
    _lastResponseBody = binary ? '' : content;
    final responseHeaders = <String, String>{};
    response.headers.forEach((key, values) {
      if (values.isNotEmpty) {
        responseHeaders[key] = values.join(', ');
        if (key.toLowerCase() == 'set-cookie') {
          for (final value in values) {
            _storeCookie(uri.host, value);
          }
        }
      }
    });
    final wantsEnvelope =
        rawOptions['withHeaders'] == true ||
        rawOptions['withStatusCode'] == true ||
        rawOptions['onlyHeaders'] == true;
    if (!wantsEnvelope) return content;
    return jsonEncode({
      'body': rawOptions['onlyHeaders'] == true ? '' : content,
      'headers': responseHeaders,
      'url': response.realUri.toString(),
      'statusCode': response.statusCode ?? 0,
    });
  }

  String _hikerPageResponse(Uri uri) {
    final title = (uri.queryParameters['rule'] ?? ruleTitle).trim();
    final rule = store.rule(title);
    if (rule == null) return '';
    final path = uri.pathSegments.join('/');
    Object? pages = rule.raw['pages'];
    if (pages is String) {
      try {
        pages = jsonDecode(pages);
      } on FormatException {
        return '';
      }
    }
    if (pages is! List) return '';
    for (final page in pages) {
      if (page is! Map || page['path']?.toString() != path) continue;
      final pageRule = HikerEsmAdapter.transformEvalRule(
        _prepareHikerPageRule(page['rule']?.toString() ?? ''),
      );
      return jsonEncode({
        ...page.map((key, value) => MapEntry(key.toString(), value)),
        'path': path,
        'rule': pageRule,
        'params': uri.queryParameters,
      });
    }
    return '';
  }

  String _prepareHikerPageRule(String source) {
    final needsLegacy =
        RegExp(
          r'\b(?:if|while|for)\s*\([^)]*\)\s*(?:let|const)\b',
        ).hasMatch(source) ||
        RegExp(
          r'\b(?:let|const)\s+[A-Za-z_$][\w$]*\s*,[^;\n]*\b([A-Za-z_$][\w$]*)\s*=\s*\1\b',
        ).hasMatch(source);
    if (!needsLegacy) return source;
    var value = source.replaceAllMapped(
      RegExp(r'\b(?:let|const)\s+([A-Za-z_$][\w$]*)\s*=\s*\1\b'),
      (match) => '${match[1]} = ${match[1]}',
    );
    value = value.replaceAllMapped(
      RegExp(
        r'(\b(?:let|const)\s+[A-Za-z_$][\w$]*)\s*,\s*([A-Za-z_$][\w$]*)\s*=\s*\2\b',
      ),
      (match) => '${match[1]}; ${match[2]} = ${match[2]}',
    );
    return value.replaceAll(
      RegExp(r'\b(?:let|const)(?=\s*(?:[A-Za-z_$]|\[|\{))'),
      'var',
    );
  }

  static bool _isTlsHandshakeFailure(DioException error) {
    final nested = error.error;
    final text = '${error.message}\n$nested'.toLowerCase();
    return nested is HandshakeException ||
        text.contains('handshakeexception') ||
        text.contains('connection terminated during handshake');
  }

  String _decodeResponse(List<int> bytes, String? contentType) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3));
    }
    var charset = RegExp(
      r'''charset\s*=\s*["']?([^;"'\s]+)''',
      caseSensitive: false,
    ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
    if (charset == null) {
      final preview = latin1.decode(
        bytes.take(1024).toList(growable: false),
      );
      charset = RegExp(
        r'''charset\s*=\s*["']?([^"'\s/>]+)''',
        caseSensitive: false,
      ).firstMatch(preview)?.group(1)?.toLowerCase();
    }
    if (charset == 'gbk' || charset == 'gb2312' || charset == 'gb18030') {
      try {
        return utf8.decode(bytes);
      } on FormatException {
        return const GbkCodec(allowInvalid: true).decode(bytes);
      }
    }
    if (charset == 'iso-8859-1' || charset == 'latin1') {
      return latin1.decode(bytes);
    }
    if (charset != null) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return const GbkCodec(allowInvalid: true).decode(bytes);
    }
  }

  static String _migrateLegacyHikerUrl(String value) {
    const drRoot = 'https://dr.playdreamer.cn/';
    const prefixes = <String>[
      'https://hjdhnx.coding.net/p/hiker/d/dr/git/raw/master/',
      'http://hjdhnx.coding.net/p/hiker/d/dr/git/raw/master/',
      'https://gitcode.net/qq_32394351/dr/-/raw/master/',
      'http://gitcode.net/qq_32394351/dr/-/raw/master/',
    ];
    for (final prefix in prefixes) {
      if (value.startsWith(prefix)) {
        return '$drRoot${value.substring(prefix.length)}';
      }
    }
    return value;
  }

  static String _decodeHikerHomeTitle(String value) {
    try {
      return Uri.decodeComponent(value);
    } on Object {
      return value;
    }
  }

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

  String _digest(List<dynamic> args) {
    final algorithm = _arg(args, 0).toUpperCase();
    final input = _decodeBase64(_arg(args, 1));
    final digestBytes = switch (algorithm) {
      'MD5' => md5.convert(input).bytes,
      'MD2' => MD2Digest().process(input),
      'SHA-1' || 'SHA1' => sha1.convert(input).bytes,
      'SHA-224' || 'SHA224' => sha224.convert(input).bytes,
      'SHA-256' || 'SHA256' => sha256.convert(input).bytes,
      'SHA-384' || 'SHA384' => sha384.convert(input).bytes,
      'SHA-512' || 'SHA512' => sha512.convert(input).bytes,
      _ => throw UnsupportedError('不支持的摘要算法：$algorithm'),
    };
    return base64Encode(digestBytes);
  }

  String _hmac(List<dynamic> args) {
    final algorithm = _arg(args, 0).toUpperCase();
    final input = _decodeBase64(_arg(args, 1));
    final key = _decodeBase64(_arg(args, 2));
    final digest = switch (algorithm) {
      'MD5' => Hmac(md5, key),
      'SHA-1' || 'SHA1' => Hmac(sha1, key),
      'SHA-224' || 'SHA224' => Hmac(sha224, key),
      'SHA-256' || 'SHA256' => Hmac(sha256, key),
      'SHA-384' || 'SHA384' => Hmac(sha384, key),
      'SHA-512' || 'SHA512' => Hmac(sha512, key),
      _ => throw UnsupportedError('不支持的 HMAC 算法：$algorithm'),
    };
    return base64Encode(digest.convert(input).bytes);
  }

  String _pbkdf2(List<dynamic> args) {
    final algorithm = _arg(args, 0).toUpperCase();
    final password = _decodeBase64(_arg(args, 1));
    final salt = _decodeBase64(_arg(args, 2));
    final iterations = _integer(args, 3, 1).clamp(1, 1000000).toInt();
    final keyLength = _integer(args, 4, 32).clamp(1, 1024).toInt();
    final derivator = PBKDF2KeyDerivator(
      HMac.withDigest(
        switch (algorithm) {
          'SHA-1' || 'SHA1' => SHA1Digest(),
          'SHA-224' || 'SHA224' => SHA224Digest(),
          'SHA-256' || 'SHA256' => SHA256Digest(),
          'SHA-384' || 'SHA384' => SHA384Digest(),
          'SHA-512' || 'SHA512' => SHA512Digest(),
          _ => throw UnsupportedError('不支持的 PBKDF2 算法：$algorithm'),
        },
      ),
    )..init(Pbkdf2Parameters(salt, iterations, keyLength));
    return base64Encode(derivator.process(password));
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
    final parts = transformation.split('/');
    if (parts.isEmpty) {
      throw UnsupportedError('不支持的加密算法：$transformation');
    }
    final algorithm = parts[0];
    final mode = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : 'CBC';
    final padding = parts.length > 2 && parts[2].isNotEmpty
        ? parts[2]
        : 'PKCS7';
    if (operation != 'encrypt' && operation != 'decrypt') {
      throw UnsupportedError('不支持的加解密操作：$operation');
    }
    final blockCipher = _hikerBlockCipher(algorithm);
    final normalizedKey = _normalizeCipherKey(algorithm, key);
    if (mode == 'GCM') {
      final cipher = GCMBlockCipher(blockCipher)
        ..init(
          operation == 'encrypt',
          pc.AEADParameters(
            pc.KeyParameter(normalizedKey),
            tagLength,
            iv,
            Uint8List(0),
          ),
        );
      return base64Encode(cipher.process(input));
    }
    final blockMode = _hikerBlockMode(blockCipher, mode, iv);
    final params = mode == 'ECB'
        ? pc.KeyParameter(normalizedKey)
        : pc.ParametersWithIV(pc.KeyParameter(normalizedKey), iv);
    blockMode.init(operation == 'encrypt', params);
    final payload = operation == 'encrypt'
        ? _applyCipherPadding(input, blockMode.blockSize, padding)
        : input;
    if (payload.length % blockMode.blockSize != 0) {
      throw const FormatException('密文长度不是加密块大小的整数倍');
    }
    final output = Uint8List(payload.length);
    for (
      var offset = 0;
      offset < payload.length;
      offset += blockMode.blockSize
    ) {
      blockMode.processBlock(payload, offset, output, offset);
    }
    return base64Encode(
      operation == 'encrypt' ? output : _removeCipherPadding(output, padding),
    );
  }

  pc.BlockCipher _hikerBlockCipher(String algorithm) {
    return switch (algorithm) {
      'AES' => AESEngine(),
      // DesBase is wrapped by DESedeEngine. Repeating the DES key three
      // times gives the EDE(K, K, K) single-DES operation used by CryptoJS.
      'DES' ||
      '3DES' ||
      'TRIPLEDES' ||
      'TRIPLE-DES' ||
      'DESEDE' => DESedeEngine(),
      _ => throw UnsupportedError('不支持的加密算法：$algorithm'),
    };
  }

  Uint8List _normalizeCipherKey(String algorithm, Uint8List source) {
    Uint8List padTo(int length) {
      return Uint8List(length)
        ..setRange(0, source.length.clamp(0, length), source);
    }

    if (algorithm == 'DES') {
      final key = padTo(8);
      return Uint8List.fromList([...key, ...key, ...key]);
    }
    if (algorithm == '3DES' ||
        algorithm == 'TRIPLEDES' ||
        algorithm == 'TRIPLE-DES' ||
        algorithm == 'DESEDE') {
      if (source.length == 16) {
        return Uint8List.fromList([...source, ...source.sublist(0, 8)]);
      }
      if (source.length == 8) {
        return Uint8List.fromList([...source, ...source, ...source]);
      }
      return padTo(24);
    }
    if (source.length != 16 && source.length != 24 && source.length != 32) {
      throw const FormatException('AES 密钥长度必须为 16、24 或 32 字节');
    }
    return source;
  }

  pc.BlockCipher _hikerBlockMode(
    pc.BlockCipher cipher,
    String mode,
    Uint8List iv,
  ) {
    if (mode != 'ECB' && iv.isEmpty) {
      throw const FormatException('当前加密模式需要偏移量 iv');
    }
    if (mode != 'ECB' && iv.length != cipher.blockSize) {
      throw const FormatException('偏移量 iv 长度与加密块大小不一致');
    }
    return switch (mode) {
      'ECB' => cipher,
      'CBC' => CBCBlockCipher(cipher),
      'CFB' => CFBBlockCipher(cipher, cipher.blockSize),
      'OFB' => OFBBlockCipher(cipher, cipher.blockSize),
      'CTR' => CTRBlockCipher(cipher.blockSize, CTRStreamCipher(cipher)),
      _ => throw UnsupportedError('不支持的加密模式：$mode'),
    };
  }

  Uint8List _applyCipherPadding(
    Uint8List input,
    int blockSize,
    String padding,
  ) {
    final normalized = padding.replaceAll('-', '').toUpperCase();
    if (normalized == 'NOPADDING') {
      if (input.length % blockSize != 0) {
        throw const FormatException('NoPadding 要求输入长度与加密块对齐');
      }
      return input;
    }
    if (normalized == 'ZEROPADDING') {
      final length = (input.length + blockSize - 1) ~/ blockSize * blockSize;
      return Uint8List(length)..setRange(0, input.length, input);
    }
    final padLength = blockSize - input.length % blockSize;
    final result = Uint8List(input.length + padLength)
      ..setRange(0, input.length, input);
    if (normalized == 'ANSIX923') {
      result[result.length - 1] = padLength;
    } else if (normalized == 'ISO97971' || normalized == 'ISO78164') {
      result[input.length] = 0x80;
    } else {
      result.fillRange(input.length, result.length, padLength);
    }
    return result;
  }

  Uint8List _removeCipherPadding(Uint8List input, String padding) {
    final normalized = padding.replaceAll('-', '').toUpperCase();
    if (normalized == 'NOPADDING' || input.isEmpty) return input;
    if (normalized == 'ZEROPADDING') {
      var end = input.length;
      while (end > 0 && input[end - 1] == 0) {
        end--;
      }
      return Uint8List.sublistView(input, 0, end);
    }
    if (normalized == 'ISO97971' || normalized == 'ISO78164') {
      var end = input.length;
      while (end > 0 && input[end - 1] == 0) {
        end--;
      }
      if (end == 0 || input[end - 1] != 0x80) {
        throw const FormatException('ISO97971 填充格式无效');
      }
      return Uint8List.sublistView(input, 0, end - 1);
    }
    final padLength = normalized == 'ANSIX923' ? input.last : input.last;
    if (padLength <= 0 || padLength > input.length) {
      throw const FormatException('PKCS7/AnsiX923 填充格式无效');
    }
    if (normalized == 'ANSIX923') {
      for (var i = input.length - padLength; i < input.length - 1; i++) {
        if (input[i] != 0) throw const FormatException('AnsiX923 填充格式无效');
      }
    } else {
      for (var i = input.length - padLength; i < input.length; i++) {
        if (input[i] != padLength) {
          throw const FormatException('PKCS7 填充格式无效');
        }
      }
    }
    return Uint8List.sublistView(input, 0, input.length - padLength);
  }

  String _decodeHikerString(List<dynamic> args) {
    final raw = _arg(args, 0);
    if (raw.isEmpty) return '';
    final charset = _arg(args, 1).trim().toLowerCase();
    var encoded = raw.replaceAll(RegExp(r'%(?![0-9a-fA-F]{2})'), '%25');
    encoded = encoded.replaceAll('+', '%2B');
    try {
      final bytes = _decodePercentBytes(encoded);
      if (charset == 'gbk' || charset == 'gb2312' || charset == 'gb18030') {
        return const GbkCodec(allowInvalid: true).decode(bytes);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } on FormatException {
      return raw;
    }
  }

  String _encodeHikerString(List<dynamic> args) {
    final raw = _arg(args, 0);
    if (raw.isEmpty) return '';
    final charset = _arg(args, 1).trim().toLowerCase();
    if (charset.isEmpty ||
        charset == 'utf-8' ||
        charset == 'utf8' ||
        charset == '*') {
      return raw;
    }
    final List<int> bytes;
    try {
      bytes = charset == 'gbk' || charset == 'gb2312' || charset == 'gb18030'
          ? const GbkCodec(allowInvalid: true).encode(raw)
          : utf8.encode(raw);
    } on Object {
      return raw;
    }
    final buffer = StringBuffer();
    for (final byte in bytes) {
      if (byte >= 0x30 && byte <= 0x39 ||
          byte >= 0x41 && byte <= 0x5A ||
          byte >= 0x61 && byte <= 0x7A ||
          byte == 0x2D ||
          byte == 0x2E ||
          byte == 0x5F ||
          byte == 0x2A) {
        buffer.writeCharCode(byte);
      } else if (byte == 0x20) {
        buffer.write('+');
      } else {
        buffer
          ..write('%')
          ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return buffer.toString();
  }

  List<int> _decodePercentBytes(String value) {
    final bytes = <int>[];
    for (var index = 0; index < value.length; index++) {
      final code = value.codeUnitAt(index);
      if (code == 0x25 && index + 2 < value.length) {
        final parsed = int.tryParse(
          value.substring(index + 1, index + 3),
          radix: 16,
        );
        if (parsed != null) {
          bytes.add(parsed);
          index += 2;
          continue;
        }
      }
      bytes.add(code & 0xFF);
    }
    return bytes;
  }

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

  String _cacheDigest(String value) =>
      md5.convert(utf8.encode(value)).toString();

  Object? _getValue(String key, Object? fallback) {
    final value = store.settingsBox.get(key);
    return value ?? fallback;
  }

  Future<void> _setValue(String key, Object? value) async {
    if (value == null) {
      await store.settingsBox.delete(key);
    } else {
      await store.settingsBox.put(key, value);
    }
  }

  String _globalKey(List<dynamic> args, int index) =>
      'hiker.var.global.${_arg(args, index)}';

  String _variableKey(String method, List<dynamic> args, int index) {
    final key = _arg(args, index);
    if (method.contains('My')) return 'hiker.var.my.$ruleTitle@$key';
    return 'hiker.var.global.$key';
  }

  Object? _readFile(List<dynamic> args, {required bool base64Mode}) {
    final file = File(_resolvePath(_arg(args, 0)));
    if (!file.existsSync()) return '';
    final bytes = file.readAsBytesSync();
    final content = base64Mode
        ? base64Encode(bytes)
        : utf8.decode(bytes, allowMalformed: true);
    return base64Mode
        ? content
        : (file.path.toLowerCase().endsWith('.js')
              ? HikerEsmAdapter.transform(content)
              : content);
  }

  Future<void> _writeFile(List<dynamic> args) async {
    final file = File(_resolvePath(_arg(args, 0)));
    await file.parent.create(recursive: true);
    await file.writeAsString(_arg(args, 1), flush: true);
  }

  Future<void> _writeBinaryFile(List<dynamic> args) async {
    final file = File(_resolvePath(_arg(args, 0)));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_decodeBase64(_arg(args, 1)), flush: true);
  }

  Future<void> _appendBinaryFile(List<dynamic> args) async {
    final file = File(_resolvePath(_arg(args, 0)));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      _decodeBase64(_arg(args, 1)),
      mode: FileMode.append,
      flush: true,
    );
  }

  Future<void> _writeHexFile(List<dynamic> args) async {
    final file = File(_resolvePath(_arg(args, 0)));
    final hex = _arg(args, 1).replaceAll(RegExp(r'\s+'), '');
    final bytes = <int>[];
    for (var index = 0; index + 1 < hex.length; index += 2) {
      bytes.add(int.parse(hex.substring(index, index + 2), radix: 16));
    }
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  int _copyFiles(List<dynamic> args) {
    final sourcePath = _resolvePath(_arg(args, 0));
    final targetEntity = FileSystemEntity.typeSync(sourcePath);
    var targetPath = _resolvePath(_arg(args, 1));
    if (targetEntity != FileSystemEntityType.directory &&
        targetPath.endsWith(path.separator)) {
      targetPath = path.join(targetPath, path.basename(sourcePath));
    }
    if (targetEntity == FileSystemEntityType.directory) {
      final source = Directory(sourcePath);
      var count = 0;
      for (final entity in source.listSync(recursive: true)) {
        final relative = path.relative(entity.path, from: source.path);
        if (entity is Directory) {
          Directory(
            path.join(targetPath, relative),
          ).createSync(recursive: true);
        } else {
          File(
            entity.path,
          ).copySync(path.join(targetPath, relative));
        }
        count++;
      }
      return count;
    }
    File(sourcePath).copySync(targetPath);
    return 1;
  }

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
    final target = File(path.join(store.paths.downloads.path, name));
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
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(event['title']?.toString() ?? '请选择'),
        children: [
          for (var index = 0; index < options.length; index++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, index),
              child: Text(options[index]?.toString() ?? ''),
            ),
        ],
      ),
    );
    return selected == null ? null : options[selected];
  }

  File _resolveFile(String value) => File(_resolvePath(value));

  String _resolvePath(String value) {
    if (value.startsWith('hiker://files/')) {
      return _resolveHikerFile(value.substring('hiker://files/'.length));
    }
    if (value.startsWith('file://')) {
      final candidate = File.fromUri(Uri.parse(value));
      final normalized = candidate.path.replaceAll('\\', '/');
      final androidStorage = _androidStorageRelative(normalized);
      if (androidStorage != null) {
        return _resolveHikerFile(androidStorage);
      }
      final filesIndex = normalized.indexOf('/files/');
      if (filesIndex >= 0) {
        return _resolveHikerFile(normalized.substring(filesIndex + 7));
      }
      if (!_isWithinHikerRoot(candidate.path) &&
          !_isApprovedExternalPath(candidate.path)) {
        throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
      }
      return candidate.path;
    }
    final androidStorage = _androidStorageRelative(value);
    if (androidStorage != null) {
      return _resolveHikerFile(androidStorage);
    }
    final candidate = File(
      path.isAbsolute(value)
          ? value
          : path.join(store.paths.rulePackageFor(ruleTitle).path, value),
    );
    if (!_isWithinHikerRoot(candidate.path) &&
        !_isApprovedExternalPath(candidate.path)) {
      throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
    }
    return candidate.path;
  }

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

  bool _isApprovedExternalPath(String candidate) {
    final normalized = path.normalize(path.absolute(candidate));
    for (final approved in approvedExternalPaths) {
      if (normalized == approved) return true;
      try {
        final type = FileSystemEntity.typeSync(approved);
        if (type == FileSystemEntityType.directory &&
            path.isWithin(approved, normalized)) {
          return true;
        }
      } on FileSystemException {
        // Keep exact-path approval when metadata is unavailable.
      }
    }
    return false;
  }

  Map<String, Object?> _fileInfo(String rawPath) {
    final resolved = _resolvePath(rawPath);
    final type = FileSystemEntity.typeSync(resolved, followLinks: false);
    final exists = type != FileSystemEntityType.notFound;
    final isDirectory = type == FileSystemEntityType.directory;
    final isFile = type == FileSystemEntityType.file;
    var length = 0;
    var modified = 0;
    try {
      if (isFile) {
        final file = File(resolved);
        length = file.lengthSync();
        modified = file.lastModifiedSync().millisecondsSinceEpoch;
      } else if (isDirectory) {
        modified = Directory(
          resolved,
        ).statSync().modified.millisecondsSinceEpoch;
      }
    } on FileSystemException {
      // Preserve enough metadata for the page to show a readable error.
    }
    return {
      'path': resolved,
      'rawPath': rawPath,
      'name': path.basename(resolved),
      'exists': exists,
      'directory': isDirectory,
      'file': isFile,
      'size': length,
      'modified': modified,
    };
  }

  List<Map<String, Object?>> _listFiles(String rawPath) {
    final resolved = _resolvePath(rawPath);
    final directory = Directory(resolved);
    if (!directory.existsSync()) return const [];
    final entries = directory.listSync(followLinks: false)
      ..sort((left, right) {
        final leftDirectory = left is Directory;
        final rightDirectory = right is Directory;
        if (leftDirectory != rightDirectory) return leftDirectory ? -1 : 1;
        return path
            .basename(left.path)
            .toLowerCase()
            .compareTo(
              path.basename(right.path).toLowerCase(),
            );
      });
    return [
      for (final entry in entries) _fileInfo(entry.path),
    ];
  }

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

  String _formatFileSize(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var index = 0;
    while (value >= 1024 && index + 1 < units.length) {
      value /= 1024;
      index++;
    }
    return '${index == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2)}'
        '${units[index]}';
  }

  String _renameFile(String sourcePath, String newName) {
    final source = File(_resolvePath(sourcePath));
    final normalizedName = path.basename(newName.trim());
    if (!source.existsSync() || normalizedName.isEmpty) {
      throw const FileSystemException('重命名失败');
    }
    final target = path.join(source.parent.path, normalizedName);
    File(source.path).renameSync(target);
    return _resolvePath(target);
  }

  String? _androidStorageRelative(String value) {
    const prefixes = ['/storage/emulated/0/', '/sdcard/'];
    for (final prefix in prefixes) {
      if (value == prefix.substring(0, prefix.length - 1)) return '';
      if (value.startsWith(prefix)) {
        return value.substring(prefix.length);
      }
    }
    return null;
  }

  String _resolveHikerFile(String rawRelative) {
    var relative = rawRelative;
    try {
      relative = Uri.decodeFull(relative);
    } on ArgumentError {
      // Keep the original path when legacy rules contain malformed escapes.
    }
    relative = relative.replaceAll('\\', '/');
    final segments = relative
        .split('/')
        .where((value) => value.isNotEmpty)
        .toList();
    if (segments.isEmpty) return store.paths.root.path;
    String root;
    var rest = relative;
    switch (segments.first) {
      case 'libs':
        root = store.paths.libsFor(ruleTitle).path;
        rest = segments.skip(1).join('/');
      case 'data':
        root = store.paths.dataFor(ruleTitle).path;
        rest = segments.length > 2 && segments[1] == ruleTitle
            ? segments.skip(2).join('/')
            : segments.skip(1).join('/');
      case 'data2':
        root = store.paths.data2For(ruleTitle).path;
        rest = segments.length > 2 && segments[1] == ruleTitle
            ? segments.skip(2).join('/')
            : segments.skip(1).join('/');
      case 'cache':
        root = store.paths.cache.path;
        rest = segments.skip(1).join('/');
      case 'rules':
        root = store.paths.rules.path;
        rest = segments.skip(1).join('/');
      default:
        root = store.paths.root.path;
    }
    final candidate = path.normalize(path.join(root, rest));
    if (!_isWithinHikerRoot(candidate)) {
      throw const FileSystemException('Hiker 文件路径越界');
    }
    return candidate;
  }

  bool _isWithinHikerRoot(String value) {
    final root = path.normalize(path.absolute(store.paths.root.path));
    final candidate = path.normalize(path.absolute(value));
    return candidate == root || candidate.startsWith('$root${path.separator}');
  }

  void _storeCookie(String host, String rawCookie) {
    final first = rawCookie.split(';').first.trim();
    final separator = first.indexOf('=');
    if (separator <= 0) return;
    final name = first.substring(0, separator).trim();
    final value = first.substring(separator + 1).trim();
    if (name.isEmpty) return;
    _cookies.putIfAbsent(host, () => {})[name] = value;
  }

  String _cookieHeader(String host) {
    final jar = _cookies[host];
    if (jar == null || jar.isEmpty) return '';
    return jar.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
  }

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

  Map<String, String> _stringHeaders(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  Duration _timeout(Map<String, dynamic> options) {
    final value = options['timeout'];
    final milliseconds = value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '');
    if (milliseconds == null || milliseconds <= 0) {
      return const Duration(seconds: 30);
    }
    return Duration(milliseconds: milliseconds);
  }
}

class _RawHostRequest {
  const _RawHostRequest({
    required this.token,
    required this.body,
  });

  final String token;
  final String body;
}

class _RsaPrivateKey {
  const _RsaPrivateKey({
    required this.modulus,
    required this.exponent,
    required this.privateExponent,
  });

  final BigInt modulus;
  final BigInt exponent;
  final BigInt privateExponent;
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  var offset = 0;

  ({int tag, Uint8List value}) readToken() {
    if (offset >= bytes.length) throw const FormatException('DER 数据已结束');
    final tag = bytes[offset++];
    final length = _readLength();
    if (length < 0 || offset + length > bytes.length) {
      throw const FormatException('DER 长度越界');
    }
    final value = Uint8List.fromList(
      bytes.sublist(offset, offset + length),
    );
    offset += length;
    return (tag: tag, value: value);
  }

  int _readLength() {
    if (offset >= bytes.length) throw const FormatException('DER 缺少长度');
    final first = bytes[offset++];
    if ((first & 0x80) == 0) return first;
    final count = first & 0x7F;
    if (count == 0 || count > 4) {
      throw const FormatException('DER 长度格式无效');
    }
    var length = 0;
    for (var index = 0; index < count; index++) {
      if (offset >= bytes.length) {
        throw const FormatException('DER 长度不完整');
      }
      length = (length << 8) | bytes[offset++];
    }
    return length;
  }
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
