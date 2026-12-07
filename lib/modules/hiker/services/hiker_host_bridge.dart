import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_esm_adapter.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

class HikerHostBridge {
  HikerHostBridge._({
    required this.store,
    required this.ruleTitle,
    required this.token,
    required this.server,
    required this.dio,
  });

  final HikerRuleStore store;
  final String ruleTitle;
  final String token;
  final ServerSocket server;
  final Dio dio;
  final List<String> warnings = [];
  String _lastResponseBody = '';
  static final Map<String, Map<String, String>> _cookies = {};

  int get port => server.port;

  static Future<HikerHostBridge> open(
    HikerRuleStore store,
    String ruleTitle, {
    Dio? dio,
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
    );
    server.listen(bridge._handleSocket);
    return bridge;
  }

  Future<void> close() async {
    await server.close();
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
      case 'getResCode':
      case 'getCode':
        return _lastResponseBody;
      case 'getCookie':
        final uri = Uri.tryParse(_arg(args, 0));
        return uri == null ? '' : _cookieHeader(uri.host);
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
        return _getValue(
          _variableKey(method, args, 0),
          args.length > 1 ? args[1] : '',
        );
      case 'putVar':
      case 'putVar2':
      case 'putMyVar':
        await _setValue(_variableKey(method, args, 0), _arg(args, 1));
        return null;
      case 'clearVar':
      case 'clearMyVar':
        await store.settingsBox.delete(_variableKey(method, args, 0));
        return null;
      case 'listMyVarKeys':
        final prefix = '$ruleTitle@';
        return [
              for (final key in store.settingsBox.keys)
                if (key.toString().startsWith('hiker.var.my.'))
                  key.toString().substring('hiker.var.my.'.length),
            ]
            .where((key) => key.startsWith(prefix))
            .map((key) => key.substring(prefix.length))
            .toList(growable: false);
      case 'readFile':
        return _readFile(args, base64Mode: false);
      case 'writeFile':
      case 'saveFile':
        await _writeFile(args);
        return null;
      case 'writeHexFile':
        await _writeHexFile(args);
        return null;
      case 'fileExist':
        return _resolveFile(_arg(args, 0)).existsSync();
      case 'deleteFile':
        final file = _resolveFile(_arg(args, 0));
        if (file.existsSync()) await file.delete();
        return null;
      case 'getPath':
        return _resolveFile(_arg(args, 0)).path;
      case 'copyFiles':
        return _copyFiles(args);
      case 'downloadFile':
        await _downloadFile(args);
        return null;
      case 'getPastes':
        return HikerCloudPasteService.getPastes();
      case 'parsePaste':
        return HikerCloudPasteService().parsePaste(_arg(args, 0));
      case 'sharePaste':
        return HikerCloudPasteService().sharePaste(
          _arg(args, 0),
          provider: args.length > 1 ? _arg(args, 1) : '云剪贴板2',
        );
      case 'getLastRules':
        return [
          for (final rule in store.allRules.take(_integer(args, 0, 20)))
            rule.toShareJson(),
        ];
      case 'getRuleCount':
        return store.allRules.length.toString();
      case 'getIP':
        return '127.0.0.1';
      case 'getCpuAbi':
        return Platform.isWindows ? 'x86_64' : 'arm64-v8a';
      case 'getAppVersion':
        return 883;
      case 'isLogin':
        return false;
      case 'getSearchMode':
        return 0;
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
        SmartDialog.showToast(_arg(args, 0));
        return null;
      case 'log':
        return null;
      case 'showLoading':
        SmartDialog.showLoading(msg: _arg(args, 0));
        return null;
      case 'hideLoading':
        SmartDialog.dismiss(status: SmartStatus.loading);
        return null;
      case 'confirm':
        return _confirm(args);
      case 'showSelectOptions':
        return _selectOption(args);
      case 'refreshPage':
      case 'refresh':
      case 'setPageTitle':
      case 'setPagePicUrl':
      case 'setPageParams':
      case 'registerDNS':
      case 'setLastChapterRule':
        return null;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: _arg(args, 0)));
        return null;
      case 'selectFile':
        final picked = await FilePicker.pickFile(type: FileType.any);
        return picked?.path ?? '';
      case 'isVideoOrMusic':
        final uri = Uri.tryParse(_arg(args, 0));
        final ext = path.extension(uri?.path ?? '').toLowerCase();
        return const {
          '.mp4',
          '.m3u8',
          '.flv',
          '.mkv',
          '.mp3',
          '.m4a',
          '.aac',
          '.wav',
        }.contains(ext);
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
    final url = _arg(args, 0);
    final uri = Uri.tryParse(url);
    if (uri == null) return '';
    if (uri.scheme == 'file' || uri.scheme == 'hiker') {
      return _readFile([url], base64Mode: false);
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return '';

    final rawOptions = args.length > 1 && args[1] is Map
        ? Map<String, dynamic>.from(args[1] as Map)
        : <String, dynamic>{};
    final requestMethod = method.toLowerCase().contains('post')
        ? 'POST'
        : (rawOptions['method']?.toString().toUpperCase() ?? 'GET');
    final headers = <String, String>{};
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
    final cookie = _cookieHeader(uri.host);
    if (cookie.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'cookie')) {
      headers['Cookie'] = cookie;
    }
    var body = rawOptions['body'] ?? rawOptions['data'];
    if (body is Map || body is List) {
      body = jsonEncode(body);
      headers.putIfAbsent('Content-Type', () => Headers.jsonContentType);
    }

    final response = await dio.request<List<int>>(
      url,
      data: body,
      options: Options(
        method: requestMethod,
        headers: headers,
        responseType: ResponseType.bytes,
        followRedirects: rawOptions['followRedirects'] != false,
        validateStatus: (_) => true,
      ),
    );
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
        : utf8.decode(bytes, allowMalformed: true);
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

  Future<bool?> _confirm(List<dynamic> args) async {
    final context = Get.context;
    if (context == null) return false;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_arg(args, 0).isEmpty ? '请确认' : _arg(args, 0)),
        content: Text(_arg(args, 1)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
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
      final filesIndex = normalized.indexOf('/files/');
      if (filesIndex >= 0) {
        return _resolveHikerFile(normalized.substring(filesIndex + 7));
      }
      if (!_isWithinHikerRoot(candidate.path)) {
        throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
      }
      return candidate.path;
    }
    final candidate = File(
      path.isAbsolute(value)
          ? value
          : path.join(store.paths.rulePackageFor(ruleTitle).path, value),
    );
    if (!_isWithinHikerRoot(candidate.path)) {
      throw const FileSystemException('不允许访问 Hiker 沙盒外的文件');
    }
    return candidate.path;
  }

  String _resolveHikerFile(String rawRelative) {
    final relative = rawRelative.replaceAll('\\', '/');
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
        root = store.paths.rulePackageFor(ruleTitle).path;
        rest = segments.length > 2 && segments[1] == ruleTitle
            ? segments.skip(2).join('/')
            : segments.skip(1).join('/');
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
}

class _RawHostRequest {
  const _RawHostRequest({
    required this.token,
    required this.body,
  });

  final String token;
  final String body;
}
