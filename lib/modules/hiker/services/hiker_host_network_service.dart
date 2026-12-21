part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的 HTTP、虚拟 URI 和响应转换能力。
class HikerHostNetworkService {
  HikerHostNetworkService({
    required this.dio,
    required this.store,
    required this.ruleTitle,
    required this.fileService,
    required this.stateStore,
    required this.onResponseBody,
    this.activityStore,
  });

  final Dio dio;
  final HikerRuleStore store;
  final String ruleTitle;
  final HikerHostFileService fileService;
  final HikerHostStateStore stateStore;
  final void Function(String body) onResponseBody;
  final HikerContentActivityStore? activityStore;

  static final Dio _tlsCompatibilityDio = Dio()
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..idleTimeout = const Duration(seconds: 15)
        ..autoUncompress = true
        ..badCertificateCallback = (cert, host, port) => true,
    );

  Future<Object?> handle(String method, List<dynamic> args) async {
    final migrated = HikerHostStringCodec.migrateLegacyUrl(_arg(args, 0));
    if (migrated.startsWith('hiker://home')) {
      final raw = migrated.split('#').first;
      final separator = raw.indexOf('@');
      if (separator >= 0 && separator + 1 < raw.length) {
        final encoded = raw.substring(separator + 1);
        final title = HikerHostStringCodec.decodeHomeTitle(encoded);
        final rule = store.rule(title);
        return rule == null ? 'null' : jsonEncode(rule.toShareJson());
      }
      return jsonEncode([
        for (final rule in store.allRules) rule.toShareJson(),
      ]);
    }
    if (migrated.split('#').first == 'hiker://bookmark') {
      return '{}';
    }
    if (migrated.startsWith('hiker://collection')) {
      final uri = Uri.tryParse(migrated);
      return jsonEncode(
        activityStore?.hikerCollectionJson(
              ruleTitle: uri?.queryParameters['rule']?.trim(),
              group: uri?.queryParameters['group']?.trim(),
            ) ??
            const <Map<String, dynamic>>[],
      );
    }
    if (migrated.startsWith('hiker://history')) {
      final uri = Uri.tryParse(migrated);
      return jsonEncode(
        activityStore?.hikerHistoryJson(
              ruleTitle: uri?.queryParameters['rule']?.trim(),
              group: uri?.queryParameters['group']?.trim(),
            ) ??
            const <Map<String, dynamic>>[],
      );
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
      return fileService.read(rawPath: url, base64Mode: false);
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
      headers['User-Agent'] = method.toLowerCase().contains('pc')
          ? HikerScriptBuilder.pcUa
          : HikerScriptBuilder.mobileUa;
    }
    final cookie = stateStore.cookieHeader(uri.host);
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
    final timeout = HikerHostNetworkCodec.timeout(rawOptions);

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
    var retryCount = 0;
    while (true) {
      try {
        try {
          response = await dio.request<List<int>>(
            url,
            data: body,
            options: requestOptions,
          );
        } on DioException catch (error) {
          if (!HikerHostNetworkCodec.isTlsHandshakeFailure(error)) rethrow;
          try {
            response = await HttpClientFactory.http11Dio.request<List<int>>(
              url,
              data: body,
              options: requestOptions,
            );
          } on DioException catch (retryError) {
            if (!HikerHostNetworkCodec.isTlsHandshakeFailure(retryError)) {
              rethrow;
            }
            response = await _tlsCompatibilityDio.request<List<int>>(
              url,
              data: body,
              options: requestOptions,
            );
          }
        }
        break;
      } on DioException catch (error) {
        final idempotent = requestMethod == 'GET' || requestMethod == 'HEAD';
        if (!idempotent ||
            retryCount >= 1 ||
            !HikerHostNetworkCodec.isRetryableConnectionClose(error)) {
          rethrow;
        }
        retryCount++;
        await Future<void>.delayed(Duration(milliseconds: 80 * retryCount));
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
        : HikerHostNetworkCodec.decodeResponse(
            bytes,
            response.headers.value(Headers.contentTypeHeader),
          );
    if (!binary && !toHex && uri.path.toLowerCase().endsWith('.js')) {
      content = HikerEsmAdapter.transform(content);
    }
    onResponseBody(binary ? '' : content);
    final responseHeaders = <String, String>{};
    response.headers.forEach((key, values) {
      if (values.isNotEmpty) {
        responseHeaders[key] = values.join(', ');
        if (key.toLowerCase() == 'set-cookie') {
          for (final value in values) {
            stateStore.storeCookie(uri.host, value);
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

  String _arg(List<dynamic> args, int index) =>
      index < args.length ? args[index]?.toString() ?? '' : '';
}
