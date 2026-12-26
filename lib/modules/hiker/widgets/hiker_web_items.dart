part of 'hiker_list_renderer.dart';

class _HikerEmbeddedWebView extends StatefulWidget {
  const _HikerEmbeddedWebView({
    required this.item,
    required this.onOpenUrl,
    required this.onPlayback,
    required this.onRule,
    this.onUrlInterceptor,
    this.onLazyRule,
    this.pageViewportHeight,
  });

  final HikerItem item;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(String payload) onPlayback;
  final Future<void> Function(String payload) onRule;
  final Future<String?> Function(HikerItem item, String url)? onUrlInterceptor;
  final Future<String> Function(String code, String pageUrl)? onLazyRule;
  final double? pageViewportHeight;

  @override
  State<_HikerEmbeddedWebView> createState() => _HikerEmbeddedWebViewState();
}

class _HikerEmbeddedWebViewState extends State<_HikerEmbeddedWebView> {
  String get _fitScript => buildAdaptiveWebViewFitScript(
    userAgent: _userAgent,
    styleId: '__yuan_ying_hiker_layout__',
  );

  bool _loaded = false;
  bool _initialLoadCompleted = false;
  bool _blankDocumentInjected = false;
  bool _sniffOpened = false;
  String _error = '';
  String _preparedSource = '';
  String _pageUrl = '';
  String _resolvedUrl = '';
  String _userAgent = '';
  late InAppWebViewInitialData? _initialDocument;
  late InAppWebViewSettings _initialSettings;
  late UnmodifiableListView<UserScript> _initialUserScripts;
  late URLRequest? _initialRequest;
  late String _bridgeSource;
  final HikerWebResourceRegistry _resourceRegistry = HikerWebResourceRegistry();
  final Map<String, Future<String>> _bridgeCookieRequests = {};
  final Map<String, String> _bridgeCookieValues = {};
  final Map<String, DateTime> _bridgeCookieTimes = {};
  InAppWebViewController? _webViewController;
  late final String _handlerName =
      'hikerBridge${identityHashCode(this).toRadixString(16)}';

  @override
  void initState() {
    super.initState();
    _pageUrl = widget.item.url;
    _userAgent = widget.item.extra.ua;
    _prepareInitialWebView();
    _resourceRegistry.record(
      url: widget.item.url,
      headers: _initialHeaders(),
      pageUrl: widget.item.url,
      method: 'GET',
    );
  }

  @override
  void didUpdateWidget(covariant _HikerEmbeddedWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (jsonEncode(widget.item.raw) == _preparedSource) return;
    _resourceRegistry.clear();
    _pageUrl = widget.item.url;
    _userAgent = widget.item.extra.ua;
    _sniffOpened = false;
    _loaded = false;
    _initialLoadCompleted = false;
    _blankDocumentInjected = false;
    _error = '';
    _prepareInitialWebView();
    _resourceRegistry.record(
      url: widget.item.url,
      headers: _initialHeaders(),
      pageUrl: widget.item.url,
    );
  }

  void _prepareInitialWebView() {
    _preparedSource = jsonEncode(widget.item.raw);
    _resolvedUrl = hikerResolveEmbeddedWebViewUrl(widget.item.url);
    _initialDocument = _initialData(widget.item.url);
    _bridgeSource = _bridgeScript();
    final contentProfile = webViewContentProfileForUserAgent(_userAgent);
    final injectedScript = widget.item.extra.js.trim();
    final blockRules = widget.item.extra.blockRules;
    final windowsContentBlocking =
        defaultTargetPlatform == TargetPlatform.windows;
    final blockers = windowsContentBlocking
        ? const <ContentBlocker>[]
        : _contentBlockers(blockRules);
    _initialUserScripts = UnmodifiableListView([
      UserScript(
        source: _fitScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
      UserScript(
        source: _bridgeSource,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      ),
      if (injectedScript.isNotEmpty)
        UserScript(
          source: injectedScript,
          injectionTime: widget.item.extra.jsLoadingInject
              ? UserScriptInjectionTime.AT_DOCUMENT_START
              : UserScriptInjectionTime.AT_DOCUMENT_END,
        ),
    ]);
    _initialSettings = InAppWebViewSettings(
      javaScriptEnabled: true,
      useHybridComposition: defaultTargetPlatform == TargetPlatform.android,
      allowUniversalAccessFromFileURLs: true,
      allowFileAccessFromFileURLs: true,
      supportZoom: false,
      horizontalScrollBarEnabled: false,
      verticalScrollBarEnabled: false,
      // 移动页面必须锁成视口宽度；网盘桌面登录页等宽页面保留左右拖动。
      disableHorizontalScroll: contentProfile == WebViewContentProfile.mobile,
      overScrollMode: OverScrollMode.NEVER,
      useWideViewPort: true,
      loadWithOverviewMode: true,
      userAgent: _userAgent.isEmpty ? null : _userAgent,
      contentBlockers: windowsContentBlocking ? null : blockers,
      mediaPlaybackRequiresUserGesture: !widget.item.extra.autoPlay,
      disableContextMenu: !widget.item.extra.imgLongClick,
      useShouldInterceptRequest: true,
      useShouldOverrideUrlLoading: true,
      useShouldInterceptAjaxRequest: true,
      useShouldInterceptFetchRequest: true,
      useOnLoadResource: true,
      interceptOnlyAsyncAjaxRequests: false,
    );
    _initialRequest = _initialDocument == null
        ? URLRequest(
            url: WebUri(_resolvedUrl),
            headers: _initialHeaders(),
          )
        : null;
  }

  @override
  void dispose() {
    _webViewController = null;
    _resourceRegistry.clear();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldSuspendWebView(context)) {
      _webViewController = null;
      _loaded = false;
      // 页面切到后台时 Windows 平台视图会被销毁；重新激活后必须允许新的
      // WebView 再次执行空白文档注入，不能沿用旧控制器已经注入的状态。
      _blankDocumentInjected = false;
    }
  }

  bool _shouldSuspendWebView(BuildContext context) {
    return hikerShouldSuspendEmbeddedWebView(
      isActive: TickerMode.valuesOf(context).enabled,
      isWindows: defaultTargetPlatform == TargetPlatform.windows,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isEmptyEmbeddedWebViewUrl(widget.item.url)) {
      return const SizedBox.shrink();
    }
    if (_resolvedUrl.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: HikerStyledText(
          widget.item.title.isEmpty ? '内嵌网页地址无效' : widget.item.title,
        ),
      );
    }
    final compact = widget.item.title.isEmpty && _initialDocument != null;
    final blockRules = widget.item.extra.blockRules;
    final windowsContentBlocking =
        defaultTargetPlatform == TargetPlatform.windows;
    final colors = Theme.of(context).colorScheme;
    final webViewHeight = hikerEmbeddedWebViewHeight(
      widget.item,
      MediaQuery.sizeOf(context),
      pageViewportHeight: widget.pageViewportHeight,
    );
    if (_shouldSuspendWebView(context)) {
      return SizedBox(
        key: hikerEmbeddedWebViewKey(widget.item),
        height: webViewHeight,
        child: ColoredBox(color: colors.surface),
      );
    }
    return KeyedSubtree(
      key: hikerEmbeddedWebViewKey(widget.item),
      child: SizedBox(
        key: const ValueKey('hiker-webview-fullscreen'),
        height: webViewHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent ||
                      event.scrollDelta.dy == 0) {
                    return;
                  }
                  final controller = _webViewController;
                  if (controller == null) return;
                  unawaited(
                    _evaluateJavascriptSafely(
                      'window.scrollBy(0, ${event.scrollDelta.dy.toStringAsFixed(2)});',
                    ),
                  );
                },
                child: InAppWebView(
                  gestureRecognizers: const {
                    Factory<EagerGestureRecognizer>(
                      EagerGestureRecognizer.new,
                    ),
                  },
                  initialUrlRequest: _initialRequest,
                  initialData: _initialDocument,
                  initialUserScripts: _initialUserScripts,
                  initialSettings: _initialSettings,
                  shouldInterceptRequest: (_, request) async {
                    final target = request.url.toString();
                    unawaited(
                      _recordResource(
                        target,
                        headers: request.headers,
                        method: request.method ?? 'GET',
                      ),
                    );
                    if (windowsContentBlocking &&
                        _shouldBlockResource(target, blockRules)) {
                      return WebResourceResponse(
                        contentType: 'text/plain',
                        contentEncoding: 'utf-8',
                        data: Uint8List(0),
                        headers: const <String, String>{},
                        statusCode: 204,
                        reasonPhrase: 'No Content',
                      );
                    }
                    return null;
                  },
                  shouldInterceptAjaxRequest: (_, request) async {
                    final target = request.url?.toString() ?? '';
                    if (target.isNotEmpty) {
                      unawaited(
                        _recordResource(
                          target,
                          headers: request.headers?.getHeaders(),
                          method: request.method ?? 'GET',
                        ),
                      );
                    }
                    return request;
                  },
                  shouldInterceptFetchRequest: (_, request) async {
                    final target = request.url?.toString() ?? '';
                    if (target.isNotEmpty) {
                      unawaited(
                        _recordResource(
                          target,
                          headers: request.headers,
                          method: request.method ?? 'GET',
                        ),
                      );
                    }
                    return request;
                  },
                  onLoadResource: (_, resource) {
                    final target = resource.url?.toString() ?? '';
                    if (target.isNotEmpty) unawaited(_recordResource(target));
                  },
                  onUpdateVisitedHistory: (_, url, _) {
                    final target = url?.toString() ?? '';
                    if (target.isNotEmpty) {
                      _pageUrl = target;
                      unawaited(_syncPageUrlToBridge());
                    }
                  },
                  onReceivedHttpError: (_, request, errorResponse) {
                    final target = request.url.toString();
                    unawaited(
                      _recordResource(
                        target,
                        headers: request.headers,
                        method: request.method ?? 'GET',
                      ),
                    );
                    debugPrint(
                      '[Hiker][webview-http-error] '
                      '${errorResponse.statusCode} $target',
                    );
                    if (mounted &&
                        request.isForMainFrame != false &&
                        (errorResponse.statusCode ?? 0) >= 400) {
                      setState(() {
                        _loaded = false;
                        _error = '网页返回 HTTP ${errorResponse.statusCode}';
                      });
                    }
                  },
                  onWebViewCreated: (controller) {
                    if (_shouldSuspendWebView(context)) return;
                    _webViewController = controller;
                    controller.addJavaScriptHandler(
                      handlerName: _handlerName,
                      callback: _handleBridge,
                    );
                    if (defaultTargetPlatform == TargetPlatform.windows &&
                        _isAboutBlankItem) {
                      WidgetsBinding.instance.addPostFrameCallback((_) async {
                        await _loadWindowsBlankDocument(controller);
                      });
                    }
                  },
                  onLoadStart: (_, url) {
                    final target = url?.toString() ?? '';
                    if (target.isEmpty) return;
                    _pageUrl = target;
                    if (mounted) {
                      setState(() {
                        _loaded = false;
                        _error = '';
                      });
                    }
                    _resourceRegistry
                      ..clear()
                      ..record(
                        url: target,
                        headers: _initialHeaders(),
                        pageUrl: target,
                      );
                  },
                  onLoadStop: (controller, _) async {
                    if (!_isCurrentWebView(controller)) return;
                    try {
                      final current =
                          (await controller.getUrl())?.toString() ?? '';
                      if (!_isCurrentWebView(controller)) return;
                      if (current.isNotEmpty) _pageUrl = current;
                      if (!_blankDocumentInjected) {
                        await _evaluateJavascriptSafely(_bridgeSource);
                      }
                      if (!_blankDocumentInjected &&
                          hikerReinjectsWebViewScriptOnLoad(widget.item)) {
                        await _evaluateJavascriptSafely(widget.item.extra.js);
                      }
                      await _collectPageResources(controller);
                      await _syncRegistryToBridge();
                      await _maybeOpenSniffedPlayback(controller);
                    } catch (_) {
                      // Windows 平台视图在 PageView 切页时可能先销毁原生对象，
                      // 晚到的加载回调不应反向污染控制台。
                    }
                    if (!mounted || !_isCurrentWebView(controller)) return;
                    _initialLoadCompleted = true;
                    setState(() {
                      _loaded = true;
                    });
                  },
                  onReceivedError: (_, request, error) {
                    if (!mounted || request.isForMainFrame != true) return;
                    setState(() {
                      _loaded = false;
                      _error = error.description;
                    });
                  },
                  onConsoleMessage: (_, message) {
                    debugPrint(
                      '[Hiker][webview-console] ${message.message}',
                    );
                  },
                  shouldOverrideUrlLoading: (_, action) async {
                    final value = action.request.url?.toString() ?? '';
                    if (value.isNotEmpty) {
                      unawaited(
                        _recordResource(
                          value,
                          headers: action.request.headers,
                          method: action.request.method ?? 'GET',
                        ),
                      );
                    }
                    // Hiker 的 urlInterceptor 处理页面内点击/后续跳转，不拦截
                    // WebView 自己发起的首屏加载；否则 x5 首屏规则会先被
                    // 转成 hiker://page/ysfx，形成空白或循环。
                    if (_initialLoadCompleted &&
                        widget.item.extra.urlInterceptor.trim().isNotEmpty &&
                        widget.onUrlInterceptor != null) {
                      final target = await widget.onUrlInterceptor!(
                        widget.item,
                        value,
                      );
                      if (target != null) {
                        final trimmed = target.trim();
                        final isJsSource =
                            trimmed.startsWith('(') ||
                            trimmed.startsWith('function') ||
                            trimmed.startsWith('async ');
                        if (isJsSource) {
                          await _evaluateJavascriptSafely(trimmed);
                        } else if (trimmed.isNotEmpty &&
                            trimmed != 'false' &&
                            trimmed != 'hiker://empty') {
                          await widget.onOpenUrl(trimmed);
                        }
                        return NavigationActionPolicy.CANCEL;
                      }
                    }
                    final uri = Uri.tryParse(value);
                    final scheme = uri?.scheme.toLowerCase() ?? '';
                    if (scheme == 'web') {
                      final target = value.substring(
                        value.indexOf('://') + 3,
                      );
                      await widget.onOpenUrl(target);
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (const {
                      'hiker',
                      'video',
                      'x5play',
                      'toast',
                      'x5webview',
                    }.contains(scheme)) {
                      await widget.onOpenUrl(value);
                      return NavigationActionPolicy.CANCEL;
                    }
                    return NavigationActionPolicy.ALLOW;
                  },
                ),
              ),
            ),
            if (_loaded)
              const Positioned(
                top: 0,
                left: 0,
                child: IgnorePointer(
                  child: SizedBox(
                    key: ValueKey('hiker-webview-loaded'),
                    width: 0,
                    height: 0,
                  ),
                ),
              ),
            if (!compact &&
                widget.item.extra.showProgress &&
                !_loaded &&
                _error.isEmpty)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (!compact && _error.isNotEmpty)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ColoredBox(
                  color: colors.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      '网页加载失败：$_error',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _isCurrentWebView(InAppWebViewController controller) {
    return mounted &&
        identical(_webViewController, controller) &&
        !_shouldSuspendWebView(context);
  }

  Future<dynamic> _evaluateJavascriptSafely(String source) async {
    final controller = _webViewController;
    if (controller == null || !_isCurrentWebView(controller)) return null;
    try {
      return await controller.evaluateJavascript(source: source);
    } catch (_) {
      return null;
    }
  }

  bool get _isAboutBlankItem =>
      widget.item.url.trim().toLowerCase().startsWith('about:blank');

  /// Windows WebView2 通过 initialData/loadData 打开空白规则页时不会触发
  /// onLoadStop，依赖该回调的 x5 规则（如北觅的 3D 轮播）会一直空白。
  /// 这里在平台视图创建后显式加载空 HTML，等文档就绪再主动执行桥和规则
  /// 的 extra.js；其它平台仍走原生 onLoadStop。
  Future<void> _loadWindowsBlankDocument(
    InAppWebViewController controller,
  ) async {
    final document = _initialDocument;
    if (document == null ||
        _blankDocumentInjected ||
        !_isCurrentWebView(controller)) {
      return;
    }
    _blankDocumentInjected = true;
    try {
      await controller.loadData(
        data: document.data,
        mimeType: document.mimeType,
        encoding: document.encoding,
        baseUrl: WebUri('about:blank'),
      );
      // 等 WebView2 完成导航并建立 JS 执行上下文；通常几十毫秒内完成，
      // 固定上限避免异常页面让任务永久挂起。
      for (var attempt = 0; attempt < 10; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        if (!_isCurrentWebView(controller)) {
          _blankDocumentInjected = false;
          return;
        }
        try {
          final ready = await controller.evaluateJavascript(
            source: 'document.readyState',
          );
          if (ready == 'interactive' || ready == 'complete') break;
        } catch (_) {
          // 首次导航尚未提交时执行上下文可能暂不可用，继续短轮询。
        }
      }
      await controller.evaluateJavascript(source: _bridgeSource);
      if (hikerReinjectsWebViewScriptOnLoad(widget.item)) {
        await controller.evaluateJavascript(source: widget.item.extra.js);
      }
      if (!mounted || !_isCurrentWebView(controller)) {
        _blankDocumentInjected = false;
        return;
      }
      setState(() {
        _loaded = true;
      });
    } catch (error) {
      _blankDocumentInjected = false;
      debugPrint('[Hiker] 内嵌空白页脚本注入失败：$error');
    }
  }

  Map<String, String> _initialHeaders() {
    final headers = _headers(widget.item.raw['headers'])
      ..addAll(widget.item.extra.headers);
    final extraHeaders = widget.item.raw['extra'];
    if (extraHeaders is Map) {
      headers.addAll(_headers(extraHeaders['headers']));
    }
    if (widget.item.extra.referer.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'referer')) {
      headers['Referer'] = widget.item.extra.referer;
    }
    return HikerWebResourceRegistry.normalizeHeaders(headers);
  }

  Future<void> _recordResource(
    String url, {
    Object? headers,
    String method = 'GET',
    String? pageUrl,
  }) {
    if (url.trim().isEmpty) return Future<void>.value();
    _resourceRegistry.record(
      url: url,
      headers: _headers(headers),
      method: method,
      pageUrl: pageUrl ?? _pageUrl,
    );
    return _syncResourceToBridge(url);
  }

  Future<void> _collectPageResources(
    InAppWebViewController controller,
  ) async {
    if (!_isCurrentWebView(controller)) return;
    try {
      final raw = await controller.evaluateJavascript(
        source:
            'window.fba && window.fba.getUrls ? window.fba.getUrls() : "[]"',
      );
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! List) return;
      final fallbackHeaders = <String, String>{};
      for (final entry in _initialHeaders().entries) {
        if (const {
          'referer',
          'cookie',
          'user-agent',
        }.contains(entry.key.toLowerCase())) {
          fallbackHeaders[entry.key] = entry.value;
        }
      }
      fallbackHeaders['Referer'] = _pageUrl;
      if (_userAgent.trim().isNotEmpty) {
        fallbackHeaders['User-Agent'] = _userAgent.trim();
      }
      for (final value in decoded) {
        final url = value.toString().trim();
        if (url.isNotEmpty) {
          _resourceRegistry.record(
            url: url,
            headers: fallbackHeaders,
            pageUrl: _pageUrl,
          );
        }
      }
    } catch (_) {
      // Resource interception remains the authoritative source.
    }
  }

  Future<void> _syncRegistryToBridge() async {
    await Future.wait([
      for (final url in _resourceRegistry.urls) _syncResourceToBridge(url),
    ]);
    await _syncPageUrlToBridge();
  }

  Future<void> _syncResourceToBridge(String url) async {
    final record = _resourceRegistry.find(url);
    if (record == null) return;
    final controller = _webViewController;
    if (controller == null || !_isCurrentWebView(controller)) return;
    final payload = jsonEncode(record.toJson());
    try {
      await _evaluateJavascriptSafely(
        'window.__hikerRegisterResource && '
        'window.__hikerRegisterResource($payload)',
      );
    } catch (_) {
      // The document may be navigating while a resource event arrives.
    }
  }

  Future<void> _syncPageUrlToBridge() async {
    final controller = _webViewController;
    if (controller == null ||
        !_isCurrentWebView(controller) ||
        _pageUrl.isEmpty) {
      return;
    }
    final pageUrl = jsonEncode(_pageUrl);
    try {
      await _evaluateJavascriptSafely(
        'window.__hikerSetPageUrl && '
        'window.__hikerSetPageUrl($pageUrl)',
      );
    } catch (_) {
      // The document may be navigating while the URL changes.
    }
  }

  static Map<String, String> _headers(Object? value) {
    if (value is! Map) return {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  static List<ContentBlocker> _contentBlockers(List<dynamic> rules) {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return const <ContentBlocker>[];
    }
    return [
      for (final value in rules)
        if (value != null &&
            value.toString().trim().isNotEmpty &&
            !value.toString().trim().startsWith('!!'))
          ContentBlocker(
            trigger: ContentBlockerTrigger(
              urlFilter:
                  '.*${value.toString().split('*').map(RegExp.escape).join('.*')}.*',
              urlFilterIsCaseSensitive: false,
            ),
            action: ContentBlockerAction(
              type: ContentBlockerActionType.BLOCK,
            ),
          ),
    ];
  }

  static bool _shouldBlockResource(String url, List<dynamic> rules) {
    for (final value in rules) {
      final rule = value?.toString().trim() ?? '';
      if (rule.isEmpty || rule.startsWith('!!')) continue;
      if (_matchesWildcard(url, rule)) return true;
    }
    return false;
  }

  Future<void> _maybeOpenSniffedPlayback(
    InAppWebViewController controller,
  ) async {
    if (_sniffOpened || !widget.item.extra.floatVideo) return;
    final include = widget.item.extra.videoRules;
    final exclude = widget.item.extra.videoExcludeRules;
    const mediaPattern = r'\.(?:m3u8|mp4|flv|mkv|webm|mov)(?:$|[?#])';
    for (var attempt = 0; attempt < 12; attempt++) {
      if (_sniffOpened || !mounted) return;
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 500 : 300),
      );
      final raw = await controller.evaluateJavascript(
        source:
            'window.fba && window.fba.getUrls ? window.fba.getUrls() : "[]"',
      );
      final text = raw is String ? raw : jsonEncode(raw);
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        decoded = null;
      }
      final urls = <String>[];
      void consider(String rawUrl) {
        final url = rawUrl.trim();
        if (url.isEmpty) return;
        final isMedia =
            RegExp(mediaPattern, caseSensitive: false).hasMatch(url) ||
            include.any((rule) => _matchesWildcard(url, rule));
        if (!isMedia) return;
        if (exclude.any((rule) => _matchesWildcard(url, rule))) return;
        if (!urls.contains(url)) urls.add(url);
      }

      for (final url in _resourceRegistry.urls) {
        consider(url);
      }
      if (decoded is List) {
        for (final value in decoded) {
          consider(value.toString());
        }
      }
      if (urls.isEmpty) continue;
      _sniffOpened = true;
      final cookie = await _cookieForUrl(_pageUrl);
      await widget.onPlayback(
        jsonEncode([
          for (var index = 0; index < urls.length; index++)
            {
              'title': '嗅探线路 ${index + 1}',
              'url': urls[index],
              'headers': _resourceRegistry.headersForPlayback(
                urls[index],
                pageUrl: _pageUrl,
                cookie: cookie,
              ),
              'use': index == 0,
            },
        ]),
      );
      return;
    }
  }

  Future<String> _cookieForUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      return '';
    }
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(url),
        webViewController: _webViewController,
      );
      return cookies
          .where((cookie) => cookie.name.trim().isNotEmpty)
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
    } catch (_) {
      return '';
    }
  }

  Future<String> _bridgeCookie(String url) async {
    final target = Uri.tryParse(url);
    final current = Uri.tryParse(_pageUrl);
    if (target == null ||
        current == null ||
        target.host.isEmpty ||
        current.host.isEmpty ||
        _siteKey(target.host) != _siteKey(current.host)) {
      return 'error:cannot get cookie from another domain';
    }
    final now = DateTime.now();
    final cachedAt = _bridgeCookieTimes[url];
    if (cachedAt != null &&
        now.difference(cachedAt) < const Duration(milliseconds: 750)) {
      return _bridgeCookieValues[url] ?? '';
    }
    final pending = _bridgeCookieRequests[url];
    if (pending != null) return pending;
    if (!mounted) return _bridgeCookieValues[url] ?? '';
    late final Future<String> request;
    request = _cookieForUrl(url)
        .then((value) {
          _bridgeCookieValues[url] = value;
          _bridgeCookieTimes[url] = DateTime.now();
          return value;
        })
        .whenComplete(() {
          if (identical(_bridgeCookieRequests[url], request)) {
            _bridgeCookieRequests.remove(url);
          }
        });
    _bridgeCookieRequests[url] = request;
    return request;
  }

  static String _siteKey(String host) {
    final parts = host.toLowerCase().split('.');
    if (parts.length <= 2) return parts.join('.');
    return parts.sublist(parts.length - 2).join('.');
  }

  static bool _matchesWildcard(String value, String pattern) {
    final regex = pattern.split('*').map(RegExp.escape).join('.*');
    return regex.isNotEmpty &&
        RegExp(regex, caseSensitive: false).hasMatch(value);
  }

  Future<dynamic> _handleBridge(List<dynamic> args) async {
    final action = args.isNotEmpty ? args.first.toString() : '';
    final payload = args.length > 1 ? args[1]?.toString() ?? '' : '';
    final bridgeArgs = _bridgeArguments(args.length > 1 ? args[1] : null);
    final first = bridgeArgs.isNotEmpty ? bridgeArgs.first : null;
    switch (action) {
      case 'playVideos':
      case 'playVideo':
        await widget.onPlayback(payload);
        return true;
      case 'open':
      case 'newPage':
      case 'toDetailPage':
        await widget.onRule(payload);
        return true;
      case 'openUrl':
      case 'openThirdApp':
      case 'showPic':
        await widget.onOpenUrl(payload);
        return true;
      case 'setWebTitle':
        if (payload.isNotEmpty && mounted) {
          setState(() {});
        }
        return true;
      case 'refreshPage':
        await widget.onOpenUrl('hiker-refresh://');
        return true;
      case 'back':
        await widget.onOpenUrl('hiker-back://');
        return true;
      case 'importRule':
        await widget.onOpenUrl(payload);
        return true;
      case 'log':
        debugPrint('[Hiker][webview] $payload');
        return true;
      case 'writeFile':
        if (bridgeArgs.length >= 2) {
          return HikerWebBridgeHost.writeFile(
            first?.toString() ?? '',
            bridgeArgs[1]?.toString() ?? '',
          );
        }
        return false;
      case 'fetchAsync':
        return HikerWebBridgeHost.fetch(
          first?.toString() ?? '',
          bridgeArgs.length > 1 ? bridgeArgs[1]?.toString() ?? '' : '',
        );
      case 'parseLazyRuleAsync':
        final evaluator = widget.onLazyRule;
        if (evaluator == null) return '';
        return evaluator(
          first?.toString() ?? '',
          bridgeArgs.length > 1 ? bridgeArgs[1]?.toString() ?? '' : '',
        );
      case 'getCookie':
        return _bridgeCookie(first?.toString() ?? '');
      case 'getNetworkRecords':
        return _resourceRegistry.networkRecordsJson();
      case 'getRequestHeaders0':
        return _resourceRegistry.requestHeadersJson();
      case 'saveImage':
      case 'setAppBarColor':
        return true;
      case 'setWebUa':
        final value = first?.toString() ?? '';
        _userAgent = value;
        await _webViewController?.setSettings(
          settings: InAppWebViewSettings(
            userAgent: value.trim().isEmpty ? null : value,
          ),
        );
        await _webViewController?.reload();
        return true;
      case 'showLoading':
        SmartDialog.showLoading(msg: payload);
        return true;
      case 'hideLoading':
        SmartDialog.dismiss(status: SmartStatus.loading);
        return true;
      case 'toast':
        SmartDialog.showToast(payload);
        return true;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: payload));
        return true;
      case 'putVar':
      case 'putVar2':
        if (first == null || first.toString().isEmpty) return false;
        HikerRuntimeVariables.putGlobal(
          first.toString(),
          bridgeArgs.length > 1 ? bridgeArgs[1] : '',
        );
        return true;
      case 'clearVar':
        if (first == null || first.toString().isEmpty) return false;
        HikerRuntimeVariables.clearGlobal(first.toString());
        return true;
      case 'getVar':
        if (first == null || first.toString().isEmpty) return '';
        return HikerRuntimeVariables.getGlobal(
          first.toString(),
          bridgeArgs.length > 1 ? bridgeArgs[1] : '',
        );
      default:
        return false;
    }
  }

  static List<dynamic> _bridgeArguments(Object? value) {
    if (value is List) return value;
    if (value is String) {
      final text = value.trim();
      if (text.startsWith('[') && text.endsWith(']')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is List) return decoded;
        } on FormatException {
          // A normal string payload can legitimately look like an array.
        }
      }
    }
    return value == null ? const [] : [value];
  }

  String _bridgeScript() {
    final handler = jsonEncode(_handlerName);
    final initialVars = jsonEncode(HikerRuntimeVariables.globalSnapshot());
    const tripleDollar = r'$$$';
    return '''
(function() {
  $hikerWebBridgeCommonParserJs
  var internalVars = $initialVars;
  var pendingVarWrites = [];
  var resourceRegistry = {};
  var resourceOrder = [];
  var asyncResults = {};
  var currentPageUrl = location.href;
  function normalizeHeaders(headers) {
    var result = {};
    if (!headers || typeof headers !== 'object') return result;
    Object.keys(headers).forEach(function(name) {
      var value = headers[name];
      if (value == null) return;
      var key = String(name).replace(/[\\r\\n]/g, '').trim();
      var text = String(value).replace(/[\\x00-\\x1F\\x7F]/g, '').trim();
      if (key && text) result[key] = text;
    });
    return result;
  }
  function registerResource(record) {
    if (!record || !record.url) return;
    var url = String(record.url);
    var previous = resourceRegistry[url] || {};
    resourceRegistry[url] = {
      url: url,
      headers: Object.assign({}, previous.headers || {}, normalizeHeaders(record.headers)),
      method: String(record.method || previous.method || 'GET').toUpperCase(),
      pageUrl: String(record.pageUrl || previous.pageUrl || currentPageUrl || ''),
      detectedAt: Number(record.detectedAt || Date.now())
    };
    if (resourceOrder.indexOf(url) < 0) resourceOrder.push(url);
  }
  function findRecord(url) {
    var target = String(url || '').trim();
    if (!target) return null;
    if (resourceRegistry[target]) return resourceRegistry[target];
    var hash = target.indexOf('#');
    if (hash > 0 && resourceRegistry[target.slice(0, hash)]) {
      return resourceRegistry[target.slice(0, hash)];
    }
    return null;
  }
  function hasHeader(headers, name) {
    var target = String(name || '').toLowerCase();
    return Object.keys(headers || {}).some(function(key) {
      return key.toLowerCase() === target;
    });
  }
  function playbackHeaders(url, cookie) {
    var record = findRecord(url);
    var headers = {};
    Object.keys((record && record.headers) || {}).forEach(function(name) {
      var lower = name.toLowerCase();
      if (lower === 'accept' || lower === 'range' ||
          lower === 'upgrade-insecure-requests') return;
      headers[name] = record.headers[name];
    });
    if (cookie && !hasHeader(headers, 'cookie')) headers.Cookie = String(cookie);
    if (!hasHeader(headers, 'referer')) {
      var referer = (record && record.pageUrl) || currentPageUrl || '';
      if (referer) headers.Referer = referer;
    }
    return headers;
  }
  function headersPayload(headers) {
    var entries = Object.keys(headers || {}).map(function(name) {
      return name + '@' + String(headers[name]).replace(/;/g, '；；');
    });
    return entries.length ? '{' + entries.join('&&') + '}' : '{}';
  }
  window.__hikerRegisterResource = registerResource;
  window.__hikerSetPageUrl = function(url) {
    if (url) currentPageUrl = String(url);
  };
  function normalize(payload) {
    if (payload == null) return '';
    return typeof payload === 'string' ? payload : JSON.stringify(payload);
  }
  function call(action) {
    if (!window.flutter_inappwebview) return Promise.resolve(false);
    var args = Array.prototype.slice.call(arguments, 1);
    return window.flutter_inappwebview.callHandler($handler, action, normalize(args.length > 1 ? args : args[0]));
  }
  function synchronousRequest(url, options) {
    options = options || {};
    var xhr = new XMLHttpRequest();
    var method = String(options.method || 'GET').toUpperCase();
    xhr.open(method, String(url), false);
    try { xhr.withCredentials = true; } catch (_) {}
    var headers = options.headers || {};
    for (var name in headers) {
      try { xhr.setRequestHeader(name, String(headers[name])); } catch (_) {}
    }
    var body = options.body != null ? options.body : options.data;
    if (body != null && typeof body === 'object') {
      body = JSON.stringify(body);
      try { xhr.setRequestHeader('Content-Type', 'application/json'); } catch (_) {}
    }
    xhr.send(body == null ? null : String(body));
    if (options.withHeaders === true || options.withStatusCode === true) {
      var responseHeaders = {};
      xhr.getAllResponseHeaders().trim().split(/[\\r\\n]+/).forEach(function(line) {
        var index = line.indexOf(':');
        if (index > 0) responseHeaders[line.slice(0, index).trim()] = line.slice(index + 1).trim();
      });
      return JSON.stringify({
        body: xhr.responseText || '',
        headers: responseHeaders,
        url: xhr.responseURL || String(url),
        statusCode: xhr.status || 0
      });
    }
    return xhr.responseText || '';
  }
  var bridge = window.fba || {};
  bridge.playVideos = function(payload) { return call('playVideos', payload); };
  bridge.playVideo = function(url, title) {
    return call(
      'playVideo',
      JSON.stringify(title ? [{title: title, url: url}] : [{url: url}])
    );
  };
  bridge.startPlayVideo = bridge.playVideo;
  bridge.open = function(payload) { return call('open', payload); };
  bridge.newPage = function(title, url) {
    return call('newPage', {title: title || '', url: url || ''});
  };
  bridge.toDetailPage = function() { return call('toDetailPage', Array.prototype.slice.call(arguments)); };
  bridge.openUrl = function(url) { return call('openUrl', url); };
  bridge.setWebTitle = function(title) {
    document.title = String(title || '');
    return call('setWebTitle', title || '');
  };
  bridge.setWebUa = function(ua) { return call('setWebUa', ua || ''); };
  bridge.setAppBarColor = function(color, color2) { return call('setAppBarColor', color || '', color2 || ''); };
  bridge.showPic = function(url) { return call('showPic', url || ''); };
  bridge.importRule = function(rule) { return call('importRule', rule || ''); };
  bridge.copy = function(value) { return call('copy', value == null ? '' : String(value)); };
  bridge.blockCopy = function(value) { return String(value == null ? '' : value); };
  bridge.base64Encode = function(value) {
    try { return btoa(unescape(encodeURIComponent(String(value == null ? '' : value)))); }
    catch (_) { return ''; }
  };
  bridge.base64Decode = function(value) {
    try { return decodeURIComponent(escape(atob(String(value || '')))); }
    catch (_) { return ''; }
  };
  bridge.escapeJavaScriptString = function(value) {
    return String(value == null ? '' : value)
      .replace(/\\\\/g, '\\\\\\\\')
      .replace(/'/g, "\\\\'")
      .replace(/\\r/g, '\\\\r')
      .replace(/\\n/g, '\\\\n')
      .replace(/</g, '\\\\x3c');
  };
  bridge.md5 = function(value) { return call('md5', String(value == null ? '' : value)); };
  bridge.blockUrl = function(url, rules) {
    var value = String(url || '');
    var list = Array.isArray(rules) ? rules : String(rules || '').split(/\\n+/);
    function containsWildcard(candidate, rule) {
      var parts = String(rule || '').split('*');
      var offset = 0;
      for (var index = 0; index < parts.length; index++) {
        var part = parts[index];
        if (!part) continue;
        var found = candidate.indexOf(part, offset);
        if (found < 0) return false;
        if (index === 0 && candidate.indexOf(part) !== 0) return false;
        offset = found + part.length;
      }
      return true;
    }
    for (var i = 0; i < list.length; i++) {
      var rule = String(list[i] || '').trim();
      if (!rule || rule.indexOf('!!') === 0) continue;
      if (containsWildcard(value.toLowerCase(), rule.toLowerCase())) return true;
    }
    return false;
  };
  bridge.isVideoOrMusic = function(url) {
    var value = String(url || '').toLowerCase();
    var extensions = [
      '.m3u8', '.mp4', '.flv', '.mkv', '.webm', '.mov',
      '.mp3', '.m4a', '.aac', '.flac', '.wav', '.ogg', '.opus'
    ];
    for (var i = 0; i < extensions.length; i++) {
      var extension = extensions[i];
      var index = value.indexOf(extension);
      if (index < 0) continue;
      var tail = value.substring(index + extension.length);
      if (!tail || tail.charAt(0) === '?' || tail.charAt(0) === '#') {
        return true;
      }
    }
    return false;
  };
  bridge.fetch = synchronousRequest;
  bridge.request = synchronousRequest;
  bridge.request00 = synchronousRequest;
  function invokeAsyncCallback(callback, key, result) {
    if (typeof callback === 'function') {
      try { callback(key, result); } catch (e) { try { console.error(e); } catch (_) {} }
      return;
    }
    if (typeof callback === 'string' && callback.trim()) {
      try {
        var fn = window[callback] || eval(callback);
        if (typeof fn === 'function') fn(key, result);
      } catch (e) {
        try { console.error(e); } catch (_) {}
      }
    }
  }
  bridge.fetchAsync = function(url, options, key, callback) {
    var requestOptions = {};
    var requestUrl = String(url || '');
    try {
      requestUrl = new URL(requestUrl, currentPageUrl || location.href).toString();
    } catch (_) {}
    var resultKey = requestUrl;
    var callbackValue = null;
    if (arguments.length >= 4) {
      requestOptions = options || {};
      resultKey = String(key == null ? url || '' : key);
      callbackValue = callback;
    } else if (arguments.length === 3) {
      resultKey = String(options == null ? url || '' : options);
      callbackValue = key;
    } else {
      callbackValue = options;
    }
    return call('fetchAsync', [
      requestUrl,
      normalize(requestOptions),
      resultKey
    ]).then(function(result) {
      var text = result == null ? '' : String(result);
      asyncResults[resultKey] = text;
      invokeAsyncCallback(callbackValue, resultKey, text);
      return text;
    });
  };
  bridge.requestAsync = bridge.fetchAsync;
  function persistVar(action, key, value) {
    var write = call(action, key, value);
    pendingVarWrites.push(Promise.resolve(write).catch(function() {}));
    return write;
  }
  bridge.putVar = function(key, value) {
    if (key == null) return Promise.resolve(false);
    var name = String(key);
    var text = normalize(value);
    internalVars[name] = text;
    return persistVar('putVar', name, text);
  };
  bridge.getVar = function(key) {
    return internalVars[String(key)] == null ? '' : internalVars[String(key)];
  };
  bridge.clearVar = function(key) {
    var name = String(key);
    delete internalVars[name];
    return persistVar('clearVar', name, '');
  };
  bridge.getItem = function(key, fallback) {
    var value = internalVars[String(key)];
    return value == null ? (fallback == null ? '' : fallback) : value;
  };
  bridge.setItem = function(key, value) {
    if (key != null) internalVars[String(key)] = normalize(value);
  };
  bridge.removeItem = function(key) { delete internalVars[String(key)]; };
  bridge.listItems = function() { return JSON.stringify(Object.keys(internalVars)); };
  bridge.saveFormInputItem = function(key, value) { bridge.setItem(key, value); };
  var cookieCache = {};
  bridge.getCookie = function(url) {
    var target = String(url || currentPageUrl || location.href);
    try {
      var current = document.cookie || '';
      if (current) cookieCache[target] = current;
    } catch (_) {}
    call('getCookie', target).then(function(value) {
      if (value != null && String(value).indexOf('error:') !== 0) {
        cookieCache[target] = String(value);
      }
    });
    return cookieCache[target] || '';
  };
  bridge.refreshPage = function() {
    var pending = pendingVarWrites.splice(0);
    return Promise.all(pending).then(function() {
      return call('refreshPage');
    });
  };
  bridge.refreshX5Desc = function(value) { return call('refreshX5Desc', value || ''); };
  bridge.back = function() { return call('back'); };
  bridge.getInternalJs = function() {
    return "globalThis._getUrls=function(){try{return JSON.parse(fy_bridge_app.getUrls());}catch(e){return [];}};";
  };
  bridge.parseDomForHtml = function(html, rule) {
    try {
      return globalThis.__hikerCommonParseDomForHtml(html, rule);
    }
    catch (_) { return ''; }
  };
  bridge.parseDomForArray = function(html, rule) {
    try {
      return JSON.stringify(
        globalThis.__hikerCommonParseDomForArray(html, rule)
      );
    } catch (_) { return '[]'; }
  };
  bridge.saveImage = function(url, path) { return call('saveImage', url || '', path || ''); };
  bridge.writeFile = function(path, content) { return call('writeFile', path || '', content || ''); };
  bridge.downloadBlob = function() {
    return call('downloadBlob', Array.prototype.slice.call(arguments));
  };
  bridge.downloadBlobUpdate = function(key, value) {
    return call('downloadBlobUpdate', key || '', value || '');
  };
  bridge.parseLazyRule = function(code) {
    var source = String(code || '');
    var marker = source.indexOf('.js:');
    if (marker >= 0) source = source.slice(marker + 4);
    try {
      // @lazyRule 的主体通常是 `(function(...){...})(...)` 表达式。
      // new Function 的函数体不会自动返回最后一个表达式；海阔的 eval
      // 会返回完成值。微博 x5 页面依赖它同步拿到 #wx5=...# 数据。
      var value = new Function('input', 'return (' + source + '\\n);')(location.href);
      return value == null ? '' : String(value);
    } catch (expressionError) {
      try { return String(new Function('input', source)(location.href)); }
      catch (e) { return 'toast://' + String(e); }
    }
  };
  bridge.parseLazyRuleAsync = function(code, callback) {
    if (!${widget.onLazyRule != null}) {
      setTimeout(function() {
        var result = bridge.parseLazyRule(code);
        window.input = result;
        if (typeof callback === 'function') callback(result);
        else if (typeof callback === 'string') {
          try { eval(callback); } catch (_) {}
        }
      }, 0);
      return;
    }
    return call('parseLazyRuleAsync', [
      String(code || ''),
      String(currentPageUrl || location.href || '')
    ]).then(function(value) {
      var result = value == null ? '' : String(value);
      window.input = result;
      if (typeof callback === 'function') callback(result);
      else if (typeof callback === 'string') {
        try { eval(callback); } catch (_) {}
      }
      return result;
    }).catch(function() {
      window.input = '';
      if (typeof callback === 'function') callback('');
      else if (typeof callback === 'string') {
        try { eval(callback); } catch (_) {}
      }
      return '';
    });
  };
  bridge.parsePaste = function(value) { return String(value || ''); };
  bridge.getHeaderUrl = function(url) {
    var target = String(url || currentPageUrl || location.href);
    if (!target) return target;
    var cookie = cookieCache[currentPageUrl] || '';
    return target + ';' + headersPayload(playbackHeaders(target, cookie));
  };
  bridge.getResourceUrl = function(url) { return String(url || currentPageUrl || location.href); };
  bridge.getRequestHeaders0 = function() {
    var headers = {};
    resourceOrder.forEach(function(url) {
      var record = resourceRegistry[url];
      if (record) headers[url] = Object.assign({}, record.headers || {});
    });
    return JSON.stringify(headers);
  };
  bridge.getRequestHeaders = bridge.getRequestHeaders0;
  bridge.getUa = function() { return navigator.userAgent || ''; };
  bridge.openThirdApp = function(value) { return call('openThirdApp', value || ''); };
  bridge.findMagnetsNotify = function(value) {
    return call('findMagnetsNotify', value || '');
  };
  bridge.getRemoteEngines = function() { return '[]'; };
  bridge.getSearchEngines = function() { return '[]'; };
  bridge.clearM3u8Ad = function(url) { return String(url || ''); };
  bridge.getUrls = function() {
    var urls = resourceOrder.slice();
    try {
      performance.getEntriesByType('resource').forEach(function(entry) { urls.push(entry.name); });
    } catch (_) {}
    document.querySelectorAll('a[href],img[src],script[src],video[src],source[src]').forEach(function(node) {
      ['href','src'].forEach(function(name) {
        var value = node.getAttribute(name);
        if (value) {
          try { value = new URL(value, location.href).href; } catch (_) {}
          urls.push(value);
        }
      });
    });
    return JSON.stringify(Array.from(new Set(urls)));
  };
  bridge.log = function() {
    var text = Array.prototype.slice.call(arguments).map(function(value) { return String(value); }).join(' ');
    try { console.log(text); } catch (_) {}
    return call('log', text);
  };
  bridge.showLoading = function(message) {
    return call('showLoading', message == null ? '' : String(message));
  };
  bridge.hideLoading = function() { return call('hideLoading'); };
  bridge.toast = function(message) {
    return call('toast', message == null ? '' : String(message));
  };
  bridge.isPc = function() { return !/Android|Mobile|iPhone/i.test(navigator.userAgent || ''); };
  bridge.getNetworkRecords = function() {
    return JSON.stringify(resourceOrder.map(function(url) {
      return resourceRegistry[url];
    }).filter(Boolean));
  };
  bridge.getResultByKey = function(key) {
    var result = asyncResults[String(key)];
    delete asyncResults[String(key)];
    return result == null ? '' : String(result);
  };
  bridge.finishParse = function() {};
  bridge.setImgUrls = function() {};
  bridge.setImgHref = function() {};
  bridge.searchBySelect = function() {};
  bridge.translate = function() {};
  bridge.translateBolan = function() {};
  bridge.allowSelect = function() {};
  bridge.saveAdBlockRule = function() {};
  bridge.setAdBlock = function() {};
  bridge.storeRefererPolicy = function() {};
  bridge.storeFaviconUrl = function() {};
  bridge.registerMenuCommand = function() {};
  bridge.unregisterMenuCommand = function() {};
  ${jsonEncode(hikerWebBridgeApiNames)}.forEach(function(name) {
    if (typeof bridge[name] !== 'function') {
      bridge[name] = function() {
        return call(name, Array.prototype.slice.call(arguments));
      };
    }
  });
  window.fba = bridge;
  window.fy_bridge_app = bridge;
  var hikerUrlGlobalName = ${jsonEncode(tripleDollar)};
  var hikerModuleCache = new Map();
  function hikerFunctionSource(fn) {
    var source = Function.prototype.toString.call(fn);
    return source;
  }
  function hikerStringify(value) {
    if (value === void 0) return 'undefined';
    if (value === null) return 'null';
    if (typeof value === 'function') return hikerFunctionSource(value);
    if (Array.isArray(value)) {
      return '[' + value.map(hikerStringify).join(',') + ']';
    }
    if (typeof value === 'object') {
      return '{' + Object.keys(value).map(function(key) {
        return JSON.stringify(key) + ':' + hikerStringify(value[key]);
      }).join(',') + '}';
    }
    return JSON.stringify(value);
  }
  function hikerToString(args) {
    if (!args.length) return hikerUrlGlobalName;
    if (typeof args[0] !== 'function') return '';
    var values = Array.prototype.slice.call(args, 1).map(hikerStringify);
    return '(' + hikerFunctionSource(args[0]) + ')(' + values.join(',') + ')';
  }
  function HikerUrl(param1, param2, param3) {
    this.param = param1 || '';
    this.param1 = param1 === '' ? '' : (param1 || 'hiker://empty');
    this.param2 = param2 || '';
    this.param3 = param3;
    this.isbase64 = false;
  }
  function hikerUrlFactory(param1, param2, param3) {
    return new HikerUrl(param1, param2, param3);
  }
  hikerUrlFactory.hiker = window;
  hikerUrlFactory.exports = {};
  hikerUrlFactory.fn = {
    constructor: HikerUrl,
    b64: function(quote) {
      this.base64quote = quote || '"';
      this.isbase64 = !this.isbase64;
      return this;
    },
    rule: function() {
      return this.param1 + '@rule=' +
        (this.param2 || 'js:' + hikerToString(arguments));
    },
    lazyRule: function() {
      return this.param1 + '@lazyRule=' + this.param2 +
        '.js:' + hikerToString(arguments);
    },
    input: function() {
      return 'input://' + JSON.stringify({
        value: this.param,
        hint: this.param2,
        js: hikerToString(arguments)
      });
    },
    confirm: function() {
      return 'confirm://' + this.param + '.js:' + hikerToString(arguments);
    },
    x5Lazy: function() {
      return 'x5Rule://' + this.param + '@' + hikerToString(arguments);
    },
    webLazy: function() {
      return 'webRule://' + this.param + '@' + hikerToString(arguments);
    },
    select: function() {
      return 'select://' + JSON.stringify({
        title: this.param3,
        options: Array.isArray(this.param) ? this.param : [],
        col: this.param2 || 1,
        js: hikerToString(arguments)
      });
    }
  };
  HikerUrl.prototype = hikerUrlFactory.prototype = hikerUrlFactory.fn;
  hikerUrlFactory.toString = function() {
    return hikerToString(arguments);
  };
  hikerUrlFactory.type = function(value) {
    if (value === null || value === void 0) return String(value);
    if (Array.isArray(value)) return 'array';
    return typeof value === 'object' || typeof value === 'function'
      ? 'object'
      : typeof value;
  };
  hikerUrlFactory.stringify = hikerStringify;
  hikerUrlFactory.log = function(value) {
    bridge.log.apply(bridge, arguments);
    return value;
  };
  hikerUrlFactory.require = function(path, headers) {
    path = String(path || '');
    if (!path) return {};
    if (hikerModuleCache.has(path)) return hikerModuleCache.get(path);
    var code = '';
    if (path.indexOf('hiker://page/') === 0) {
      var payload = bridge.request(path);
      try {
        var parsed = JSON.parse(payload || '{}');
        code = String(parsed.rule || '');
      } catch (_) {
        code = String(payload || '');
      }
    } else {
      code = String(bridge.request(path, headers) || '');
    }
    if (!code.trim()) return {};
    if (code.indexOf('js:') === 0) code = code.slice(3);
    var previous = hikerUrlFactory.exports;
    hikerUrlFactory.exports = {};
    try {
      new Function(code).call(window);
      var value = hikerUrlFactory.exports;
      hikerModuleCache.set(path, value);
      return value;
    } finally {
      hikerUrlFactory.exports = previous;
    }
  };
  window[hikerUrlGlobalName] = hikerUrlFactory;
})();
''';
  }

  static double hikerEmbeddedWebViewHeight(
    HikerItem item,
    Size size, {
    double? pageViewportHeight,
  }) {
    if (item.colType == 'video' && item.desc.trim().isEmpty) {
      return size.width * 9 / 16;
    }
    final parts = item.desc
        .split('&&')
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    final pageHeight = pageViewportHeight ?? size.height;
    for (final value in parts) {
      final screen = RegExp(r'^screen(?:-(\d+(?:\.\d+)?))?$').firstMatch(value);
      if (screen != null) {
        final reduction = double.tryParse(screen.group(1) ?? '') ?? 0;
        return (pageHeight - reduction).clamp(120.0, size.height).toDouble();
      }
      if (value == 'auto') {
        return pageHeight;
      }
      if (value == 'video') return size.width * 9 / 16;
      if (value == '100%' && parts.contains('float')) return pageHeight;
      if (value == 'top' && parts.contains('float')) return 0;
      final pixels = RegExp(
        r'^(\d+(?:\.\d+)?)px$',
      ).firstMatch(value)?.group(1);
      final number = double.tryParse(pixels ?? value);
      if (number != null && number >= 0) return number;
    }
    return 240;
  }

  static InAppWebViewInitialData? _initialData(String value) {
    if (defaultTargetPlatform == TargetPlatform.windows &&
        value.trim().toLowerCase().startsWith('about:blank')) {
      // Windows WebView2 对 initialUrlRequest=about:blank 不触发加载回调，
      // 依赖 onLoadStop 注入的 x5 规则会永远停在透明空页。用真正的空
      // HTML 文档启动，保留规则随后通过 extra.js 写入整页 DOM 的行为。
      return InAppWebViewInitialData(
        data:
            '<!DOCTYPE html><html><head><meta charset="utf-8"></head>'
            '<body></body></html>',
        mimeType: 'text/html',
        encoding: 'utf-8',
      );
    }
    if (!value.startsWith('data:')) return null;
    final comma = value.indexOf(',');
    if (comma < 0) return null;
    final metadata = value.substring(5, comma).toLowerCase();
    final payload = value.substring(comma + 1);
    if (metadata.contains(';base64')) {
      try {
        return InAppWebViewInitialData(
          data: utf8.decode(base64Decode(payload)),
          mimeType: 'text/html',
          encoding: 'utf-8',
        );
      } on FormatException {
        return null;
      }
    }
    return InAppWebViewInitialData(
      data: Uri.decodeComponent(payload),
      mimeType: 'text/html',
      encoding: 'utf-8',
    );
  }
}

@visibleForTesting
String hikerResolveEmbeddedWebViewUrl(String value, {Directory? root}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null) return '';
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'about' &&
      value.trim().toLowerCase().startsWith('about:blank')) {
    // #autoCache# 等是海阔页面标志，不是 WebView2 可用的 about:blank
    // 页面片段；保留纯 about:blank，由初始空 HTML 承载规则脚本。
    return 'about:blank';
  }
  if (const {'http', 'https', 'data', 'about'}.contains(scheme)) {
    return value.trim();
  }
  var relative = '';
  if (scheme == 'file') {
    relative = _androidEmbeddedWebViewRelative(uri.path) ?? '';
    if (relative.isEmpty) return value.trim();
  } else if (scheme.isEmpty) {
    relative = _androidEmbeddedWebViewRelative(uri.path) ?? '';
    if (relative.isEmpty) return '';
  } else if (scheme == 'hiker' && uri.host == 'files') {
    relative = value.substring('hiker://files/'.length);
  } else {
    return '';
  }
  final rootPath =
      root?.path ??
      (Get.isRegistered<HikerRuleStore>()
          ? Get.find<HikerRuleStore>().paths.root.path
          : '');
  if (rootPath.isEmpty) return '';
  try {
    relative = Uri.decodeFull(relative);
  } on ArgumentError {
    // Keep the original path for malformed legacy rules.
  }
  relative = relative.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
  final candidate = path.normalize(path.join(rootPath, relative));
  if (!path.isWithin(rootPath, candidate)) return '';
  if (!File(candidate).existsSync()) return '';
  final query = uri.hasQuery ? '?${uri.query}' : '';
  final fragment = uri.hasFragment ? '#${uri.fragment}' : '';
  return '${Uri.file(candidate)}$query$fragment';
}

String? _androidEmbeddedWebViewRelative(String value) {
  const prefixes = ['/storage/emulated/0/', '/sdcard/'];
  for (final prefix in prefixes) {
    if (value.startsWith('file://')) {
      final index = value.indexOf(prefix);
      if (index >= 0) return value.substring(index + prefix.length);
    } else if (value.startsWith(prefix)) {
      return value.substring(prefix.length);
    }
  }
  return null;
}

@visibleForTesting
bool hikerEmbeddedWebViewUrlSupported(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      (const {
            'http',
            'https',
            'data',
            'about',
            'file',
          }.contains(uri.scheme.toLowerCase()) ||
          (uri.scheme.toLowerCase() == 'hiker' && uri.host == 'files'));
}

@visibleForTesting
bool hikerShouldSuspendEmbeddedWebView({
  required bool isActive,
  required bool isWindows,
}) {
  return isWindows && !isActive;
}

@visibleForTesting
bool hikerReinjectsWebViewScriptOnLoad(HikerItem item) {
  return item.extra.js.trim().isNotEmpty && item.extra.jsLoadingInject;
}

double hikerEmbeddedWebViewHeight(
  HikerItem item,
  Size size, {
  double? pageViewportHeight,
}) {
  return _HikerEmbeddedWebViewState.hikerEmbeddedWebViewHeight(
    item,
    size,
    pageViewportHeight: pageViewportHeight,
  );
}
