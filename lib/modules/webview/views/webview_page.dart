import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';
import 'package:yuanying/common/widgets/web_resource_tools.dart';
import 'package:yuanying/main.dart';
import 'package:yuanying/http/browser_ua.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart'
    show
        FullscreenOwner,
        enterAppFullscreen,
        exitAppFullscreen,
        hideSystemBar,
        showSystemBar;
import 'package:yuanying/services/media/web_media_link_utils.dart';
import 'package:yuanying/services/media/web_media_sniff_script.dart';
import 'package:yuanying/utils/adaptive_webview_layout.dart';
import 'package:yuanying/utils/cache_manager.dart';
import 'package:yuanying/utils/page_utils.dart';
import 'package:yuanying/utils/utils.dart';

@visibleForTesting
InAppWebViewSettings buildWebviewPageSettings({
  required bool fullscreen,
  required bool autoSniffMedia,
  required String userAgent,
}) {
  final contentProfile = webViewContentProfileForUserAgent(userAgent);
  return InAppWebViewSettings(
    clearCache: true,
    javaScriptEnabled: true,
    forceDark: ForceDark.AUTO,
    useHybridComposition: true,
    algorithmicDarkeningAllowed: true,
    useShouldOverrideUrlLoading: true,
    userAgent: userAgent,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
    mediaPlaybackRequiresUserGesture: false,
    allowsInlineMediaPlayback: true,
    useOnLoadResource: autoSniffMedia,
    useShouldInterceptAjaxRequest: autoSniffMedia,
    useShouldInterceptFetchRequest: autoSniffMedia,
    interceptOnlyAsyncAjaxRequests: false,
    // iOS 的系统安全区内缩由 Flutter 外层按页面类型控制，避免平台滚动视图
    // 再塞入一份 Home Indicator 空白。
    contentInsetAdjustmentBehavior:
        ScrollViewContentInsetAdjustmentBehavior.NEVER,
    horizontalScrollBarEnabled: false,
    verticalScrollBarEnabled: false,
    // 移动页面压成视口宽度并禁止横向滚动；桌面页面保留左右拖动。
    disableHorizontalScroll: contentProfile == WebViewContentProfile.mobile,
    overScrollMode: OverScrollMode.NEVER,
    supportZoom: false,
    builtInZoomControls: false,
    displayZoomControls: false,
    useWideViewPort: true,
    loadWithOverviewMode: true,
  );
}

/// iOS 非全屏时让通用 WebView 延伸到物理屏幕底部，使网页可以通栏滚动。
///
/// 其他平台继续保留底部系统安全区；全屏模式本来就不消费底部安全区。
@visibleForTesting
bool webviewExtendsUnderSystemBottom({
  required bool isIOS,
  required bool fullscreen,
}) {
  return isIOS && !fullscreen;
}

@visibleForTesting
double webviewViewportBottomInset({
  required bool isIOS,
  required bool fullscreen,
  required double systemBottom,
}) {
  if (fullscreen ||
      webviewExtendsUnderSystemBottom(isIOS: isIOS, fullscreen: fullscreen)) {
    return 0;
  }
  return systemBottom.clamp(0.0, double.infinity).toDouble();
}

Map<String, String> _normalizeWebviewHeaders(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final entry in raw.entries)
      if (entry.value != null &&
          entry.key.toString().trim().isNotEmpty &&
          entry.value.toString().trim().isNotEmpty)
        entry.key.toString().trim(): entry.value.toString().trim(),
  };
}

/// 通用 WebView 页面
class WebviewPage extends StatefulWidget {
  const WebviewPage({
    super.key,
    this.url,
    this.title,
    this.userAgent,
    this.inApp = false,
    this.off = false,
    this.autoSniffMedia = false,
    this.fullscreen = false,
    this.headers = const {},
  });

  final String? url;
  final String? title;
  final String? userAgent;
  final bool inApp; // 是否在应用内处理链接
  final bool off; // 是否关闭当前页面
  final bool autoSniffMedia;
  final bool fullscreen;
  final Map<String, String> headers;

  static String resolveInitialUrl({
    String? widgetUrl,
    Map<String, String?> parameters = const {},
    Object? arguments,
  }) {
    final direct = widgetUrl?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final query = parameters['url']?.trim() ?? '';
    if (query.isNotEmpty) return query;
    if (arguments is Map) {
      return arguments['url']?.toString().trim() ?? '';
    }
    return arguments is String ? arguments.trim() : '';
  }

  static Map<String, String> resolveInitialHeaders({
    Map<String, String> widgetHeaders = const {},
    Object? arguments,
  }) {
    return {
      ...widgetHeaders,
      if (arguments is Map) ..._normalizeWebviewHeaders(arguments['headers']),
    };
  }

  static bool resolveInitialFullscreen({
    bool widgetFullscreen = false,
    Map<String, String?> parameters = const {},
    Object? arguments,
  }) {
    return widgetFullscreen ||
        parameters['fullscreen'] == 'true' ||
        arguments is Map && arguments['fullscreen'] == true;
  }

  @override
  State<WebviewPage> createState() => _WebviewPageState();
}

class _WebviewPageState extends State<WebviewPage> with WindowListener {
  late final String _url = WebviewPage.resolveInitialUrl(
    widgetUrl: widget.url,
    parameters: Get.parameters,
    arguments: Get.arguments,
  );
  late final String? _routeTitle =
      widget.title ??
      Get.parameters['title']?.trim() ??
      (Get.arguments is Map
          ? (Get.arguments as Map)['title']?.toString().trim()
          : null);
  late final String? _routeUserAgent =
      widget.userAgent ??
      Get.parameters['userAgent']?.trim() ??
      (Get.arguments is Map
          ? (Get.arguments as Map)['userAgent']?.toString().trim()
          : null);
  late final Map<String, String> _routeHeaders =
      WebviewPage.resolveInitialHeaders(
        widgetHeaders: widget.headers,
        arguments: Get.arguments,
      );
  late final bool _initialFullscreen = WebviewPage.resolveInitialFullscreen(
    widgetFullscreen: widget.fullscreen,
    parameters: Get.parameters,
    arguments: Get.arguments,
  );
  late final String userAgent;
  final RxString title = ''.obs;
  final RxDouble progress = 1.0.obs;
  final RxBool isFullscreen = false.obs;

  InAppWebViewController? _webViewController;
  late final bool _autoSniffMedia =
      widget.autoSniffMedia ||
      Get.parameters['autoSniffMedia'] == 'true' ||
      Get.arguments is Map && (Get.arguments as Map)['autoSniffMedia'] == true;
  late final String _sniffHandlerName =
      'webSniff${identityHashCode(this).toRadixString(16)}';
  late final String _cloudSniffHandlerName =
      'webCloud${identityHashCode(this).toRadixString(16)}';
  final List<Map<String, dynamic>> _sniffedVideos = [];
  final List<Map<String, dynamic>> _cloudLinks = [];
  bool _sniffNavigated = false;
  late String _currentPageUrl = _url;
  late final InAppWebViewSettings _initialSettings;
  late final UnmodifiableListView<UserScript> _initialUserScripts;
  late final URLRequest _initialRequest;

  String get _webviewFitScript => buildAdaptiveWebViewFitScript(
    userAgent: userAgent,
    styleId: '__yuanying_webview_fit__',
  );

  static String? _headerValue(
    Map<String, String> headers,
    String name,
  ) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) {
        return entry.value;
      }
    }
    return null;
  }

  /// 进入全屏前窗口是否处于最大化，用于退出时恢复
  bool _wasMaximizedBefore = false;

  static final _prefixRegex = RegExp(
    r'^(?!(https?://))\S+://',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    userAgent =
        (_routeUserAgent?.isNotEmpty == true ? _routeUserAgent : null) ??
        _headerValue(_routeHeaders, 'user-agent') ??
        switch (Get.parameters['uaType']) {
          'pc' => BrowserUa.pc,
          'mob' => BrowserUa.mob,
          _ => BrowserUa.platform,
        };
    final userScripts = <UserScript>[
      UserScript(
        source: buildWebMediaSniffScript(_sniffHandlerName),
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
      UserScript(
        source: buildWebCloudLinkSniffScript(_cloudSniffHandlerName),
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
      UserScript(
        source: _webviewFitScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
    ];
    _initialUserScripts = UnmodifiableListView(userScripts);
    _initialSettings = buildWebviewPageSettings(
      fullscreen: _initialFullscreen,
      // 采集始终开启；是否自动跳转仍只由 autoSniffMedia 控制。
      autoSniffMedia: true,
      userAgent: userAgent,
    );
    _initialRequest = URLRequest(
      url: WebUri.uri(
        Uri.tryParse(_url) ?? Uri.parse('about:blank'),
      ),
      headers: _routeHeaders,
    );
    if (_initialFullscreen) {
      isFullscreen.value = true;
      enterAppFullscreen(FullscreenOwner.webView);
      if (Platform.isWindows) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_enterFullscreen());
        });
      } else {
        unawaited(hideSystemBar());
      }
    }
    if (Platform.isWindows) {
      windowManager.addListener(this);
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      // dispose 不能 await，尽力清理，避免窗口状态残留到下次启动
      if (isFullscreen.value) {
        _exitFullscreen();
      }
    } else if (isFullscreen.value) {
      exitAppFullscreen(FullscreenOwner.webView);
      showSystemBar();
    }
    _webViewController = null;
    super.dispose();
  }

  // WindowListener：同步系统触发的全屏状态
  @override
  void onWindowEnterFullScreen() {
    enterAppFullscreen(FullscreenOwner.webView);
    isFullscreen.value = true;
  }

  @override
  void onWindowLeaveFullScreen() {
    exitAppFullscreen(FullscreenOwner.webView);
    isFullscreen.value = false;
  }

  /// 进入 Windows 真全屏（隐藏标题栏/边框/阴影，覆盖任务栏）
  Future<void> _enterFullscreen() async {
    if (!Platform.isWindows) {
      enterAppFullscreen(FullscreenOwner.webView);
      await hideSystemBar();
      isFullscreen.value = true;
      return;
    }
    enterAppFullscreen(FullscreenOwner.webView);

    // 1. 记录进入前是否最大化
    _wasMaximizedBefore = await windowManager.isMaximized();

    // 2. 若已最大化，先恢复，让窗口状态"干净"
    if (_wasMaximizedBefore) {
      await windowManager.restore();
      await Future.delayed(const Duration(milliseconds: 240));
    }

    // 3. 进入全屏
    await windowManager.setFullScreen(true);

    // 4. 清除 Windows 残留窗口外壳（必须在 setFullScreen 之后）
    await windowManager.setAsFrameless();
    await windowManager.setResizable(false);
    await windowManager.setHasShadow(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);

    isFullscreen.value = true;
  }

  /// 退出全屏并恢复原样
  Future<void> _exitFullscreen() async {
    if (!Platform.isWindows) {
      exitAppFullscreen(FullscreenOwner.webView);
      await showSystemBar();
      isFullscreen.value = false;
      return;
    }
    exitAppFullscreen(FullscreenOwner.webView);

    // 1. 退出全屏
    await windowManager.setFullScreen(false);

    // 2. 恢复窗口外壳：setTitleBarStyle(normal) 会同时恢复标题栏与边框
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    await windowManager.setHasShadow(true);

    // 3. 恢复进入前的最大化状态
    if (_wasMaximizedBefore) {
      await windowManager.maximize();
    }

    isFullscreen.value = false;
  }

  void _toggleFullscreen() {
    if (isFullscreen.value) {
      _exitFullscreen();
    } else {
      _enterFullscreen();
    }
  }

  String? _absoluteMediaUrl(String raw) {
    var value = raw.trim();
    if (value.isEmpty ||
        value.startsWith('blob:') ||
        value.startsWith('data:') ||
        value.startsWith('javascript:')) {
      return null;
    }
    try {
      final parsed = Uri.tryParse(value);
      final wrapped = parsed?.queryParameters['url'];
      if (wrapped != null && wrapped.startsWith('http')) {
        value = Uri.decodeComponent(wrapped);
      }
      final resolved = Uri.tryParse(value);
      if (resolved == null) return null;
      final absolute = resolved.hasScheme
          ? resolved
          : Uri.tryParse(_currentPageUrl)?.resolveUri(resolved);
      final text = absolute?.toString() ?? '';
      return isWebMediaUrl(text) ? text : null;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _recordSniffedMedia(
    String rawUrl,
    Object? rawHeaders,
  ) {
    final mediaUrl = _absoluteMediaUrl(rawUrl);
    if (mediaUrl == null) return null;
    final headers = normalizeWebRequestHeaders(rawHeaders);
    if (!headers.keys.any((key) => key.toLowerCase() == 'referer')) {
      final page = Uri.tryParse(_currentPageUrl);
      if (page != null && (page.scheme == 'http' || page.scheme == 'https')) {
        headers['Referer'] = page.toString();
      }
    }
    final existingIndex = _sniffedVideos.indexWhere(
      (video) => video['url'] == mediaUrl,
    );
    if (existingIndex >= 0) {
      final existing = _sniffedVideos[existingIndex];
      if (headers.isEmpty) return existing;
      final merged = normalizeWebRequestHeaders({
        ...normalizeWebRequestHeaders(existing['headers']),
        ...headers,
      });
      final updated = <String, dynamic>{...existing, 'headers': merged};
      if (mounted) {
        setState(() => _sniffedVideos[existingIndex] = updated);
      } else {
        _sniffedVideos[existingIndex] = updated;
      }
      return updated;
    }
    final displayTitle = title.value.trim().isNotEmpty
        ? title.value.trim()
        : widget.title?.trim().isNotEmpty == true
        ? widget.title!.trim()
        : '网页播放';
    final video = <String, dynamic>{
      'url': mediaUrl,
      'title': displayTitle,
      if (headers.isNotEmpty) 'headers': headers,
    };
    if (mounted) {
      setState(() => _sniffedVideos.insert(0, video));
    } else {
      _sniffedVideos.insert(0, video);
    }
    return video;
  }

  void _recordCloudLinks(Object? rawLinks) {
    Iterable<dynamic> values;
    if (rawLinks is String) {
      try {
        final decoded = jsonDecode(rawLinks);
        values = decoded is List ? decoded : const [];
      } catch (_) {
        return;
      }
    } else if (rawLinks is List) {
      values = rawLinks;
    } else {
      return;
    }
    final existing = _cloudLinks
        .map((link) => link['url']?.toString() ?? '')
        .toSet();
    final additions = <Map<String, dynamic>>[];
    for (final value in values) {
      if (value is! Map) continue;
      final link = Map<String, dynamic>.from(value);
      final url = link['url']?.toString().trim() ?? '';
      if (url.isEmpty || !existing.add(url)) continue;
      additions.add(link);
    }
    if (additions.isEmpty) return;
    if (mounted) {
      setState(() => _cloudLinks.addAll(additions));
    } else {
      _cloudLinks.addAll(additions);
    }
  }

  Future<void> _considerSniffedMedia(
    String rawUrl,
    Object? rawHeaders,
  ) async {
    final video = _recordSniffedMedia(rawUrl, rawHeaders);
    if (video == null || !_autoSniffMedia || _sniffNavigated) return;
    _sniffNavigated = true;
    final displayTitle = title.value.trim().isNotEmpty
        ? title.value.trim()
        : widget.title?.trim().isNotEmpty == true
        ? widget.title!.trim()
        : '网页播放';
    SmartDialog.showToast('已嗅探到媒体地址，正在打开播放器');
    await playWebSniffedMedia(
      context,
      video,
      sourceName: '网页嗅探',
      fallbackTitle: displayTitle,
    );
  }

  Future<void> _showSniffedMediaSheet() async {
    if (_sniffedVideos.isEmpty) {
      SmartDialog.showToast('暂未嗅探到视频直链，请先播放或稍后重试');
      return;
    }
    final selected = await showWebSniffedMediaSheet(
      context,
      _sniffedVideos,
      onClear: () {
        if (mounted) {
          setState(_sniffedVideos.clear);
        } else {
          _sniffedVideos.clear();
        }
      },
    );
    if (selected == null || !mounted) return;
    await playWebSniffedMedia(
      context,
      selected,
      sourceName: '网页嗅探',
      fallbackTitle: '网页播放',
    );
  }

  Future<void> _showCloudLinksSheet() async {
    if (_cloudLinks.isEmpty) {
      SmartDialog.showToast('暂未检测到网盘链接，请稍后重试');
      return;
    }
    final selected = await showWebCloudLinksSheet(context, _cloudLinks);
    if (selected != null) pushWebCloudLink(selected);
  }

  Future<void> _showImmersiveMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                WebViewCompactActionTile(
                  key: const ValueKey('webview-immersive-refresh'),
                  icon: Icons.refresh_rounded,
                  label: '刷新页面',
                  onTap: () => Navigator.pop(context, 'refresh'),
                ),
                WebViewCompactActionTile(
                  key: const ValueKey('webview-immersive-copy'),
                  icon: Icons.copy_rounded,
                  label: '复制页面链接',
                  onTap: () => Navigator.pop(context, 'copy'),
                ),
                WebViewCompactActionTile(
                  key: const ValueKey('webview-immersive-browser'),
                  icon: Icons.open_in_browser_rounded,
                  label: '浏览器打开',
                  onTap: () => Navigator.pop(context, 'browser'),
                ),
                WebViewCompactActionTile(
                  key: const ValueKey('webview-immersive-fullscreen'),
                  icon: Icons.fullscreen_exit_rounded,
                  label: '退出全屏',
                  color: colors.primary,
                  onTap: () => Navigator.pop(context, 'fullscreen'),
                ),
                WebViewCompactActionTile(
                  key: const ValueKey('webview-immersive-exit'),
                  icon: Icons.exit_to_app_rounded,
                  label: '退出页面',
                  color: colors.error,
                  onTap: () => Navigator.pop(context, 'exit'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'refresh':
        await _webViewController?.reload();
      case 'copy':
        final uri = await _webViewController?.getUrl();
        if (uri != null) {
          await Clipboard.setData(ClipboardData(text: uri.toString()));
          if (mounted) {
            SmartDialog.showToast('页面链接已复制');
          }
        }
      case 'browser':
        final uri = await _webViewController?.getUrl();
        if (uri != null) {
          await PageUtils.launchURL(uri.toString());
        }
      case 'fullscreen':
        await _exitFullscreen();
      case 'exit':
        if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_url.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('网页')),
        body: const Center(child: Text('网页地址为空，无法打开')),
      );
    }
    if (Platform.isLinux) {
      return Scaffold(
        appBar: AppBar(),
        resizeToAvoidBottomInset: false,
        body: Center(
          child: TextButton(
            onPressed: () => PageUtils.launchURL(_url),
            child: const Text('unsupported'),
          ),
        ),
      );
    }

    return Obx(_buildMain);
  }

  Widget _buildMain() {
    final isWindows = Platform.isWindows;
    final systemBottom = MediaQuery.paddingOf(context).bottom;
    final webViewBottomInset = webviewViewportBottomInset(
      isIOS: Platform.isIOS,
      fullscreen: isFullscreen.value,
      systemBottom: systemBottom,
    );
    final controlsBottomInset = isFullscreen.value ? 0.0 : systemBottom;

    final scaffold = Scaffold(
      backgroundColor: isFullscreen.value ? Colors.black : null,
      appBar: isFullscreen.value
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  title.value.isNotEmpty ? title.value : (_routeTitle ?? _url),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: Obx(
                  () => progress.value < 1
                      ? LinearProgressIndicator(value: progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: [
                PopupMenuButton<String>(
                  onSelected: (item) async {
                    switch (item) {
                      case 'refresh':
                        _webViewController?.reload();
                        break;
                      case 'copy':
                        WebUri? uri = await _webViewController?.getUrl();
                        if (uri != null) {
                          Utils.copyText(uri.toString());
                        }
                        break;
                      case 'openInBrowser':
                        WebUri? uri = await _webViewController?.getUrl();
                        if (uri != null) {
                          PageUtils.launchURL(uri.toString());
                        }
                        break;
                      case 'clearCache':
                        try {
                          await InAppWebViewController.clearAllCache();
                          await _webViewController?.clearHistory();
                          SmartDialog.showToast('已清理');
                        } catch (e) {
                          SmartDialog.showToast(e.toString());
                        }
                        break;
                      case 'fullscreen':
                        _enterFullscreen();
                        break;
                      case 'goBack':
                        if (await _webViewController?.canGoBack() == true) {
                          _webViewController?.goBack();
                        } else {
                          Get.back();
                        }
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    buildWebViewPopupAction(
                      context: context,
                      value: 'refresh',
                      icon: Icons.refresh_rounded,
                      label: '刷新',
                    ),
                    buildWebViewPopupAction(
                      context: context,
                      value: 'copy',
                      icon: Icons.copy_rounded,
                      label: '复制链接',
                    ),
                    buildWebViewPopupAction(
                      context: context,
                      value: 'openInBrowser',
                      icon: Icons.open_in_browser_rounded,
                      label: '浏览器打开',
                    ),
                    buildWebViewPopupAction(
                      context: context,
                      value: 'clearCache',
                      icon: Icons.delete_sweep_outlined,
                      label: '清除缓存',
                    ),
                    if (isWindows)
                      buildWebViewPopupAction(
                        context: context,
                        value: 'fullscreen',
                        icon: Icons.fullscreen_rounded,
                        label: '全屏',
                      ),
                    buildWebViewPopupAction(
                      context: context,
                      value: 'goBack',
                      icon: Icons.arrow_back_rounded,
                      label: '返回',
                      destructive: true,
                    ),
                  ],
                ),
              ],
            ),
      body: SafeArea(
        top: !isFullscreen.value,
        bottom: false,
        left: false,
        right: false,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: webViewBottomInset),
              child: InAppWebView(
                webViewEnvironment: webViewEnvironment,
                initialSettings: _initialSettings,
                initialUserScripts: _initialUserScripts,
                initialUrlRequest: _initialRequest,
                onWebViewCreated: (InAppWebViewController controller) {
                  _webViewController = controller;
                  controller
                    ..addJavaScriptHandler(
                      handlerName: _sniffHandlerName,
                      callback: (arguments) {
                        if (arguments.length >= 3) {
                          Object? headers;
                          try {
                            headers = jsonDecode(arguments[2].toString());
                          } catch (_) {
                            headers = const <String, String>{};
                          }
                          unawaited(
                            _considerSniffedMedia(
                              arguments[1].toString(),
                              headers,
                            ),
                          );
                        }
                        return true;
                      },
                    )
                    ..addJavaScriptHandler(
                      handlerName: _cloudSniffHandlerName,
                      callback: (arguments) {
                        if (arguments.isNotEmpty) {
                          _recordCloudLinks(arguments.first);
                        }
                        return true;
                      },
                    );
                },
                onLoadStart: (_, url) {
                  _currentPageUrl = url?.toString() ?? _currentPageUrl;
                },
                onLoadStop: (controller, _) async {
                  try {
                    await controller.evaluateJavascript(
                      source: _webviewFitScript,
                    );
                  } catch (_) {
                    // The page may have navigated while the frame was loading.
                  }
                },
                onProgressChanged: (controller, progress) {
                  this.progress.value = progress / 100;
                },
                onTitleChanged: (controller, title) {
                  this.title.value = title ?? '';
                },
                onLoadResource: (_, resource) {
                  unawaited(
                    _considerSniffedMedia(resource.url.toString(), const {}),
                  );
                },
                shouldInterceptAjaxRequest: (_, request) async {
                  await _considerSniffedMedia(
                    request.url.toString(),
                    request.headers?.getHeaders(),
                  );
                  return request;
                },
                shouldInterceptFetchRequest: (_, request) async {
                  await _considerSniffedMedia(
                    request.url.toString(),
                    request.headers,
                  );
                  return request;
                },
                onReceivedHttpError: (_, request, _) {
                  unawaited(
                    _considerSniffedMedia(
                      request.url.toString(),
                      request.headers,
                    ),
                  );
                },
                onCloseWindow: (controller) => Get.back(),
                onDownloadStartRequest: Platform.isAndroid
                    ? (controller, request) {
                        showDialog(
                          context: context,
                          builder: (context) {
                            String suggestedFilename = request.suggestedFilename
                                .toString();
                            String fileSize = CacheManager.formatSize(
                              request.contentLength.toDouble(),
                            );
                            try {
                              suggestedFilename = Uri.decodeComponent(
                                suggestedFilename,
                              );
                            } catch (e) {
                              if (kDebugMode) debugPrint(e.toString());
                            }
                            return AlertDialog(
                              title: Text(
                                '下载文件: $suggestedFilename ?',
                                style: const TextStyle(fontSize: 18),
                              ),
                              content: SelectableText(request.url.toString()),
                              actions: [
                                TextButton(
                                  onPressed: Get.back,
                                  child: Text(
                                    '取消',
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.outline,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Get.back();
                                    PageUtils.launchURL(request.url.toString());
                                  },
                                  child: Text('确定 ($fileSize)'),
                                ),
                              ],
                            );
                          },
                        );
                        progress.value = 1;
                      }
                    : null,
                shouldOverrideUrlLoading: (controller, navigationAction) async {
                  await _considerSniffedMedia(
                    navigationAction.request.url?.toString() ?? '',
                    navigationAction.request.headers,
                  );
                  if (widget.inApp) {
                    return NavigationActionPolicy.ALLOW;
                  }
                  final url = navigationAction.request.url?.toString() ?? '';

                  // 检查是否为自定义 Scheme（非 http/https）
                  if (_prefixRegex.hasMatch(url)) {
                    if (mounted) {
                      SnackBar snackBar = SnackBar(
                        content: const Text('当前网页将要打开外部链接，是否打开'),
                        showCloseIcon: true,
                        persist: false,
                        action: SnackBarAction(
                          label: '打开',
                          onPressed: () => PageUtils.launchURL(url),
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(snackBar);
                    }
                    progress.value = 1;
                    return NavigationActionPolicy.CANCEL;
                  }

                  return NavigationActionPolicy.ALLOW;
                },
              ),
            ),

            // 全屏时 AppBar 隐藏，把进度条移到顶部
            if (isFullscreen.value && isWindows)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Obx(
                  () => progress.value < 1
                      ? LinearProgressIndicator(value: progress.value)
                      : const SizedBox.shrink(),
                ),
              ),

            if (_sniffedVideos.isNotEmpty ||
                _cloudLinks.isNotEmpty ||
                (isFullscreen.value && isWindows))
              Positioned(
                right: 16,
                bottom: 16 + controlsBottomInset,
                child: WebResourceFabGroup(
                  sniffedCount: _sniffedVideos.length,
                  cloudCount: _cloudLinks.length,
                  onSniffed: _showSniffedMediaSheet,
                  onCloud: _showCloudLinksSheet,
                  trailing: [
                    if (isFullscreen.value && isWindows)
                      WebResourceFabButton(
                        icon: Icons.fullscreen_exit_rounded,
                        tooltip: '退出全屏',
                        onTap: _exitFullscreen,
                      ),
                  ],
                ),
              ),
            if (isFullscreen.value && !isWindows)
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: Colors.black38,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: '页面菜单',
                    onPressed: _showImmersiveMenu,
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (!isWindows) {
      return scaffold;
    }

    return CallbackShortcuts(
      bindings: {
        // F11 切换全屏
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFullscreen,
        // Esc 仅退出全屏
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (isFullscreen.value) {
            _exitFullscreen();
          }
        },
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }
}

@visibleForTesting
PopupMenuItem<String> buildWebViewPopupAction({
  required BuildContext context,
  required String value,
  required IconData icon,
  required String label,
  bool destructive = false,
}) {
  final colors = Theme.of(context).colorScheme;
  return PopupMenuItem<String>(
    value: value,
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: WebViewActionContent(
      icon: icon,
      label: label,
      color: destructive ? colors.error : colors.onSurface,
    ),
  );
}

class WebViewActionContent extends StatelessWidget {
  const WebViewActionContent({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class WebViewCompactActionTile extends StatelessWidget {
  const WebViewCompactActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: WebViewActionContent(
              icon: icon,
              label: label,
              color: effectiveColor,
            ),
          ),
        ),
      ),
    );
  }
}
