// lib/modules/web_tab/views/web_tab_page.dart
import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/http/browser_ua.dart';
import 'package:yuanying/main.dart' show webViewEnvironment;
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/modules/web_tab/models/ds_env.dart';
import 'package:yuanying/modules/web_tab/models/webhome_runtime_entry.dart';
import 'package:yuanying/modules/web_tab/models/webhome_site.dart';
import 'package:yuanying/modules/web_tab/services/ds_bridge_service.dart';
import 'package:yuanying/modules/web_tab/services/ds_handlers.dart';
import 'package:yuanying/modules/web_tab/services/webhome_runtime_service.dart';
import 'package:yuanying/services/media/web_media_link_utils.dart';
import 'package:yuanying/modules/web_tab/widgets/web_tab_link_card.dart';
import 'package:yuanying/modules/web_tab/widgets/web_source_switch_dialog.dart';
import 'package:yuanying/modules/web_tab/widgets/web_tab_topbar.dart';
import 'package:yuanying/modules/manual_source/widgets/webhome_source_dialog.dart';
import 'package:yuanying/plugin/pl_player/utils/fullscreen.dart'
    show
        FullscreenOwner,
        enterAppFullscreen,
        exitAppFullscreen,
        hideSystemBar,
        showSystemBar;
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/storage_manager.dart';

class WebTabPage extends StatefulWidget {
  const WebTabPage({super.key});
  @override
  State<WebTabPage> createState() => _WebTabPageState();
}

class _WebTabPageState extends State<WebTabPage>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  static const String _currentIdKey = SettingBoxKey.webTabCurrentId;

  String? _currentId;
  InAppWebViewController? _web;
  DsHandlers? _handlers;

  final _isFullscreen = false.obs;

  /// 网盘链接列表
  final _cloudLinks = <Map<String, dynamic>>[].obs;

  /// 嗅探到的媒体资源列表（多视频，去重）
  final _sniffedVideos = <Map<String, dynamic>>[].obs;
  final _mediaSnifferEnabled = true.obs;
  final _cloudDetectorEnabled = true.obs;

  WebHomeRuntimeEntry? _entry;
  String? _entryForId;
  String? _entryError;
  int _entryRevision = 0;
  Timer? _idleInjectionTimer;
  int _navigationGeneration = 0;
  int _resolveSerial = 0;
  int _injectedGeneration = -1;
  int _idleInjectedGeneration = -1;
  WebHomeChromeMode _chromeMode = WebHomeChromeMode.normal;
  bool _isLegacyRuntime = false;

  double? _desiredWebContentBottomInset;
  double? _appliedWebContentBottomInset;
  bool _webInsetUpdateScheduled = false;

  final _pageTitle = ''.obs;
  final _pageUrl = ''.obs;
  final _progress = 0.0.obs;
  final _isLoading = false.obs;

  ManualSourceController get _mgr => Get.find<ManualSourceController>();

  // 双向同步 Worker：本地 _isFullscreen ↔ MainController.isWebFullscreen
  Worker? _localToGlobalWorker;
  Worker? _globalToLocalWorker;
  Worker? _sourceListWorker;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentId = StorageManager.getSetting<String>(_currentIdKey);

    _setupFullscreenSync();
    WebHomeStore.revision.addListener(_onWebHomeChanged);
    WebHomeStore.capabilitiesRevision.addListener(_onCapabilitiesChanged);
    _sourceListWorker = ever(_mgr.all, (_) {
      if (!mounted || _currentId == null) return;
      _scheduleEntryResolve();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await WebHomeStore.ensureOpen();
        _syncCapabilityValues();
        await _mgr.refresh();
      } catch (_) {}
      if (!mounted) return;
      _scheduleEntryResolve();
    });
  }

  // ================== 全屏状态与系统 UI 同步 ==================
  /// 建立本地 _isFullscreen 与 MainController.isWebFullscreen 的双向同步：
  ///  - 本地变化（点全屏按钮 / FAB / _setCurrent / ds.fullscreen）→ 写入全局 + 应用系统 UI
  ///  - 全局变化（switchPage 退出 / 系统返回键）→ 写回本地
  ///
  /// 幂等性由 MainController.setWebFullscreen 与本地值判断共同保证，循环会在一次 tick 内收敛。
  void _setupFullscreenSync() {
    _localToGlobalWorker = ever(_isFullscreen, (full) {
      _applySystemUI(full);
      if (Get.isRegistered<MainController>()) {
        Get.find<MainController>().setWebFullscreen(full);
      }
    });

    if (Get.isRegistered<MainController>()) {
      _globalToLocalWorker = ever(Get.find<MainController>().isWebFullscreen, (
        full,
      ) {
        if (_isFullscreen.value != full) {
          _isFullscreen.value = full;
        }
      });
    }
  }

  void _onWebHomeChanged() {
    if (!mounted || _currentId == null) return;
    _scheduleEntryResolve();
  }

  void _onCapabilitiesChanged() {
    if (!mounted) return;
    _syncCapabilityValues();
  }

  void _syncCapabilityValues() {
    final mediaEnabled = WebHomeStore.mediaSnifferEnabled;
    final cloudEnabled = WebHomeStore.cloudDetectorEnabled;
    if (_mediaSnifferEnabled.value == mediaEnabled &&
        _cloudDetectorEnabled.value == cloudEnabled) {
      return;
    }
    _mediaSnifferEnabled.value = mediaEnabled;
    _cloudDetectorEnabled.value = cloudEnabled;
    if (!mediaEnabled) _sniffedVideos.clear();
    if (!cloudEnabled) _cloudLinks.clear();
    unawaited(_emitCapabilityFlags());
  }

  Future<void> _emitCapabilityFlags() async {
    final web = _web;
    if (web == null) return;
    try {
      await web.evaluateJavascript(
        source:
            'window.__dsSetFeatures && window.__dsSetFeatures('
            '{mediaSniffer:${_mediaSnifferEnabled.value},'
            'cloudDetector:${_cloudDetectorEnabled.value}});',
      );
    } catch (e) {
      debugPrint('[WebTab] 更新系统能力状态失败: $e');
    }
  }

  /// 所有平台记录应用全屏状态；移动端同步切换系统栏。
  void _applySystemUI(bool full) {
    if (full) {
      enterAppFullscreen(FullscreenOwner.webTab);
    } else {
      exitAppFullscreen(FullscreenOwner.webTab);
    }
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    if (full) {
      hideSystemBar();
    } else {
      showSystemBar();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final web = _web;
    if (web == null) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(
        DsBridgeService.emit(web, 'dsforeground', {
          'time': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      _emitViewport();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(
        DsBridgeService.emit(web, 'dsbackground', {
          'time': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    }
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _emitViewport();
    });
  }

  void _emitViewport() {
    final web = _web;
    if (web == null || !mounted) return;
    final padding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final viewportChromeMode = _effectiveViewportChromeMode;
    final usesWideChrome =
        _isFullscreen.value || viewportChromeMode != 'normal';
    unawaited(
      DsBridgeService.emit(web, 'dsviewport', {
        'width': size.width,
        'height': size.height,
        'safeTop': usesWideChrome ? padding.top : 0,
        'safeRight': usesWideChrome ? padding.right : 0,
        'safeBottom': padding.bottom,
        'safeLeft': usesWideChrome ? padding.left : 0,
        'safeBottomMax': viewPadding.bottom,
        'gestureLeft': 0,
        'gestureRight': 0,
        'gestureBottom': padding.bottom,
        'statusBarHeight': padding.top,
        'navigationBarHeight': padding.bottom,
        'keyboardBottom': MediaQuery.viewInsetsOf(context).bottom,
        'chromeMode': viewportChromeMode,
        'systemBarsHidden': _isFullscreen.value,
      }),
    );
  }

  void _changeChrome(String mode) {
    if (!mounted) return;
    final next = WebHomeChromeMode.parse(mode);
    setState(() {
      _chromeMode = next;
    });
    _emitViewport();
  }

  void _enterFullscreen() {
    if (_isFullscreen.value) return;
    _isFullscreen.value = true;
    _scheduleViewportEmit();
  }

  void _exitFullscreen() {
    if (!_isFullscreen.value) return;
    _isFullscreen.value = false;
    _scheduleViewportEmit();
  }

  /// 全屏切换会同时改变主壳是否避让状态栏；等这一帧主壳重建完成后再
  /// 上报，网页才能拿到真实的 safeTop（刘海环境为 47dp）。
  void _scheduleViewportEmit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _emitViewport();
    });
  }

  String get _effectiveViewportChromeMode {
    if (_isFullscreen.value && _chromeMode == WebHomeChromeMode.normal) {
      return 'fullscreen';
    }
    if (_isLegacyRuntime && _chromeMode == WebHomeChromeMode.normal) {
      return 'edge';
    }
    return _chromeMode.name;
  }

  bool _isCurrentController(InAppWebViewController controller) {
    return _web?.platform.id == controller.platform.id;
  }

  void _appendWebHomeLog(
    String siteKey,
    String message, {
    String source = 'runtime',
    Map<String, dynamic>? data,
    Object? error,
  }) {
    final log = <String, dynamic>{
      'siteKey': siteKey,
      'source': source,
      'message': message,
    };
    if (data != null) log['data'] = data;
    if (error != null) log['error'] = error.toString();
    unawaited(
      WebHomeStore.appendExtensionLog(log),
    );
  }

  Future<void> _runEndCode(
    InAppWebViewController controller,
    WebHomeRuntimeEntry entry,
    int generation,
  ) async {
    if (generation != _navigationGeneration ||
        _injectedGeneration == generation) {
      return;
    }
    _injectedGeneration = generation;
    if (entry.endCode.trim().isEmpty) return;
    _appendWebHomeLog(
      entry.site.key,
      'document-end 扩展注入开始',
      data: {'length': entry.endCode.length},
    );
    debugPrint(
      '[WebHome] inject document-end generation=$generation '
      'length=${entry.endCode.length}',
    );
    try {
      final result = await controller.evaluateJavascript(source: entry.endCode);
      debugPrint(
        '[WebHome] inject document-end completed '
        'generation=$generation result=${result.runtimeType}',
      );
      _appendWebHomeLog(entry.site.key, 'document-end 扩展注入完成');
    } catch (e) {
      debugPrint('[WebTab] document-end 扩展执行失败: $e');
      _appendWebHomeLog(
        entry.site.key,
        'document-end 扩展注入失败',
        error: e,
      );
    }
  }

  void _scheduleIdleCode(
    InAppWebViewController controller,
    WebHomeRuntimeEntry entry,
    int generation,
  ) {
    _idleInjectionTimer?.cancel();
    if (!entry.hasIdle) return;
    _idleInjectionTimer = Timer(const Duration(milliseconds: 600), () async {
      if (!mounted ||
          generation != _navigationGeneration ||
          _idleInjectedGeneration == generation) {
        return;
      }
      _idleInjectedGeneration = generation;
      _appendWebHomeLog(
        entry.site.key,
        'document-idle 扩展注入开始',
        data: {'length': entry.idleCode.length},
      );
      try {
        await controller.evaluateJavascript(source: entry.idleCode);
        _appendWebHomeLog(entry.site.key, 'document-idle 扩展注入完成');
      } catch (e) {
        debugPrint('[WebTab] document-idle 扩展执行失败: $e');
        _appendWebHomeLog(
          entry.site.key,
          'document-idle 扩展注入失败',
          error: e,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WebHomeStore.revision.removeListener(_onWebHomeChanged);
    WebHomeStore.capabilitiesRevision.removeListener(_onCapabilitiesChanged);
    _idleInjectionTimer?.cancel();
    _idleInjectionTimer = null;
    exitAppFullscreen(FullscreenOwner.webTab);
    // 先释放 Worker，避免后续同步回调访问已销毁 State
    _localToGlobalWorker?.dispose();
    _globalToLocalWorker?.dispose();
    _localToGlobalWorker = null;
    _globalToLocalWorker = null;
    _sourceListWorker?.dispose();
    _sourceListWorker = null;

    // 兜底：若仍处于全屏，主动恢复系统 UI 与全局状态
    if (_isFullscreen.value) {
      _applySystemUI(false);
      if (Get.isRegistered<MainController>()) {
        Get.find<MainController>().setWebFullscreen(false);
      }
    }

    super.dispose();
  }

  void _setCurrent(String id) {
    if (_currentId == id) return;

    final oldWeb = _web;
    _web = null;
    _handlers = null;
    if (oldWeb != null) {
      try {
        oldWeb.dispose();
      } catch (_) {}
    }

    _entry = null;
    _entryForId = null;
    _entryError = null;
    _idleInjectionTimer?.cancel();
    _idleInjectionTimer = null;
    _navigationGeneration++;
    _injectedGeneration = -1;
    _idleInjectedGeneration = -1;
    _chromeMode = WebHomeChromeMode.normal;
    _isLegacyRuntime = false;
    _desiredWebContentBottomInset = null;
    _appliedWebContentBottomInset = null;
    _isFullscreen.value = false;
    _cloudLinks.clear();
    _sniffedVideos.clear();

    _pageTitle.value = '';
    _pageUrl.value = '';
    _progress.value = 0;
    _isLoading.value = false;

    setState(() {
      _currentId = id;
    });
    StorageManager.setSetting(_currentIdKey, id);

    _scheduleEntryResolve();
  }

  void _scheduleEntryResolve() {
    final id = _currentId;
    if (id == null || id.isEmpty) return;

    final cur = _mgr.all.firstWhereOrNull((e) => e.id == id);
    if (cur == null) return;
    final serial = ++_resolveSerial;
    if (_entryError != null) {
      setState(() => _entryError = null);
    }

    WebHomeRuntimeService.prepare(cur)
        .then((r) {
          if (!mounted) return;
          if (_currentId != id) return;
          if (serial != _resolveSerial) return;

          _idleInjectionTimer?.cancel();
          _idleInjectionTimer = null;
          _navigationGeneration++;
          _injectedGeneration = -1;
          _idleInjectedGeneration = -1;
          _chromeMode = r?.site.chromeMode ?? WebHomeChromeMode.normal;
          _isLegacyRuntime =
              r?.site.runtimeKind == WebTabRuntimeKind.legacyHtml ||
              r?.site.runtimeKind == WebTabRuntimeKind.legacyWebJson;
          debugPrint(
            '[WebHome] entry id=$id '
            'extensions=${r?.extensions.map((e) => '${e.spec.id}:${e.state.name}').join(',') ?? ''} '
            'start=${r?.startCode.length ?? 0} '
            'end=${r?.endCode.length ?? 0} '
            'idle=${r?.idleCode.length ?? 0}',
          );
          final extensionStates = r?.extensions
              .map((e) => '${e.spec.id}:${e.state.name}')
              .toList(growable: false);
          final runtimeData = <String, dynamic>{};
          if (extensionStates != null) {
            runtimeData['extensions'] = extensionStates;
          }
          if (r != null) {
            runtimeData['startLength'] = r.startCode.length;
            runtimeData['endLength'] = r.endCode.length;
            runtimeData['idleLength'] = r.idleCode.length;
          }
          _appendWebHomeLog(
            r?.site.key ?? cur.webHomeKey,
            r == null ? 'WebHome 源解析失败' : 'WebHome 扩展准备完成',
            source: 'prepare',
            data: runtimeData,
          );

          setState(() {
            _entry = r;
            _entryForId = id;
            _entryError = r == null ? '无法解析该 Web 源的配置或首页地址' : null;
            _entryRevision++;
          });
        })
        .catchError((e) {
          debugPrint('[WebTab] resolve entry failed: $e');
          if (!mounted) return;
          if (_currentId != id) return;
          if (serial != _resolveSerial) return;
          setState(() {
            _entry = null;
            _entryForId = id;
            _entryError = '加载 Web 源失败：$e';
            _chromeMode = WebHomeChromeMode.normal;
            _isLegacyRuntime = false;
            _entryRevision++;
            _isFullscreen.value = false;
          });
        });
  }

  // ================== 媒体/网盘检测 ==================
  bool _isMediaUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase();
    if (lower.startsWith('blob:') || lower.startsWith('data:')) return false;
    // 排除干扰
    if (lower.contains('.js') ||
        lower.contains('.css') ||
        lower.contains('.png') ||
        lower.contains('.jpg') ||
        lower.contains('.jpeg') ||
        lower.contains('.gif') ||
        lower.contains('.webp') ||
        lower.contains('.svg') ||
        lower.contains('.woff') ||
        lower.contains('.ttf')) {
      return false;
    }
    return RegExp(
          r'\.(m3u8|mp4|flv|mpd|mkv|mov|m4v|ts|webm)(\?|#|$)',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.contains('videoplayback') ||
        lower.contains('/video/') ||
        lower.contains('/stream/');
  }

  void _onSniffedVideo(
    String url,
    String title,
    Map<String, String> headers,
  ) {
    if (!_mediaSnifferEnabled.value) return;
    if (url.isEmpty) return;
    if (!_isMediaUrl(url)) return;

    // 同一 URL 可能先由 PerformanceObserver 命中，之后才由请求拦截拿到请求头。
    for (var i = 0; i < _sniffedVideos.length; i++) {
      final existing = _sniffedVideos[i];
      if (existing['url'] != url) continue;
      if (headers.isEmpty) return;

      final mergedHeaders = <String, String>{
        ...normalizeWebRequestHeaders(existing['headers']),
        ...headers,
      };
      _sniffedVideos[i] = {
        ...existing,
        'headers': normalizeWebRequestHeaders(mergedHeaders),
      };
      return;
    }

    _sniffedVideos.insert(0, {
      'url': url,
      'title': title.isNotEmpty ? title : _pageTitle.value,
      if (headers.isNotEmpty) 'headers': headers,
    });
  }

  void _onCloudLinks(List<Map<String, dynamic>> links) {
    if (!_cloudDetectorEnabled.value) return;
    if (links.isEmpty) return;
    final existing = _cloudLinks.map((e) => e['url']?.toString() ?? '').toSet();
    for (final l in links) {
      final u = l['url']?.toString() ?? '';
      if (u.isEmpty) continue;
      if (existing.contains(u)) continue;
      existing.add(u);
      _cloudLinks.add(l);
    }
  }

  // ================== 播放行为 ==================
  void _playSniffedVideo(Map<String, dynamic> video) {
    final url = video['url'] ?? '';
    if (url.isEmpty) return;
    final title = video['title']?.toString().trim().isNotEmpty == true
        ? video['title'].toString()
        : '嗅探视频';
    final headers = normalizeWebRequestHeaders(video['headers']);
    const sourceName = 'Web Tab';
    final detail = VideoDetail(
      vodId: 'web_sniff_${DateTime.now().millisecondsSinceEpoch}',
      vodName: title,
      vodPic: '',
      typeName: sourceName,
      playSources: [
        PlaySource(
          name: sourceName,
          episodes: [Episode(name: title, url: url)],
        ),
      ],
    );
    Get.toNamed(
      AppPages.detail,
      arguments: {
        'isPush': true,
        'directUrl': url,
        'directTitle': title,
        'videoDetail': detail,
        if (headers.isNotEmpty) 'headers': headers,
        'sourceName': sourceName,
        'isDirectPushMode': true,
      },
    );
  }

  /// 参考 web_sniffer_page 的弹窗样式
  void _showSniffedVideosSheet() {
    if (!_mediaSnifferEnabled.value) return;
    if (_sniffedVideos.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Obx(() {
        final videos = prioritizeSniffedMedia(_sniffedVideos);
        return AdaptiveBottomSheetSize(
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      Text(
                        '嗅探到 ${videos.length} 个直链',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                        onPressed: () {
                          _sniffedVideos.clear();
                          Navigator.pop(ctx);
                        },
                      ),
                      IconButton(
                        tooltip: '关闭',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    shrinkWrap: true,
                    itemCount: videos.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: Style.cardSpace),
                    itemBuilder: (_, i) {
                      final video = videos[i];
                      final url = video['url']?.toString() ?? '';
                      final title = video['title']?.toString().trim() ?? '';
                      final type = detectWebMediaType(url);
                      return WebTabLinkCard(
                        icon: Icons.play_circle_outline,
                        title: title.isEmpty ? '直链资源' : title,
                        url: url,
                        badge: type,
                        meta: [type == 'ts' ? 'HLS 分片' : '可推送播放'],
                        actions: [
                          WebTabLinkCardAction(
                            icon: Icons.copy_all_outlined,
                            tooltip: '复制直链',
                            onPressed: () => _copyText(url, '直链已复制'),
                          ),
                          WebTabLinkCardAction(
                            tooltip: '播放',
                            primary: true,
                            onPressed: () {
                              Navigator.pop(ctx);
                              _playSniffedVideo(video);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Future<void> _copyText(String text, String message) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    SmartDialog.showToast(message);
  }

  void _pushCloudLink(Map<String, dynamic> link) {
    final url = link['url']?.toString() ?? '';
    if (url.isEmpty) return;

    final sm = Get.find<SourceManager>();
    final pushAgent = sm.pushAgentSite;
    if (pushAgent == null) {
      SmartDialog.showToast('请先在源配置中添加 push_agent 源');
      return;
    }

    final api = pushAgent['api']?.toString() ?? '';
    final pwd = Uri.tryParse(api)?.queryParameters['pwd'] ?? 'tinydust';

    Get.toNamed(
      AppPages.detail,
      arguments: {
        'vodId': url,
        'pwd': pwd,
        'site': pushAgent,
      },
    );
  }

  void _showCloudLinksSheet() {
    if (!_cloudDetectorEnabled.value) return;
    if (_cloudLinks.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildSheet(
        context: ctx,
        title: '网盘链接 (${_cloudLinks.length})',
        child: ListView.separated(
          padding: const EdgeInsets.all(12),
          shrinkWrap: true,
          itemCount: _cloudLinks.length,
          separatorBuilder: (_, _) => const SizedBox(height: Style.cardSpace),
          itemBuilder: (_, i) {
            final link = _cloudLinks[i];
            final url = link['url']?.toString() ?? '';
            final code = link['extractCode']?.toString() ?? '';
            final title = link['title']?.toString().trim() ?? '';
            final type = _detectCloudType(url);
            return WebTabLinkCard(
              icon: Icons.cloud_outlined,
              title: title.isNotEmpty
                  ? title
                  : (type.isNotEmpty ? type : '网盘链接'),
              url: url,
              badge: type.isNotEmpty ? type : '网盘',
              meta: [
                if (code.isNotEmpty) '提取码：$code',
                '可推送到详情页',
              ],
              actions: [
                WebTabLinkCardAction(
                  icon: Icons.copy_all_outlined,
                  tooltip: '复制链接',
                  onPressed: () => _copyText(url, '网盘链接已复制'),
                ),
                if (code.isNotEmpty)
                  WebTabLinkCardAction(
                    icon: Icons.password_outlined,
                    tooltip: '复制提取码',
                    onPressed: () => _copyText(code, '提取码已复制'),
                  ),
                WebTabLinkCardAction(
                  tooltip: '推送',
                  primary: true,
                  onPressed: () {
                    Navigator.pop(ctx);
                    _pushCloudLink(link);
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _detectCloudType(String url) {
    if (url.contains('pan.quark.cn')) return '夸克网盘';
    if (url.contains('pan.baidu.com')) return '百度网盘';
    if (url.contains('pan.xunlei.com')) return '迅雷云盘';
    if (url.contains('aliyundrive.com') || url.contains('alipan.com')) {
      return '阿里云盘';
    }
    if (url.contains('115.com')) return '115 网盘';
    if (url.contains('123pan.com')) return '123 云盘';
    if (url.contains('cloud.189.cn')) return '天翼云盘';
    if (url.contains('drive.uc.cn')) return 'UC 网盘';
    return '';
  }

  // ================== 弹窗 ==================
  void _showSwitchDialog(List<ManualSourceItem> items) {
    if (items.isEmpty) return;
    showDialog(
      context: context,
      builder: (_) => WebSourceSwitchDialog(
        currentId: _currentId ?? '',
        items: items,
        onSelect: (src) => _setCurrent(src.id),
        onAddWebHomeSource: _addWebHomeSource,
        onManageExtensions: _openWebHomeExtensions,
      ),
    );
  }

  Future<void> _addWebHomeSource() async {
    final draft = await showWebHomeSourceDialog(context);
    if (draft == null || !mounted) return;
    final id = await _mgr.addWebHomeSource(
      name: draft.name,
      homePage: draft.homePage,
      key: draft.key,
      chromeMode: draft.chromeMode,
      extensions: draft.extensions,
      header: draft.header,
    );
    if (id != null && mounted) _setCurrent(id);
  }

  Future<void> _openWebHomeExtensions() async {
    await Get.toNamed(AppPages.webHomeExtensions);
  }

  Widget _buildSheet({
    required BuildContext context,
    String? title,
    Widget? trailing,
    required Widget child,
  }) {
    final cs = Theme.of(context).colorScheme;

    return AdaptiveBottomSheetSize(
      child: Material(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BottomSheetDragHandle(),
              const SizedBox(height: BottomSheetLayout.contentGap),
              if (title != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                ),
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: cs.outline.withValues(alpha: 0.15),
                ),
              ],
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }

  void _showMenu() {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: true,
      builder: (ctx) => _buildSheet(
        context: ctx,
        title: '更多',
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            _menuItem(
              icon: Icons.phone_android,
              title: '切换 UA',
              color: cs,
              onTap: () {
                Navigator.pop(ctx);
                _showUaPicker();
              },
            ),
            _menuItem(
              icon: Icons.cleaning_services_outlined,
              title: '清除缓存',
              color: cs,
              onTap: () async {
                Navigator.pop(ctx);
                await InAppWebViewController.clearAllCache();
                await _web?.clearHistory();
                SmartDialog.showToast('已清理');
              },
            ),
            _menuItem(
              icon: Icons.code,
              title: '查看页面源码',
              color: cs,
              onTap: () {
                Navigator.pop(ctx);
                _showSourceDialog();
              },
            ),
            _menuItem(
              icon: Icons.folder_open_outlined,
              title: '去手动源管理',
              color: cs,
              onTap: () {
                Navigator.pop(ctx);
                Get.toNamed(AppPages.manualSource);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuItem({
    required IconData icon,
    required String title,
    required ColorScheme color,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Icon(icon, size: 22, color: color.primary),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      onTap: onTap,
    );
  }

  void _showUaPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: true,
      builder: (ctx) => _buildSheet(
        context: ctx,
        title: '选择 UA',
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            for (final entry in {
              '默认（按平台）': BrowserUa.platform,
              'PC Chrome': BrowserUa.pc,
              '移动 Chrome': BrowserUa.mob,
              'iOS Safari': BrowserUa.mobSafari,
            }.entries)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 2,
                ),
                title: Text(entry.key, style: const TextStyle(fontSize: 14)),
                subtitle: Text(
                  entry.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _web?.setSettings(
                    settings: InAppWebViewSettings(userAgent: entry.value),
                  );
                  await _web?.reload();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSourceDialog() async {
    final c = _web;
    if (c == null) return;
    final html = await c.evaluateJavascript(
      source: 'document.documentElement.outerHTML',
    );
    final code = html?.toString() ?? '';
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: true,
      builder: (ctx) => _buildSourceCodeSheet(ctx, code),
    );
  }

  Widget _buildSourceCodeSheet(BuildContext ctx, String code) {
    final cs = Theme.of(ctx).colorScheme;
    return AdaptiveBottomSheetSize(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BottomSheetDragHandle(),
              const SizedBox(height: BottomSheetLayout.contentGap),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '页面源码',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_all_outlined, size: 20),
                      tooltip: '复制全部',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: code));
                        SmartDialog.showToast('已复制 ${code.length} 字符');
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: code.isEmpty
                        ? Center(
                            child: Text(
                              '页面内容为空',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.4),
                              ),
                            ),
                          )
                        : Scrollbar(
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              child: SelectableText(
                                code,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: Color(0xFFD4D4D4),
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: code));
                        SmartDialog.showToast('已复制');
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('复制'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================== 底栏避让 ==================
  double _getBottomAvoidHeight(BuildContext context) {
    // 全屏时只避让系统手势区，不再按业务底栏高度抬升
    if (_isFullscreen.value) {
      return MediaQuery.viewPaddingOf(context).bottom;
    }
    if (Get.isRegistered<MainController>()) {
      final mc = Get.find<MainController>();
      // Web Tab 不参与首页的滚动收起逻辑，底栏可见时始终需要完整避让。
      if (mc.useBottomNav.value && mc.bottomBarHeight.value > 0) {
        return mc.bottomBarHeight.value;
      }
    }
    return MediaQuery.viewPaddingOf(context).bottom;
  }

  void _syncWebContentBottomInset(double inset) {
    _desiredWebContentBottomInset = inset;
    if (_web == null ||
        _appliedWebContentBottomInset == inset ||
        _webInsetUpdateScheduled) {
      return;
    }

    _webInsetUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _webInsetUpdateScheduled = false;
      if (!mounted) return;
      await _applyWebContentBottomInset(_desiredWebContentBottomInset ?? 0);
    });
  }

  Future<void> _applyWebContentBottomInset(double inset) async {
    final web = _web;
    if (web == null) return;

    // WebView 始终保持全高，仅向网页内容末尾追加透明占位，
    // 让页面继续从底栏后方滚动经过。
    final value = inset.clamp(0.0, double.infinity).toStringAsFixed(2);
    try {
      await web.evaluateJavascript(
        source:
            '''
(() => {
  const id = '__yuanying_bottom_bar_scroll_inset__';
  const inset = $value;
  let spacer = document.getElementById(id);

  if (inset <= 0) {
    if (spacer) spacer.remove();
    document.documentElement.style.removeProperty('--yuanying-bottom-bar-inset');
    return;
  }

  if (!spacer) {
    spacer = document.createElement('div');
    spacer.id = id;
    spacer.setAttribute('aria-hidden', 'true');
    spacer.style.cssText = [
      'display: block !important',
      'width: 100% !important',
      'margin: 0 !important',
      'padding: 0 !important',
      'border: 0 !important',
      'background: transparent !important',
      'pointer-events: none !important',
      'flex: 0 0 auto !important',
    ].join(';');
  }

  spacer.style.setProperty('height', inset + 'px', 'important');
  const parent = document.body || document.documentElement;
  if (spacer.parentElement !== parent) parent.appendChild(spacer);
  document.documentElement.style.setProperty(
    '--yuanying-bottom-bar-inset',
    inset + 'px',
  );
})();
''',
      );
      _appliedWebContentBottomInset = inset;
    } catch (e) {
      debugPrint('[WebTab] 更新底栏安全距离失败: $e');
    }
  }

  // ================== build ==================
  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (Platform.isLinux) return _buildLinuxFallback();

    return Obx(() {
      final all = _mgr.all;
      final loading = _mgr.loading.value;

      if (loading && all.isEmpty) {
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      }

      final sources = all
          .where((e) => e.type == ManualSourceType.html && !e.disabled)
          .toList();

      if (sources.isEmpty) return _buildEmptyState();

      var cur =
          sources.firstWhereOrNull((e) => e.id == _currentId) ?? sources.first;
      if (cur.id != _currentId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _setCurrent(cur.id);
        });
      }

      return _buildContent(cur, sources);
    });
  }

  Widget _buildContent(ManualSourceItem cur, List<ManualSourceItem> all) {
    final entry = _entry;
    final entryReady = entry != null && _entryForId == cur.id;

    return KeyedSubtree(
      key: ValueKey('tab_${cur.id}'),
      child: Obx(() {
        final full = _isFullscreen.value;
        final hasCloud = _cloudDetectorEnabled.value && _cloudLinks.isNotEmpty;
        final hasSniffed =
            _mediaSnifferEnabled.value && _sniffedVideos.isNotEmpty;
        final showTopBar = shouldShowWebTabTopBar(fullscreen: full);
        final showFab = full || hasCloud || hasSniffed;

        final bottomAvoid = _getBottomAvoidHeight(context);
        final webContentBottomInset = full
            ? 0.0
            : MainBottomBarInsets.of(context);
        _syncWebContentBottomInset(webContentBottomInset);

        return Scaffold(
          backgroundColor: SettingPref.bgActive
              ? Colors.transparent
              : Theme.of(context).colorScheme.surface,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Column(
                children: [
                  if (showTopBar) _buildNormalBar(cur, all),
                  Expanded(
                    child: entryReady
                        ? _buildWebView(cur, entry)
                        : _entryForId == cur.id && _entryError != null
                        ? _buildEntryError(cur)
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
              if (showFab)
                Positioned(
                  right: 16,
                  bottom: 16 + bottomAvoid,
                  child: _buildFabGroup(
                    full: full,
                    hasCloud: hasCloud,
                    hasSniffed: hasSniffed,
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildNormalBar(ManualSourceItem cur, List<ManualSourceItem> all) {
    return WebTabTopBar(
      sourceName: cur.displayName,
      pageTitle: _pageTitle.value,
      pageUrl: _pageUrl.value,
      isLoading: _isLoading.value,
      progress: _progress.value,
      onSwitchSource: () => _showSwitchDialog(all),
      onBack: () async {
        await _handlers?.navigateBack();
      },
      onForward: () async {
        if (await _web?.canGoForward() == true) {
          await _web?.goForward();
        }
      },
      onReload: () => _web?.reload(),
      onFullscreen: _enterFullscreen,
      onMenu: _showMenu,
      wallpaperActive: SettingPref.bgActive,
    );
  }

  Widget _buildEntryError(ManualSourceItem source) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 52, color: cs.error),
            const SizedBox(height: 12),
            Text(
              _entryError ?? 'Web 源加载失败',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurface),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _scheduleEntryResolve,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Get.toNamed(AppPages.manualSource),
              icon: const Icon(Icons.settings_outlined),
              label: Text('检查 ${source.displayName}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFabGroup({
    required bool full,
    required bool hasCloud,
    required bool hasSniffed,
  }) {
    final buttons = <Widget>[];

    if (hasSniffed) {
      buttons.add(
        _fabButton(
          icon: Icons.play_circle_fill_rounded,
          tooltip: '嗅探到 ${_sniffedVideos.length} 个视频',
          onTap: _showSniffedVideosSheet,
        ),
      );
    }
    if (hasCloud) {
      buttons.add(
        _fabButton(
          icon: Icons.cloud_outlined,
          tooltip: '网盘链接（${_cloudLinks.length}）',
          onTap: _showCloudLinksSheet,
        ),
      );
    }
    if (full) {
      buttons.add(
        _fabButton(
          icon: Icons.fullscreen_exit_rounded,
          tooltip: '退出全屏',
          onTap: _exitFullscreen,
        ),
      );
    }

    if (buttons.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          buttons[i],
        ],
      ],
    );
  }

  Widget _fabButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }

  // ================== WebView（核心：补齐所有嗅探回调） ==================
  Widget _buildWebView(
    ManualSourceItem cur,
    WebHomeRuntimeEntry entry,
  ) {
    final headers = entry.site.header.map(
      (key, value) => MapEntry(key.toString(), value.toString()),
    );
    final siteUserAgent = headers.entries
        .where((e) => e.key.toLowerCase() == 'user-agent')
        .map((e) => e.value.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    return SizedBox.expand(
      child: InAppWebView(
        key: ValueKey('webview_${cur.id}_$_entryRevision'),
        webViewEnvironment: webViewEnvironment,
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          javaScriptCanOpenWindowsAutomatically: false,
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          cacheEnabled: true,
          useShouldOverrideUrlLoading: true,
          useOnLoadResource: true,
          useShouldInterceptAjaxRequest: true,
          useShouldInterceptFetchRequest: true,
          interceptOnlyAsyncAjaxRequests: false,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
          supportMultipleWindows: false,
          userAgent: siteUserAgent.isEmpty ? BrowserUa.platform : siteUserAgent,
          allowFileAccessFromFileURLs: true,
          allowUniversalAccessFromFileURLs: true,
          disableContextMenu: true,
        ),
        onWebViewCreated: (c) async {
          _web = c;
          _handlers = DsHandlers(
            c,
            isFullscreen: _isFullscreen,
            webSource: cur,
            extensionStates: entry.extensions,
            initialChromeMode: _effectiveViewportChromeMode,
            onChromeChanged: _changeChrome,
            restrictBackToOrigin:
                entry.site.runtimeKind == WebTabRuntimeKind.webHome ||
                entry.site.runtimeKind == WebTabRuntimeKind.remoteUrl,
            legacyViewportMode: _isLegacyRuntime,
          );

          _handlers!.setSniffedVideoCallback(_onSniffedVideo);
          _handlers!.setCloudLinksCallback(_onCloudLinks);

          c.addJavaScriptHandler(
            handlerName: DsBridgeService.handlerName,
            callback: (args) => _handlers!.dispatchRaw(args),
          );

          final backend = MediaProxyBackend.instance;
          try {
            await backend.start();
          } catch (e) {
            debugPrint('[WebTab] MediaProxy 启动失败: $e');
          }
          if (!mounted) return;
          final env = DsEnv.fromContext(
            context,
            gwPort: backend.port,
            gwAuth: backend.auth,
            chromeMode: _effectiveViewportChromeMode,
            systemBarsHidden: _isFullscreen.value,
            mediaSnifferEnabled: _mediaSnifferEnabled.value,
            cloudDetectorEnabled: _cloudDetectorEnabled.value,
          );
          final startCode = [
            DsBridgeService.buildSkeleton(env),
            if (entry.startCode.trim().isNotEmpty) entry.startCode,
          ].join('\n');
          await c.addUserScript(
            userScript: UserScript(
              source: startCode,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
              forMainFrameOnly: false,
            ),
          );

          await c.loadUrl(
            urlRequest: URLRequest(
              url: WebUri(entry.loadUrl),
              headers: headers,
            ),
          );
        },
        onLoadStart: (c, url) {
          debugPrint(
            '[WebHome] load start current=${_isCurrentController(c)} '
            'webId=${_web?.platform.id} controllerId=${c.platform.id} '
            'url=${url?.toString() ?? ''}',
          );
          if (!_isCurrentController(c)) return;
          _navigationGeneration++;
          _idleInjectionTimer?.cancel();
          _idleInjectionTimer = null;
          _injectedGeneration = -1;
          _idleInjectedGeneration = -1;
          _appliedWebContentBottomInset = null;
          _isLoading.value = true;
          _progress.value = 0;
          _pageUrl.value = url?.toString() ?? '';
          _emitViewport();
        },
        onLoadStop: (c, url) async {
          debugPrint(
            '[WebHome] load stop current=${_isCurrentController(c)} '
            'webId=${_web?.platform.id} controllerId=${c.platform.id} '
            'url=${url?.toString() ?? ''}',
          );
          if (!_isCurrentController(c)) return;
          final generation = _navigationGeneration;
          _isLoading.value = false;
          _progress.value = 1;
          _pageUrl.value = url?.toString() ?? '';
          final t = await c.getTitle() ?? '';
          if (!mounted || !_isCurrentController(c)) return;
          _pageTitle.value = t;

          await _runEndCode(c, entry, generation);
          _scheduleIdleCode(c, entry, generation);
          await _applyWebContentBottomInset(_desiredWebContentBottomInset ?? 0);
          await _emitCapabilityFlags();
          _emitViewport();
        },
        onProgressChanged: (c, p) {
          if (p >= 1 && _injectedGeneration != _navigationGeneration) {
            debugPrint(
              '[WebHome] progress reached 1 before document-end injection '
              'generation=$_navigationGeneration',
            );
          }
          _progress.value = p / 100;
        },
        onTitleChanged: (c, t) => _pageTitle.value = t ?? '',
        onUpdateVisitedHistory: (c, url, _) {
          if (!_isCurrentController(c)) return;
          _pageUrl.value = url?.toString() ?? '';
          unawaited(
            DsBridgeService.emit(c, 'fmurlchange', {
              'url': url?.toString() ?? '',
            }),
          );
          // SPA 站内跳转可能重建 DOM，确保尾部占位仍然存在。
          _appliedWebContentBottomInset = null;
          _syncWebContentBottomInset(_desiredWebContentBottomInset ?? 0);
        },

        // 核心：四层回调，任何一层能触发就捕获
        // 层 1：网络资源加载（Android/iOS 完整，Windows 可能不工作）
        onLoadResource: (c, resource) {
          final url = resource.url?.toString() ?? '';
          if (_isMediaUrl(url)) {
            _onSniffedVideo(url, _pageTitle.value, const {});
          }
        },
        // 层 2：XHR 拦截（跨平台，Windows 有效）
        shouldInterceptAjaxRequest: (c, request) async {
          final url = request.url?.toString() ?? '';
          if (_isMediaUrl(url)) {
            _onSniffedVideo(
              url,
              _pageTitle.value,
              normalizeWebRequestHeaders(request.headers?.getHeaders()),
            );
          }
          return request;
        },
        // 层 3：Fetch 拦截（跨平台，Windows 有效）
        shouldInterceptFetchRequest: (c, request) async {
          final url = request.url?.toString() ?? '';
          if (_isMediaUrl(url)) {
            _onSniffedVideo(
              url,
              _pageTitle.value,
              normalizeWebRequestHeaders(request.headers),
            );
          }
          return request;
        },
        // 层 4：URL 跳转拦截（兜底）
        shouldOverrideUrlLoading: (c, action) async {
          final url = action.request.url?.toString() ?? '';
          if (_isMediaUrl(url)) {
            _onSniffedVideo(
              url,
              _pageTitle.value,
              normalizeWebRequestHeaders(action.request.headers),
            );
          }
          return NavigationActionPolicy.ALLOW;
        },
        // 层 5：HTTP 错误拦截（有些 CDN 返回 404 但也可能是媒体）
        onReceivedHttpError: (c, request, response) {
          final url = request.url.toString();
          if (_isMediaUrl(url)) {
            _onSniffedVideo(
              url,
              _pageTitle.value,
              normalizeWebRequestHeaders(request.headers),
            );
          }
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(Icons.language, size: 72, color: cs.outline),
                const SizedBox(height: 16),
                Text(
                  '还没有 Web 源',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: cs.onSurface),
                ),
                const SizedBox(height: 8),
                Text(
                  '可添加在线 WebHome 源，或前往手动源管理导入本地 HTML/Web 文件',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: cs.outline),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _addWebHomeSource,
                  icon: const Icon(Icons.add_link),
                  label: const Text('添加 WebHome 源'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _openWebHomeExtensions,
                  icon: const Icon(Icons.extension_outlined),
                  label: const Text('管理 WebHome 扩展'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLinuxFallback() {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: const Text('Web')),
      body: const Center(
        child: Text('Linux 不支持内嵌 WebView，请使用其他平台'),
      ),
    );
  }
}
