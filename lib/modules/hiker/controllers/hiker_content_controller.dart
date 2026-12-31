import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:json5/json5.dart';
import 'package:path/path.dart' as path;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yuanying/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_playback_target.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_system_navigator.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_lazy_rule_script.dart';
import 'package:yuanying/modules/hiker/services/hiker_novel_reader_source.dart';
import 'package:yuanying/modules/hiker/services/hiker_route_resolver.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_qr_dialog.dart';
import 'package:yuanying/modules/video/models/direct_video_resolver.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

typedef HikerMediaSniffer =
    Future<HikerSniffedMedia?> Function(
      String url,
      Map<String, String> headers,
      String? userAgent,
      Duration timeout,
    );
typedef HikerGalleryLauncher =
    Future<void> Function(List<SourceModel> sources, int initialIndex);
typedef HikerWebRuleExecutor =
    Future<String> Function(
      String url,
      String code,
      Map<String, String> headers,
      String? userAgent,
      String initScript,
      bool injectAtDocumentStart,
    );

Future<Object?> _handleHikerPopUiAction(
  String method,
  List<dynamic> args,
) async {
  final context = Get.context;
  if (context == null || args.isEmpty) {
    return jsonEncode(<String, Object?>{'cancelled': true});
  }
  Object? decoded;
  try {
    final raw = args.first;
    decoded = raw is String ? jsonDecode(raw) : raw;
  } on Object {
    decoded = null;
  }
  if (decoded is! Map) {
    return jsonEncode(<String, Object?>{'cancelled': true});
  }
  final payload = decoded.map(
    (key, value) => MapEntry(key.toString(), value),
  );
  final title = payload['title']?.toString().trim() ?? '';
  if (method == 'hikerPopUiInput') {
    final value = await showHikerInputDialog(
      context,
      title: title.isEmpty ? '请输入' : title,
      hint: payload['hint']?.toString() ?? '',
      initialValue: payload['value']?.toString() ?? '',
    );
    return jsonEncode(
      value == null
          ? <String, Object?>{'cancelled': true}
          : <String, Object?>{'value': value},
    );
  }
  final input = payload['input'] is Map
      ? (payload['input'] as Map).map(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        )
      : const <String, String>{};
  final rawLabels = payload['labels'] is List
      ? (payload['labels'] as List)
            .map((value) => value.toString())
            .toList(growable: false)
      : const <String>[];
  var options = payload['options'] is List
      ? (payload['options'] as List)
            .whereType<Map>()
            .map(
              (item) => item.map(
                (key, value) => MapEntry(key.toString(), value),
              ),
            )
            .toList(growable: false)
      : <Map<String, dynamic>>[];
  if (options.isEmpty && rawLabels.isNotEmpty) {
    options = [
      for (final label in rawLabels)
        <String, dynamic>{'title': label, 'icon': ''},
    ];
  }
  if (options.isEmpty) {
    return jsonEncode(<String, Object?>{'cancelled': true});
  }
  final largeList = options.length > 24;
  final presentation = payload['presentation']?.toString() ?? 'dialog';
  final searchable = largeList || presentation == 'bottomIcon';
  final columns = int.tryParse(payload['columns']?.toString() ?? '') ?? 3;
  final selectedIndexHint = (payload['selectedIndex'] as num?)?.toInt() ?? -1;
  final selectedIndex =
      selectedIndexHint >= 0 && selectedIndexHint < options.length
      ? selectedIndexHint
      : -1;
  final selected = await showHikerChoiceGridDialog<int>(
    context: context,
    title: title.isEmpty ? '请选择' : title,
    searchHint: searchable
        ? (input['hint']?.isNotEmpty == true ? input['hint'] : '搜索标题')
        : null,
    initialQuery: searchable ? (input['defaultValue'] ?? '') : '',
    columns: columns,
    entries: [
      for (var index = 0; index < options.length; index++)
        HikerChoiceEntry<int>(
          value: index,
          label: options[index]['title']?.toString() ?? '',
          selected: index == selectedIndex,
          builder: options[index]['icon']?.toString().trim().isNotEmpty == true
              ? (tileContext) {
                  final optionTitle = options[index]['title']?.toString() ?? '';
                  final icon = options[index]['icon']!.toString();
                  return SizedBox(
                    width: double.infinity,
                    child: Row(
                      children: [
                        ClipOval(
                          child: Image.network(
                            icon,
                            width: 24,
                            height: 24,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.public, size: 22),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            optionTitle,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: const TextStyle(height: 1.18),
                          ),
                        ),
                      ],
                    ),
                  );
                }
              : null,
        ),
    ],
  );
  return jsonEncode(
    selected == null
        ? <String, Object?>{'cancelled': true}
        : <String, Object?>{'index': selected},
  );
}

@visibleForTesting
List<String> hikerPictureUrls(String value) {
  var payload = value.trim();
  if (payload.toLowerCase().startsWith('pics://')) {
    payload = payload.substring('pics://'.length);
  }
  return payload
      .split(RegExp(r'&&|,|\r?\n'))
      .map((entry) => entry.trim())
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
}

@visibleForTesting
String? hikerRuleUserAgent(HikerRule rule) {
  final value = rule.ua.trim();
  if (value.isEmpty) return null;
  return switch (value.toLowerCase()) {
    'pc' => HikerScriptBuilder.pcUa,
    'mobile' || 'mob' => HikerScriptBuilder.mobileUa,
    _
        when value.contains(
          RegExp(r'Mozilla|AppleWebKit', caseSensitive: false),
        ) =>
      value,
    _ => null,
  };
}

/// 海阔从 Android WebView 打开规则里的普通网页，未显式声明 UA 时默认使用
/// 移动端标识；只有规则声明 `pc` 或完整 UA 时才切换。该 UA 必须传给通用
/// WebView，否则响应式站点会按桌面布局渲染并在窄窗口中横向裁剪。
@visibleForTesting
String hikerWebViewUserAgent(HikerRule rule) =>
    hikerRuleUserAgent(rule) ?? HikerScriptBuilder.mobileUa;

/// 按海阔 883 `PageParser.getNextPage` 解析 `hiker://page/...` 的执行参数。
///
/// 页面 URL 查询参数是普通跳转的 `MY_PARAMS`；点击项带有 `extra` 时，与
/// 883 的临时规则一致，由整个 `extra` 对象覆盖。`MY_URL` 优先取页面查询
/// 参数里的 `url`，其次是 `extra.url`，都没有时才是完整的页面 URL。
@visibleForTesting
({Map<String, dynamic> params, String url}) resolveHikerPageInvocation({
  required String pageUrl,
  Map<String, dynamic> itemParams = const <String, dynamic>{},
}) {
  final uri = Uri.tryParse(pageUrl);
  final query = <String, dynamic>{
    if (uri != null)
      for (final entry in uri.queryParameters.entries) entry.key: entry.value,
  };
  final effectiveParams = itemParams.isNotEmpty
      ? Map<String, dynamic>.unmodifiable(itemParams)
      : Map<String, dynamic>.unmodifiable(query);
  final String targetUrl;
  if (uri != null && uri.queryParameters.containsKey('url')) {
    targetUrl = uri.queryParameters['url'] ?? '';
  } else if (itemParams.containsKey('url') && itemParams['url'] != null) {
    targetUrl = itemParams['url'].toString();
  } else {
    targetUrl = pageUrl;
  }
  return (params: effectiveParams, url: targetUrl);
}

class HikerContentController extends GetxController {
  HikerContentController(
    this.rule,
    this.store, {
    HikerRuntimeService? runtime,
    this.mediaSniffer,
    this.galleryLauncher,
    this.webRuleExecutor,
    this.activityStore,
    this.initialContentRecord,
    this.initialImportHandoffUrl = '',
    this.initialImportHandoffTitle = '云口令导入',
    this.isUiVisible,
    this.searchPromptHandler,
    this.qjsPluginStateProvider,
  }) : runtime =
           runtime ??
           HikerRuntimeService(
             store,
             activityStore: activityStore,
             uiActionHandler: _handleHikerPopUiAction,
             loadingOwner: hikerRuleLoadingOwner(rule.title),
             isUiVisible: isUiVisible,
           ) {
    if (qjsPluginStateProvider != null) {
      this.runtime.qjsPluginStateProvider = qjsPluginStateProvider;
    }
    sessionKey = _newSessionKey();
    className = _firstValue(rule.className);
    classUrl = _firstValue(rule.classUrl);
    this.runtime.progressiveResultHandler = _handleProgressiveResult;
    this.runtime.resultSnapshotHandler = _handleResultSnapshot;
    this.runtime.pageLoadingHandler = _handleRuleLoading;
  }

  final HikerRule rule;
  final HikerRuleStore store;
  final HikerRuntimeService runtime;
  final HikerMediaSniffer? mediaSniffer;
  final HikerGalleryLauncher? galleryLauncher;
  final HikerWebRuleExecutor? webRuleExecutor;
  final HikerContentActivityStore? activityStore;
  final HikerContentRecord? initialContentRecord;
  final String initialImportHandoffUrl;
  final String initialImportHandoffTitle;
  final bool Function()? isUiVisible;
  final Future<void> Function(HikerRule rule, String keyword)?
  searchPromptHandler;
  final QjsPluginState Function()? qjsPluginStateProvider;
  late String sessionKey;

  String get _loadingOwner => hikerRuleLoadingOwner(rule.title);
  bool get _canShowLoading => isUiVisible?.call() ?? true;

  final loading = false.obs;
  final ruleLoading = false.obs;
  final ruleLoadingMessage = '加载中...'.obs;
  final title = ''.obs;
  final pagePic = ''.obs;
  final error = ''.obs;
  final qjsBlockedState = Rxn<QjsPluginState>();
  Future<void> Function()? _pendingQjsRetry;
  final warnings = <String>[].obs;
  final items = <HikerItem>[].obs;
  final lastActionTarget = ''.obs;
  final lastActionError = ''.obs;
  final pageNumber = 1.obs;
  final pageRevision = 0.obs;
  final inputCommitRevision = 0.obs;
  final loadingNext = false.obs;
  final hasNextPage = true.obs;
  final noMore = false.obs;
  final pageFlags = Rxn<HikerUrlFlags>();
  HikerUrlFlags? _pendingPageFlags;
  Map<String, dynamic> _activeParams = const {};
  ({List<HikerItem> chapters, int selectedIndex})? _pendingPictureChapters;
  ({List<HikerItem> items, int selectedIndex})? _pendingLazyEpisodeList;
  String? _pendingMediaArtwork;
  List<HikerItem>? _progressiveFallbackItems;
  final progressivePreviewRevision = 0.obs;
  bool get hasProgressivePreview {
    // views 在 Obx 中调用该 getter；读取 revision 才能让规则 setPreResult
    // 到达与最终结果清场时立即重算顶部细条的可见性。
    progressivePreviewRevision.value;
    return _progressiveFallbackItems != null;
  }

  List<HikerItem>? _takeProgressiveFallback() {
    final value = _progressiveFallbackItems;
    if (value != null) {
      _progressiveFallbackItems = null;
      progressivePreviewRevision.value++;
    }
    return value;
  }

  bool _showRulePreviewForRun = false;
  final loadingOverlayEnabled = true.obs;
  final loadingMessage = '加载中...'.obs;
  final showTopPageProgress = false.obs;
  final isCurrentContentCollected = false.obs;
  final hasCurrentContent = false.obs;
  final history = <_HikerPageFrame>[];
  bool _dedicatedImportRoot = false;

  HikerPageRule? pageRule;
  HikerRule? _activeRule;
  HikerExecutionType? _activeType;
  String currentUrl = '';
  int runGeneration = 0;
  HikerItem? _lastClickedItem;
  String keyword = '';
  String className = '';
  String classUrl = '';
  String areaName = '';
  String areaUrl = '';
  String yearName = '';
  String yearUrl = '';
  String sortName = '';
  String sortUrl = '';
  Future<void> _interactionTail = Future<void>.value();
  HikerContentRecord? _currentContentRecord;

  String get displayTitle {
    final value = title.value.isEmpty ? rule.displayTitle : title.value;
    final plain = hikerPlainText(value);
    return plain.isEmpty ? value : plain;
  }

  /// 复制页面链接时恢复请求前的完整标识，保持与海阔一致。
  String get copyablePageUrl {
    final source = pageFlags.value?.source.trim() ?? '';
    return source.isNotEmpty ? source : currentUrl;
  }

  HikerContentRecord? get currentContentRecord => _currentContentRecord;

  /// 当前会话是否由聚阅类专用口令创建，且临时页面就是会话根路由。
  ///
  /// 这种会话不属于用户正常打开的聚阅首页；退出后必须销毁，下一次点进
  /// 聚阅 Tab 才会重新执行正常首页，而不是复用一个 importConfirm 根页。
  bool get isDedicatedImportRoot => _dedicatedImportRoot;

  /// 从内容历史/收藏重新进入已保存的具体内容。
  Future<void> openContentRecord(HikerContentRecord record) async {
    var restoredRecord = record;
    final restorableUrl = record.restorableUrl;
    if (restorableUrl != record.url) {
      restoredRecord = record.copyWith(url: restorableUrl);
      await activityStore?.replaceRecord(record, restoredRecord);
    }
    if (restoredRecord.kind == HikerContentRecordKind.webView) {
      final extra = HikerItemExtra(restoredRecord.params['extra']);
      final restoredFlags = HikerUrlFlags.parse(restoredRecord.url);
      final restoredUserAgent = extra.ua.trim().isNotEmpty
          ? extra.ua.trim()
          : _hikerWebViewUserAgent;
      await _rememberContentVisit(
        url: restoredRecord.url,
        title: restoredRecord.title,
        kind: HikerContentRecordKind.webView,
        picUrl: restoredRecord.picUrl,
        params: restoredRecord.params,
      );
      await Get.toNamed(
        AppPages.webview,
        arguments: <String, dynamic>{
          'url': restoredFlags.cleanUrl,
          'title': restoredRecord.title,
          'fullscreen': restoredFlags.immersivePage,
          if (extra.headers.isNotEmpty) 'headers': extra.headers,
          'userAgent': restoredUserAgent,
        },
      );
      return;
    }
    await openUrl(
      restoredRecord.url,
      itemTitle: restoredRecord.title,
      pageUrl: restoredRecord.ruleBaseUrl,
      itemParams: restoredRecord.params,
    );
  }

  Future<void> _rememberContentVisit({
    required String url,
    required String title,
    required HikerContentRecordKind kind,
    String picUrl = '',
    Map<String, dynamic> params = const <String, dynamic>{},
    HikerUrlFlags? flags,
    bool persistHistory = true,
  }) async {
    final store = activityStore;
    final originalSource = flags?.source.trim() ?? '';
    final persistedUrl = originalSource.isNotEmpty
        ? originalSource
        : url.trim();
    if (store == null ||
        persistedUrl.isEmpty ||
        persistedUrl == 'hiker://empty') {
      return;
    }
    if (HikerContentRecord.isNonRestorableActionUrl(persistedUrl)) return;
    final recordFlags = flags ?? HikerUrlFlags.parse(persistedUrl);
    final executionRule = _activeRule ?? rule;
    final record = HikerContentRecord(
      ruleTitle: executionRule.title,
      ruleGroup: executionRule.group,
      ruleBaseUrl: executionRule.url,
      ruleSnapshot: Map<String, dynamic>.unmodifiable(executionRule.raw),
      kind: kind,
      url: persistedUrl,
      title: title.trim().isEmpty ? persistedUrl : title.trim(),
      picUrl: picUrl.trim().isNotEmpty
          ? picUrl.trim()
          : kind == HikerContentRecordKind.detailList
          ? (pagePic.value.trim().isNotEmpty && pagePic.value.trim() != '*'
                ? pagePic.value.trim()
                : (_pendingMediaArtwork?.trim().isNotEmpty == true &&
                          _pendingMediaArtwork?.trim() != '*'
                      ? _pendingMediaArtwork!.trim()
                      : ''))
          : '',
      group: executionRule.group,
      params: Map<String, dynamic>.unmodifiable(params),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      lastViewedAt: kind == HikerContentRecordKind.videoUrl
          ? null
          : DateTime.now(),
    );
    _currentContentRecord = record;
    hasCurrentContent.value = true;
    isCurrentContentCollected.value = store.isCollected(
      ruleTitle: record.ruleTitle,
      kind: record.kind,
      url: record.url,
      title: record.title,
    );
    if (persistHistory &&
        !recordFlags.noHistory &&
        !recordFlags.noRecordHistory) {
      await store.recordHistory(record);
    }
  }

  Future<bool> toggleCurrentCollection() async {
    final store = activityStore;
    final record = _currentContentRecord;
    if (store == null || record == null) return false;
    final current = record.copyWith(
      title: record.title.trim().isEmpty ? displayTitle : record.title,
      picUrl: record.picUrl.trim().isEmpty ? pagePic.value : record.picUrl,
    );
    final collected = await store.toggleCollection(current);
    isCurrentContentCollected.value = collected;
    return collected;
  }

  Map<String, dynamic> _directFavoriteRouteArguments() {
    if (!hasCurrentContent.value || _currentContentRecord == null) {
      return const <String, dynamic>{};
    }
    return <String, dynamic>{
      'directFavoriteInitial': isCurrentContentCollected.value,
      'directFavoriteToggler': toggleCurrentCollection,
    };
  }

  /// 海阔 883 只允许二级页和 hiker://page 子页面使用沉浸式布局。
  bool get isSecondaryPage =>
      pageRule != null || _activeType == HikerExecutionType.detail;

  @override
  void onInit() {
    super.onInit();
    title.value = rule.displayTitle;
    pageFlags.value = HikerUrlFlags.parse(rule.url);
    final record = initialContentRecord;
    if (record != null) {
      unawaited(openContentRecord(record));
    } else if (initialImportHandoffUrl.trim().isNotEmpty) {
      unawaited(
        openImportHandoffPage(
          initialImportHandoffUrl,
          itemTitle: initialImportHandoffTitle,
        ),
      );
    } else {
      unawaited(_openInitial());
    }
  }

  Future<void> _openInitial() async {
    await _execute(
      type: HikerExecutionType.home,
      url: rule.url,
      page: null,
      showRulePreview: true,
    );
  }

  /// 直接将小程序专用口令交给它指定的页面，并把该页面作为本会话根路由。
  ///
  /// 海阔 883 的云口令入口用 `PageParser.getNextPage` 创建临时规则并启动
  /// 新页面，不先加载原小程序首页，也没有“返回原首页”这一帧。缓存会话
  /// 收到新的专用口令时同样重置为这个根路由，避免返回时落回旧首页。
  Future<void> openImportHandoffPage(
    String url, {
    String itemTitle = '云口令导入',
  }) async {
    _dedicatedImportRoot = true;
    final previousSessionKey = sessionKey;
    final closingInput = currentUrl;
    // onClose 属于旧页面清理，不能让它在目标子页视图建立前制造一帧
    // “聚阅首页/中转 loading”。emitListeners 会同步捕获监听器列表，随后
    // 清空注册不会影响已开始的回调；目标页状态在下面同步切换。
    unawaited(
      runtime.emitListeners(
        previousSessionKey,
        'onClose',
        input: closingInput,
      ),
    );
    runtime.clearListeners(previousSessionKey);
    for (final frame in history) {
      runtime.clearListeners(frame.sessionKey);
    }
    history.clear();
    runGeneration++;
    _showRulePreviewForRun = false;
    loading.value = false;
    ruleLoading.value = false;
    loadingOverlayEnabled.value = true;
    showTopPageProgress.value = false;
    loadingNext.value = false;
    _pendingPageFlags = null;
    pageRule = null;
    _activeRule = rule;
    _activeType = null;
    currentUrl = '';
    title.value = itemTitle.trim().isEmpty ? '云口令导入' : itemTitle.trim();
    pagePic.value = '';
    items.clear();
    warnings.clear();
    error.value = '';
    pageFlags.value = HikerUrlFlags.parse(rule.url);
    _currentContentRecord = null;
    hasCurrentContent.value = false;
    isCurrentContentCollected.value = false;
    _resetPaging();
    sessionKey = _newSessionKey();
    await openUrl(
      url,
      itemTitle: itemTitle,
      rememberCurrent: false,
      recordContentVisit: false,
      persistHistory: false,
    );
  }

  Future<void> refreshPage({bool showRulePreview = false}) {
    return _runQjsRetryable(
      () => _refreshPage(showRulePreview: showRulePreview),
    );
  }

  Future<void> _runQjsRetryable(Future<void> Function() operation) async {
    await operation();
    if (qjsBlockedState.value != null) {
      _pendingQjsRetry = () => _runQjsRetryable(operation);
    } else {
      _pendingQjsRetry = null;
    }
  }

  /// 手动重试或页面内“去插件中心”返回且已就绪时，重放被阻断的原始操作。
  Future<void> retryAfterQjsBlocked() async {
    if (runtime.qjsPluginState != QjsPluginState.ready) return;
    final pending = _pendingQjsRetry;
    _pendingQjsRetry = null;
    qjsBlockedState.value = null;
    error.value = '';
    if (pending != null) {
      await pending();
      return;
    }
    await refreshPage();
  }

  Future<HikerExecutionResult> _runRuntime(
    HikerExecutionContext context,
  ) async {
    final state = runtime.qjsPluginState;
    if (state != QjsPluginState.ready) {
      qjsBlockedState.value = state;
      return HikerExecutionResult(
        error: QjsPlatformHelper.messageForState(state),
      );
    }
    qjsBlockedState.value = null;
    return runtime.execute(context);
  }

  /// QJS 门禁已切换到页面内阻断态时，不再重复弹同义错误 Toast。
  void _showRuntimeErrorToast(String message) {
    if (qjsBlockedState.value != null) return;
    showHikerToast(message);
  }

  Future<void> _refreshPage({
    bool suppressLoadingOverlay = true,
    bool showRulePreview = false,
  }) async {
    _resetPaging();
    await runtime.emitListeners(
      sessionKey,
      'onRefresh',
      input: currentUrl.isEmpty ? rule.url : currentUrl,
    );
    return _executeWithRule(
      _activeRule ?? rule,
      type:
          _activeType ??
          (pageRule == null
              ? HikerExecutionType.home
              : HikerExecutionType.detail),
      url: currentUrl.isEmpty ? rule.url : currentUrl,
      page: pageRule,
      flagsOverride: pageFlags.value,
      params: _activeParams,
      suppressLoadingOverlay: suppressLoadingOverlay,
      showRulePreview: showRulePreview,
    );
  }

  Future<void> search(String value) {
    return _runQjsRetryable(() => _search(value));
  }

  Future<void> _search(String value) async {
    final normalized = value.trim();
    if (normalized.isEmpty) return;
    if (rule.searchFind.trim().isEmpty) {
      showHikerToast('当前小程序不支持搜索');
      return;
    }
    await runtime.emitListeners(sessionKey, 'onClose', input: currentUrl);
    runtime.clearListeners(sessionKey);
    sessionKey = _newSessionKey();
    keyword = normalized;
    _resetPaging();
    final url = _replaceKeyword(rule.searchUrl, normalized);
    await _execute(
      type: HikerExecutionType.search,
      url: url.isEmpty ? rule.url : url,
      page: null,
    );
    if (error.value.isEmpty &&
        items.length == 1 &&
        _isSearchEntry(items.single)) {
      await openItem(items.single);
    }
  }

  Future<void> openItem(HikerItem item) {
    return _runQjsRetryable(
      () => _enqueueInteraction(() => _openItem(item)),
    );
  }

  void _rememberLastClickedItem(HikerItem item) {
    final index = items.indexWhere((candidate) => identical(candidate, item));
    if (index < 0) return;
    final previous = _lastClickedItem;
    if (previous != null && !identical(previous, item)) {
      final previousIndex = items.indexWhere(
        (candidate) => identical(candidate, previous),
      );
      if (previousIndex >= 0 && previous.selected) {
        items[previousIndex] = previous.copyWith({
          'isSel': false,
          'selected': false,
          'select': false,
        });
      }
    }
    final current = items[index];
    final selected = current.selected
        ? current
        : current.copyWith({'isSel': true});
    if (!identical(selected, current)) items[index] = selected;
    _lastClickedItem = selected;
  }

  Future<void> _openItem(HikerItem item) async {
    final target = item.url.trim();
    if (target.toLowerCase().startsWith('pics://')) {
      final pictureUrls = hikerPictureUrls(target);
      if (pictureUrls.length == 1 &&
          (isSecondaryPage || item.colType.startsWith('pic_'))) {
        final selection = _currentPictureSelection(
          item,
          fallback: pictureUrls.single,
        );
        await _openGallery(
          selection.images.isEmpty ? pictureUrls : selection.images,
          item.title,
          selection.initialIndex,
        );
      } else {
        await _openPictureReader(pictureUrls, item.title);
      }
      return;
    }
    if (target.isEmpty || target == 'hiker://empty') {
      final selection = _currentPictureSelection(item, fallback: item.pic);
      if (selection.images.isNotEmpty) {
        await _openGallery(
          selection.images,
          item.title,
          selection.initialIndex,
        );
      }
      return;
    }
    final targetUri = Uri.tryParse(target);
    final targetScheme = targetUri?.scheme.toLowerCase() ?? '';
    final canBeDirectImage =
        targetScheme.isEmpty ||
        targetScheme == 'http' ||
        targetScheme == 'https' ||
        targetScheme == 'file' ||
        targetScheme == 'data';
    final targetImage = HikerImageSpec.parse(
      target,
      fallbackReferer: _pageImageReferer,
    ).url;
    if (canBeDirectImage &&
        (_looksLikeDirectImage(target) || _looksLikeDirectImage(targetImage))) {
      final selection = _currentPictureSelection(
        item,
        fallback: target,
      );
      await _openGallery(
        selection.images.isEmpty ? [target] : selection.images,
        item.title,
        selection.initialIndex,
      );
      return;
    }
    final chapters = _pictureChapterContext(item);
    final previous = _pendingPictureChapters;
    if (chapters != null) _pendingPictureChapters = chapters;
    final lazyEpisodeList = _lazyEpisodeListContext(item);
    final previousEpisodeList = _pendingLazyEpisodeList;
    if (lazyEpisodeList != null) _pendingLazyEpisodeList = lazyEpisodeList;
    final previousArtwork = _pendingMediaArtwork;
    if (item.pic.trim().isNotEmpty && item.pic.trim() != '*') {
      _pendingMediaArtwork = item.pic.trim();
    }
    // 883 普通点击后会调用 memoryPosition -> refreshLastClick0，把最后点击
    // 项标为 isSel。文字链接返回详情后保持绿色选中态，即来自这里。
    _rememberLastClickedItem(item);
    try {
      await openUrl(
        target,
        itemTitle: item.title,
        pageUrl: item.extra.raw['url']?.toString() ?? '',
        itemParams: item.extra.raw,
      );
    } finally {
      _pendingPictureChapters = previous;
      _pendingLazyEpisodeList = previousEpisodeList;
      _pendingMediaArtwork = previousArtwork;
    }
  }

  Future<void> openUrl(
    String rawUrl, {
    String itemTitle = '',
    String pageUrl = '',
    Map<String, dynamic> itemParams = const {},
    bool rememberCurrent = true,
    bool recordContentVisit = true,
    bool persistHistory = true,
  }) async {
    final sourceUrl = rawUrl.trim();
    final flags = HikerUrlFlags.parse(sourceUrl);
    final url = flags.cleanUrl;
    lastActionTarget.value = sourceUrl;
    lastActionError.value = '';
    if (url.isEmpty || url == 'hiker://empty') return;
    final ruleParts = _splitRuleModifiers(url);
    if (_isDynamicCurrentPageUrl(url) && ruleParts.ruleCode == null) {
      // #noHistory# 只控制持久化内容历史，不能清空小程序内部返回栈。
      if (rememberCurrent) _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
        params: itemParams,
        replaceVisiblePage: true,
        transitionTitle: itemTitle,
      );
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: url,
          title: itemTitle.isEmpty ? displayTitle : itemTitle,
          kind: HikerContentRecordKind.detailList,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      return;
    }
    if (url.startsWith('base64://')) {
      try {
        final decoded = utf8
            .decode(
              base64Decode(url.substring('base64://'.length)),
            )
            .trim();
        if (decoded.isNotEmpty && decoded != url) {
          await openUrl(
            decoded,
            itemTitle: itemTitle,
            pageUrl: pageUrl,
            itemParams: itemParams,
          );
        }
      } on FormatException {
        showHikerToast('base64 链接无效');
      }
      return;
    }
    if (url.startsWith('func://background')) {
      final target = url.substring('func://background'.length).trim();
      if (target.isNotEmpty) {
        await openUrl(
          target,
          itemTitle: itemTitle,
          pageUrl: pageUrl,
          itemParams: itemParams,
        );
      }
      return;
    }
    if (sourceUrl.startsWith('海阔视界')) {
      final context = Get.context;
      final accepted = context == null
          ? true
          : await showHikerConfirmDialog(
              context,
              title: '温馨提示',
              content: '检测到小程序规则，是否立即导入？',
              confirmText: '立即导入',
            );
      if (!accepted) return;
      await _importGeneratedRule(sourceUrl);
      return;
    }
    if (sourceUrl.startsWith('code://') || sourceUrl.startsWith('rule://')) {
      await _importGeneratedRule(sourceUrl);
      return;
    }
    if (url.startsWith('download://')) {
      await _downloadToLibrary(url.substring('download://'.length).trim());
      return;
    }
    if (url.startsWith('share://')) {
      await _sharePath(url.substring('share://'.length).trim());
      return;
    }
    if (url.startsWith('openFile://') || url.startsWith('editFile://')) {
      final prefix = url.startsWith('openFile://')
          ? 'openFile://'
          : 'editFile://';
      final rawPath = url.substring(prefix.length).split('@js=').first.trim();
      await _openLocalPath(rawPath);
      return;
    }
    if (url.startsWith('fileSelect://')) {
      final picked = await FilePicker.pickFile(type: FileType.any);
      final pickedPath = picked?.path?.trim() ?? '';
      if (pickedPath.isNotEmpty) {
        await _executeInlineCode(
          url.substring('fileSelect://'.length),
          input: pickedPath,
          params: const {},
        );
      }
      return;
    }
    if (url.startsWith('hiker://collection')) {
      final uri = Uri.tryParse(url);
      await Get.toNamed(
        AppPages.hikerContentRecords,
        arguments: <String, dynamic>{
          'mode': 'collection',
          'rule': uri?.queryParameters['rule']?.trim(),
          'group': uri?.queryParameters['group']?.trim(),
        },
      );
      return;
    }
    if (url.startsWith('hiker://history')) {
      final uri = Uri.tryParse(url);
      await Get.toNamed(
        AppPages.hikerContentRecords,
        arguments: <String, dynamic>{
          'mode': 'history',
          'rule': uri?.queryParameters['rule']?.trim(),
          'group': uri?.queryParameters['group']?.trim(),
        },
      );
      return;
    }
    if (url.startsWith('hiker://hksetting')) {
      await HikerSystemNavigator.openMiniProgramSettings();
      return;
    }
    if (url.startsWith('hiker://settingMore')) {
      await HikerSystemNavigator.openAppSettings(advanced: true);
      return;
    }
    if (url.startsWith('hiker://setting')) {
      await HikerSystemNavigator.openAppSettings();
      return;
    }
    if (url.startsWith('hiker://homeTheme')) {
      // 工作台会直接响应主题入口；普通内容页里先回到小程序根入口。
      Get.until((route) => route.isFirst);
      return;
    }
    if (url.startsWith(HikerSystemNavigator.appNavigationPrefix)) {
      final type = HikerSystemNavigator.appNavigationTypeFromUrl(url);
      if (type == null) {
        final target = url
            .substring(HikerSystemNavigator.appNavigationPrefix.length)
            .split('#')
            .first
            .split('?')
            .first
            .trim();
        showHikerToast('未知的源影模块：${target.isEmpty ? '空' : target}');
        return;
      }
      if (!HikerSystemNavigator.openAppNavigation(type)) {
        showHikerToast('「${type.label}」未在底部导航启用，请在导航设置中开启');
        return;
      }
      Get.until((route) => route.isFirst);
      return;
    }
    if (url.startsWith('hiker://home@')) {
      final target = resolveHikerHomeJumpTarget(
        url,
        store.rule,
      );
      if (target?.rule case final targetRule?) {
        if (Get.isRegistered<HikerWorkspaceController>()) {
          Get.find<HikerWorkspaceController>().openRule(targetRule.title);
        }
        Get.until((route) => route.isFirst);
        return;
      }
      if (target?.url case final fallbackUrl?) {
        await openUrl(fallbackUrl, itemTitle: itemTitle);
        return;
      }
      final raw = url
          .split('#')
          .first
          .substring('hiker://home@'.length)
          .split('||')
          .first
          .trim();
      showHikerToast('目标小程序不存在：$raw');
      return;
    }
    if (url.startsWith('hiker://home')) {
      Get.until((route) => route.isFirst);
      return;
    }
    if (url.startsWith('hiker://search')) {
      final uri = Uri.tryParse(url);
      final keyword =
          uri?.queryParameters['s']?.trim() ??
          uri?.queryParameters['keyword']?.trim() ??
          uri?.queryParameters['q']?.trim() ??
          '';
      final targetTitle = uri?.queryParameters['rule']?.trim() ?? '';
      // “海阔搜索”默认频道的 name 为空（兼容部分规则写成“海阔搜索”），
      // 只打开搜索弹窗并预填标题；其他用户自建搜索渠道保持直接进入结果页。
      if (targetTitle.isEmpty || targetTitle == '海阔搜索') {
        final prompt = searchPromptHandler;
        if (prompt != null) {
          await prompt(rule, keyword);
          return;
        }
        if (keyword.isEmpty) {
          showHikerToast('搜索关键词为空');
          return;
        }
        await search(keyword);
        return;
      }
      if (keyword.isEmpty) {
        showHikerToast('搜索关键词为空');
        return;
      }
      if (targetTitle == rule.title ||
          targetTitle == rule.displayTitle ||
          targetTitle == _activeRule?.title) {
        await search(keyword);
        return;
      }
      final targetRule = store.rule(targetTitle);
      if (targetRule != null) {
        await Get.toNamed(
          AppPages.hikerContent,
          arguments: {'rule': targetRule, 'initialSearch': keyword},
        );
        return;
      }
      showHikerToast('搜索目标小程序不存在：$targetTitle');
      return;
    }
    if (url.startsWith('hiker://debug')) {
      await _showDebugData(itemTitle);
      return;
    }
    if (url.startsWith('intent:')) {
      final target = Uri.tryParse(url.substring('intent:'.length));
      if (target != null) {
        await launchUrl(target, mode: LaunchMode.externalApplication);
      }
      return;
    }
    if (url.startsWith('toast://')) {
      showHikerToast(url.substring('toast://'.length));
      return;
    }
    if (url.startsWith('copy://')) {
      final payload = url.substring('copy://'.length);
      final scriptMarker = payload.indexOf('.js:');
      final text = scriptMarker < 0
          ? payload
          : payload.substring(0, scriptMarker);
      await Clipboard.setData(ClipboardData(text: text));
      showHikerToast(text.isEmpty ? '内容为空' : '已复制到剪贴板');
      if (scriptMarker >= 0) {
        await _executeInlineCode(
          payload.substring(scriptMarker + '.js:'.length),
          input: text,
          params: const {},
        );
      }
      return;
    }
    if (url.startsWith('hiker-refresh://')) {
      await refreshPage();
      return;
    }
    if (url.startsWith('hiker-back://')) {
      await goBack();
      return;
    }
    if (url.startsWith('hiker-home://')) {
      await backToHome();
      return;
    }
    if (url.startsWith('hiker-close://')) {
      await closePage();
      if (Get.context?.mounted == true) Get.back();
      return;
    }
    if (url.startsWith('back://')) {
      await goBack();
      return;
    }
    if (url.toLowerCase().startsWith('pics://')) {
      await _openPictureReader(hikerPictureUrls(url), itemTitle);
      return;
    }
    final inlineAction = _parseInlineAction(url);
    if (inlineAction != null) {
      await _handleInlineAction(inlineAction, itemTitle);
      return;
    }
    if (url.startsWith('hiker://qrcode')) {
      await _openQrCode(url);
      return;
    }
    // 883 先识别 @rule/@lazyRule，再判断媒体、图片或 WebView。
    // #noLoading# 等标记会被先移除，所以这里必须拿到尚未截断的 url。
    if (ruleParts.ruleCode != null) {
      final codeRule = HikerRule(
        raw: {
          ...rule.raw,
          if (itemTitle.isNotEmpty) 'displayName': itemTitle,
          'detail_find_rule': ruleParts.ruleCode,
          'detail_col_type': rule.detailColType,
        },
      );
      if ((flags.readTheme || flags.autoReader) &&
          _looksLikeHikerNovelChapterUrl(ruleParts.baseUrl)) {
        final opened = await _openHikerNovelReader(
          sourceUrl: sourceUrl,
          ruleParts: ruleParts,
          itemTitle: itemTitle,
          itemParams: itemParams,
        );
        if (opened) return;
      }
      if (ruleParts.lazy) {
        // 海阔 883 的 lazyRule 在当前 Fragment 的会话里执行。线路/剧集
        // 的 updateItem、deleteItemByCls、addItemBefore 只修改当前列表，
        // 不创建新页面、不写历史栈，也不能切换 sessionKey/onClose 监听。
        // 是否导航到新页面由脚本返回的目标地址决定。
        await _executeLazyRule(
          codeRule,
          baseUrl: ruleParts.baseUrl,
          itemTitle: itemTitle,
          flags: flags,
          itemParams: itemParams,
          rememberCurrent: rememberCurrent,
          recordContentVisit: recordContentVisit,
          persistHistory:
              persistHistory && !flags.noHistory && !flags.noRecordHistory,
        );
        return;
      }
      if (rememberCurrent) _rememberCurrent();
      _resetPaging();
      await _executeWithRule(
        codeRule,
        type: HikerExecutionType.detail,
        url: ruleParts.baseUrl,
        input: ruleParts.baseUrl,
        page: null,
        flagsOverride: flags,
        params: itemParams,
        replaceVisiblePage: true,
        transitionTitle: itemTitle,
      );
      if (recordContentVisit) {
        await _rememberContentVisit(
          // 必须保留 @rule / @lazyRule 代码，否则历史/收藏只能恢复出空页面。
          url: url,
          title: itemTitle.isEmpty ? displayTitle : itemTitle,
          kind: HikerContentRecordKind.detailList,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      return;
    }
    if (url.startsWith('x5Play://') ||
        url.startsWith('{') ||
        url.startsWith('[')) {
      final target = HikerPlaybackTarget.parse(url);
      if (!target.isEmpty) {
        await _openPlaybackEntries(target.entries, itemTitle);
        return;
      }
    }

    final media = _parseMediaTarget(url);
    final mediaAllowed = !(flags.ignoreVideo && flags.ignoreMusic);
    final audioMedia = media != null && _looksLikeAudioMedia(media.url);
    final mediaPermitted =
        flags.forceVideo ||
        flags.forceMusic ||
        ((!flags.ignoreVideo || audioMedia) &&
            (!flags.ignoreMusic || !audioMedia));
    if (mediaAllowed &&
        mediaPermitted &&
        media != null &&
        (flags.forceVideo ||
            flags.forceMusic ||
            _looksLikeDirectMedia(media.url))) {
      if (flags.forceMusic || audioMedia) {
        await _openAudioEntries(
          [
            HikerPlaybackEntry(
              name: itemTitle.isEmpty ? '小程序音乐' : itemTitle,
              url: media.url,
              headers: media.headers,
            ),
          ],
          itemTitle,
        );
      } else {
        await _openMedia(media, itemTitle);
      }
      return;
    }
    if (!flags.ignoreImage && _looksLikeDirectImage(url)) {
      await _openGallery([url], itemTitle, 0);
      return;
    }

    if (url.startsWith('hiker://page/')) {
      final uri = Uri.tryParse(url);
      final pagePath = uri?.pathSegments.isNotEmpty == true
          ? uri!.pathSegments.last
          : '';
      final requestedRuleTitle = uri?.queryParameters['rule']?.trim() ?? '';
      final targetRule = requestedRuleTitle.isEmpty
          ? rule
          : store.rule(requestedRuleTitle);
      if (targetRule == null) {
        showHikerToast('找不到页面所属小程序：$requestedRuleTitle');
        return;
      }
      final page = targetRule.pageList
          .where((entry) => entry.path == pagePath)
          .firstOrNull;
      if (page == null) {
        if (pagePath == 'fileSelection') {
          await _executeBuiltInPage(
            url,
            pagePath,
            itemTitle,
          );
          return;
        }
        showHikerToast('找不到小程序页面：$pagePath');
        return;
      }
      final pageInvocation = resolveHikerPageInvocation(
        pageUrl: url,
        itemParams: itemParams,
      );
      if (rememberCurrent) _rememberCurrent();
      _resetPaging();
      await _executeWithRule(
        targetRule,
        type: HikerExecutionType.home,
        url: pageInvocation.url,
        page: page,
        flagsOverride: flags,
        params: pageInvocation.params,
        replaceVisiblePage: true,
        transitionTitle: itemTitle,
      );
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: url,
          title: itemTitle.isEmpty ? displayTitle : itemTitle,
          kind: HikerContentRecordKind.detailList,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      return;
    }

    if (url.startsWith('hiker://empty/') &&
        rule.detailFindRule.trim().isNotEmpty) {
      if (rememberCurrent) _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
        params: itemParams,
        replaceVisiblePage: true,
        transitionTitle: itemTitle,
      );
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: url,
          title: itemTitle.isEmpty ? displayTitle : itemTitle,
          kind: HikerContentRecordKind.detailList,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      return;
    }

    // 海阔进入普通详情后会用临时规则承载页面内容，该临时规则没有
    // detail_find_rule；因此详情/子页中的普通 HTTP 链接直接交给 WebView。
    // 只有首页分类或搜索结果等一级页面才继续用详情规则解析普通链接。
    final canEnterDetail =
        pageRule == null && _activeType != HikerExecutionType.detail;
    if (canEnterDetail &&
        rule.detailFindRule.trim().isNotEmpty &&
        !url.startsWith('video://') &&
        (url.startsWith('http://') || url.startsWith('https://'))) {
      if (rememberCurrent) _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
        params: itemParams,
        replaceVisiblePage: true,
        transitionTitle: itemTitle,
      );
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: url,
          title: itemTitle.trim().isEmpty ? title.value : itemTitle,
          kind: HikerContentRecordKind.detailList,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      return;
    }

    final webRuleTarget = _parseWebRuleTarget(url);
    if (webRuleTarget != null) {
      final resolved = await _resolveWebRuleTarget(
        webRuleTarget,
        itemParams,
        flags: flags,
      );
      if (resolved != null) {
        await openUrl(
          resolved,
          itemTitle: itemTitle,
          pageUrl: pageUrl,
          itemParams: itemParams,
          rememberCurrent: rememberCurrent,
          recordContentVisit: recordContentVisit,
          persistHistory: persistHistory,
        );
        return;
      }
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: webRuleTarget.url,
          title: itemTitle.isEmpty ? webRuleTarget.url : itemTitle,
          kind: HikerContentRecordKind.webView,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      await _openWebViewFallback(
        webRuleTarget.url,
        itemTitle,
        flags: flags,
        failureMessage: '动态解析没有返回播放地址',
        persistHistory: persistHistory,
      );
      return;
    }
    final lowerUrl = url.toLowerCase();
    if (lowerUrl.startsWith('x5rule://') || lowerUrl.startsWith('webrule://')) {
      showHikerToast('动态解析规则格式有误');
      return;
    }

    if (url.startsWith('web://') ||
        url.startsWith('webview://') ||
        url.startsWith('x5WebView://') ||
        url.startsWith('x5://')) {
      final separator = url.indexOf('://');
      final target = url.substring(separator + 3);
      if (target.startsWith('http://') || target.startsWith('https://')) {
        if (recordContentVisit) {
          await _rememberContentVisit(
            url: target,
            title: itemTitle.isEmpty ? target : itemTitle,
            kind: HikerContentRecordKind.webView,
            params: itemParams,
            flags: flags,
            persistHistory: persistHistory,
          );
        }
        await Get.toNamed(
          AppPages.webview,
          arguments: {
            'url': target,
            'title': itemTitle,
            'fullscreen': flags.immersivePage,
            'userAgent': _hikerWebViewUserAgent,
          },
        );
        return;
      }
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      if (recordContentVisit) {
        await _rememberContentVisit(
          url: url,
          title: itemTitle.isEmpty ? url : itemTitle,
          kind: HikerContentRecordKind.webView,
          params: itemParams,
          flags: flags,
          persistHistory: persistHistory,
        );
      }
      await Get.toNamed(
        AppPages.webview,
        arguments: {
          'url': url,
          'title': itemTitle,
          'fullscreen': flags.immersivePage,
          'userAgent': _hikerWebViewUserAgent,
        },
      );
      return;
    }

    showHikerToast('暂不支持该链接类型：${Uri.tryParse(url)?.scheme ?? ''}');
  }

  Future<void> _importGeneratedRule(String text) async {
    final pageController = Get.isRegistered<HikerController>()
        ? Get.find<HikerController>()
        : null;
    final importer = pageController?.importService ?? HikerImportService(store);
    final preview = await importer.previewText(text);
    if (preview.rules.length == 1) {
      final saved = await showRuleEditor(preview.rules.single);
      if (saved != null) {
        if (pageController != null) {
          await pageController.load();
          pageController.followGroupOf(saved);
        }
        showHikerToast('已保存小程序：${saved.displayTitle}');
      }
      return;
    }
    if (preview.error != null) {
      showHikerToast(preview.error!);
      return;
    }
    final result = pageController == null
        ? await importer.importText(text)
        : await pageController.importText(text);
    showHikerToast(
      result.success
          ? '已导入 ${result.rules.length} 个小程序'
          : result.error ?? '导入失败',
    );
  }

  Future<HikerRule?> showRuleEditor(HikerRule rule) async {
    if (Get.context == null) {
      showHikerToast('当前界面无法打开规则编辑页');
      return null;
    }
    final result = await Get.toNamed(
      AppPages.hikerRuleEdit,
      arguments: {'draft': HikerRuleDraft.fromRule(rule)},
    );
    return result is HikerRule ? result : null;
  }

  Future<void> _executeBuiltInPage(
    String url,
    String pagePath,
    String itemTitle,
  ) async {
    final functionName = switch (pagePath) {
      'fileSelection' => 'fileSelection',
      _ => '',
    };
    if (functionName.isEmpty) {
      showHikerToast('暂不支持内置页面：$pagePath');
      return;
    }
    final uri = Uri.tryParse(url);
    final params = <String, String>{
      ...?uri?.queryParameters,
    };
    final script =
        '''
var __page = JSON.parse(fetch(${jsonEncode(url)}));
eval(__page.rule);
var __handler = \$.exports && \$.exports.$functionName;
if (typeof __handler !== 'function') {
  return 'toast://内置页面缺少 $functionName 入口';
}
return __handler(MY_PARAMS);
''';
    final result = await _runRuntime(
      HikerExecutionContext(
        rule: _activeRule ?? rule,
        type: HikerExecutionType.eval,
        page: pageRule,
        url: url,
        pageNumber: pageNumber.value,
        keyword: keyword,
        className: className,
        classUrl: classUrl,
        areaName: areaName,
        areaUrl: areaUrl,
        yearName: yearName,
        yearUrl: yearUrl,
        sortName: sortName,
        sortUrl: sortUrl,
        params: params,
        input: script,
        callbackKey: sessionKey,
        scriptOverride: script,
      ),
    );
    if (result.error != null) {
      lastActionError.value = result.error!;
      _showRuntimeErrorToast(result.error!);
      final progressiveFallback = _takeProgressiveFallback();
      if (progressiveFallback != null) {
        items.assignAll(progressiveFallback);
      }
      ruleLoading.value = false;
      return;
    }
    final rawTarget = result.rawResult is String
        ? (result.rawResult as String).trim()
        : '';
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget;
    lastActionTarget.value = target;
    if (target.isEmpty || target == 'hiker://empty') return;
    await openUrl(target, itemTitle: itemTitle);
  }

  Future<void> _openMedia(
    _HikerMediaTarget target,
    String itemTitle,
  ) async {
    await _openPlaybackEntries(
      [
        HikerPlaybackEntry(
          name: '小程序',
          url: target.url,
          headers: target.headers,
        ),
      ],
      itemTitle,
    );
  }

  Future<void> _openPlaybackEntries(
    List<HikerPlaybackEntry> entries,
    String itemTitle,
  ) async {
    if (entries.isEmpty) return;
    final playbackEntries = [
      for (final entry in entries)
        HikerPlaybackEntry(
          name: hikerPlainText(entry.name),
          url: _normalizePlaybackUrl(entry.url),
          headers: entry.headers,
          isMusic: entry.isMusic,
          isVideo: entry.isVideo,
        ),
    ].where((entry) => entry.url.isNotEmpty).toList();
    if (playbackEntries.isEmpty) {
      showHikerToast('播放解析没有返回有效直链');
      return;
    }
    playbackEntries.removeWhere(
      (entry) => _looksLikeUnresolvedRule(entry.url),
    );
    if (playbackEntries.isEmpty) {
      const message = '播放解析没有返回直链，不能把规则代码交给播放器';
      lastActionError.value = message;
      showHikerToast(message);
      return;
    }
    if (playbackEntries.every(
      (entry) => entry.isMusic || _looksLikeAudioMedia(entry.url),
    )) {
      await _openAudioEntries(playbackEntries, itemTitle);
      return;
    }
    final lazyList = entries.length == 1 ? _pendingLazyEpisodeList : null;
    final hasEpisodeList = lazyList != null && lazyList.items.isNotEmpty;
    final initialEpisodeIndex = hasEpisodeList
        ? lazyList.selectedIndex.clamp(0, lazyList.items.length - 1)
        : 0;
    final selectedTitle = hikerPlainText(itemTitle);
    final pageTitle = hikerPlainText(title.value);
    final overallTitle =
        hasEpisodeList && lazyList.items.length > 1 && pageTitle.isNotEmpty
        ? pageTitle
        : selectedTitle.isNotEmpty
        ? selectedTitle
        : hikerPlainText(playbackEntries.first.name);
    final fallbackTitle = overallTitle.isEmpty ? '小程序视频' : overallTitle;
    final backend = MediaProxyBackend.instance;
    String playUrl(HikerPlaybackEntry entry) => HikerPlaybackUrlRouter.resolve(
      entry,
      proxyPort: backend.port,
      proxyAuth: backend.auth,
    );
    final resolvedCache = <int, HikerPlaybackEntry>{
      if (hasEpisodeList) initialEpisodeIndex: playbackEntries.single,
    };
    DirectVideoEpisodeResolver? episodeResolver;
    late final List<PlaySource> sources;
    if (hasEpisodeList) {
      sources = [
        PlaySource(
          name: '小程序线路',
          episodes: [
            for (var index = 0; index < lazyList.items.length; index++)
              Episode(
                name: hikerPlainText(lazyList.items[index].title).isNotEmpty
                    ? hikerPlainText(lazyList.items[index].title)
                    : '第${index + 1}集',
                url: lazyList.items.length == 1
                    ? playUrl(playbackEntries.single)
                    : 'hiker://episode/$index',
                headers: index == initialEpisodeIndex
                    ? playbackEntries.single.headers
                    : const <String, String>{},
              ),
          ],
        ),
      ];
      if (lazyList.items.length > 1) {
        episodeResolver = (String sourceId) async {
          final index = int.tryParse(
            sourceId.substring(sourceId.lastIndexOf('/') + 1),
          );
          if (index == null || index < 0 || index >= lazyList.items.length) {
            return null;
          }
          var resolved = resolvedCache[index];
          if (resolved == null) {
            resolved = await _resolveLazyPlaybackEntry(
              lazyList.items[index],
              expectAudio: false,
            );
            if (resolved == null) return null;
            resolvedCache[index] = resolved;
          }
          return <String, dynamic>{
            'url': resolved.url,
            'headers': resolved.headers,
          };
        };
      }
    } else {
      sources = [
        for (var index = 0; index < playbackEntries.length; index++)
          PlaySource(
            name: hikerPlainText(playbackEntries[index].name).isEmpty
                ? '线路 ${index + 1}'
                : hikerPlainText(playbackEntries[index].name),
            episodes: [
              Episode(
                name: playbackEntries.length == 1 && selectedTitle.isNotEmpty
                    ? selectedTitle
                    : hikerPlainText(playbackEntries[index].name).isEmpty
                    ? fallbackTitle
                    : hikerPlainText(playbackEntries[index].name),
                url: playUrl(playbackEntries[index]),
                headers: playbackEntries[index].headers,
              ),
            ],
          ),
      ];
    }
    final directPlayUrl = playUrl(playbackEntries.first);
    final detail = VideoDetail(
      vodId: hasEpisodeList
          ? 'hiker_video_${DateTime.now().microsecondsSinceEpoch}'
          : playbackEntries.first.url,
      vodName: fallbackTitle,
      vodPic: _playbackArtwork(),
      vodContent: hikerPlainText(
        _descriptionText(),
        preserveLines: true,
      ),
      vodYear: '',
      vodActor: '',
      vodDirector: '',
      vodRemarks: '',
      typeName: '小程序',
      playSources: sources,
    );
    final arguments = <String, dynamic>{
      'isPush': true,
      'directUrl': directPlayUrl,
      'directTitle': selectedTitle.isEmpty ? fallbackTitle : selectedTitle,
      'videoDetail': detail,
      'sourceName': '小程序',
      'isDirectPushMode': true,
      'directSourceKind': 'hiker',
      // 收藏归属小程序内容记录；历史在进入详情页时已记录，播放器不重复落库。
      'directSupportsFavorite': false,
      'directSupportsHistory': false,
      ..._directFavoriteRouteArguments(),
      'directInitialSourceIndex': 0,
      'directInitialEpisodeIndex': initialEpisodeIndex,
    };
    if (episodeResolver != null) {
      arguments['directEpisodeResolver'] = episodeResolver;
    }
    await Get.toNamed(AppPages.detail, arguments: arguments);
  }

  static bool _isLocalFileUrl(String value) =>
      Uri.tryParse(value)?.scheme.toLowerCase() == 'file';

  static bool _isDynamicCurrentPageUrl(String value) {
    return value.startsWith('hiker://empty') &&
        (value.contains(r'$page{') || value.startsWith('hiker://empty##'));
  }

  Future<void> _openAudioEntries(
    List<HikerPlaybackEntry> entries,
    String itemTitle,
  ) async {
    if (entries.isEmpty) return;
    final playbackEntries = [
      for (final entry in entries)
        HikerPlaybackEntry(
          name: hikerPlainText(entry.name),
          url: _normalizePlaybackUrl(entry.url),
          headers: entry.headers,
        ),
    ].where((entry) => entry.url.isNotEmpty).toList(growable: false);
    if (playbackEntries.isEmpty) return;
    final lazyList = entries.length == 1 ? _pendingLazyEpisodeList : null;
    final hasLazyList = lazyList != null && lazyList.items.isNotEmpty;
    final initialIndex = hasLazyList
        ? lazyList.selectedIndex.clamp(0, lazyList.items.length - 1)
        : 0;
    final resolvedCache = <int, HikerPlaybackEntry>{
      if (hasLazyList) initialIndex: playbackEntries.single,
    };
    final backend = MediaProxyBackend.instance;
    HikerPlaybackEntry routeAudioEntry(HikerPlaybackEntry entry) {
      if (entry.headers.isEmpty ||
          _isLocalFileUrl(entry.url) ||
          ProxyContract.isMediaProxyUrl(entry.url)) {
        return entry;
      }
      // just_audio 在带自定义请求头时会自建 Dart 本地代理，其 HttpClient
      // 不信任部分站点证书链；275 听书等 HTTPS 音频会先在这里握手失败。
      // 交给应用统一媒体代理转发请求头和 Range，播放器只连接本机 HTTP。
      return HikerPlaybackEntry(
        name: entry.name,
        url: ProxyContract.buildMediaProxyUrl(
          port: backend.port,
          targetUrl: entry.url,
          headers: entry.headers,
          auth: backend.auth,
        ),
        headers: const <String, String>{},
      );
    }

    final routedCache = <int, HikerPlaybackEntry>{
      for (final entry in resolvedCache.entries)
        entry.key: routeAudioEntry(entry.value),
    };
    final routedEntries = playbackEntries
        .map(routeAudioEntry)
        .toList(growable: false);
    final pageTitle = hikerPlainText(title.value);
    final playbackTitle =
        hasLazyList && lazyList.items.length > 1 && pageTitle.isNotEmpty
        ? pageTitle
        : hikerPlainText(itemTitle).isNotEmpty
        ? hikerPlainText(itemTitle)
        : playbackEntries.first.name.trim().isNotEmpty
        ? playbackEntries.first.name.trim()
        : '小程序音乐';
    final playlist = hasLazyList
        ? [
            for (var index = 0; index < lazyList.items.length; index++)
              {
                'title': hikerPlainText(lazyList.items[index].title).isEmpty
                    ? '第${index + 1}集'
                    : hikerPlainText(lazyList.items[index].title),
                'url': routedCache[index]?.url ?? lazyList.items[index].url,
                'sourceId': '$index',
                'headers':
                    routedCache[index]?.headers ?? const <String, String>{},
              },
          ]
        : [
            for (final entry in routedEntries)
              {
                'title': entry.name,
                'url': entry.url,
                'headers': entry.headers,
              },
          ];
    Future<Map<String, dynamic>?> Function(String)? trackResolver;
    if (hasLazyList && lazyList.items.length > 1) {
      trackResolver = (String sourceId) async {
        final index = int.tryParse(sourceId);
        if (index == null || index < 0 || index >= lazyList.items.length) {
          return null;
        }
        var resolved = resolvedCache[index];
        if (resolved == null) {
          resolved = await _resolveLazyPlaybackEntry(
            lazyList.items[index],
            expectAudio: true,
          );
          if (resolved == null) return null;
          resolvedCache[index] = resolved;
        }
        final routed = routeAudioEntry(resolved);
        return <String, dynamic>{
          'url': routed.url,
          'headers': routed.headers,
        };
      };
    }
    final arguments = <String, dynamic>{
      'vodId': 'hiker_audio_${DateTime.now().microsecondsSinceEpoch}',
      'pwd': '',
      'directTitle': playbackTitle,
      'directPic': _playbackArtwork(),
      'sourceName': '小程序',
      'directSourceKind': 'hiker',
      // 音频播放页不另建原生收藏/历史，保持与小程序详情记录单一真源。
      'directSupportsFavorite': false,
      'directSupportsHistory': false,
      ..._directFavoriteRouteArguments(),
      'directInitialIndex': initialIndex,
      'directPlaylist': playlist,
    };
    if (trackResolver != null) {
      arguments['directTrackResolver'] = trackResolver;
    }
    await Get.toNamed(AppPages.musicPlayer, arguments: arguments);
  }

  ({List<HikerItem> items, int selectedIndex})? _lazyEpisodeListContext(
    HikerItem selected,
  ) {
    if (!_splitRuleModifiers(selected.url.trim()).lazy) return null;
    final selectedIndex = items.indexWhere(
      (item) =>
          identical(item, selected) ||
          (item.url == selected.url && item.title == selected.title),
    );
    if (selectedIndex < 0) return null;
    bool isCandidate(HikerItem item) {
      return item.colType == selected.colType &&
          item.title.trim().isNotEmpty &&
          _splitRuleModifiers(item.url.trim()).lazy;
    }

    var start = selectedIndex;
    var end = selectedIndex;
    while (start > 0 && isCandidate(items[start - 1])) {
      start--;
    }
    while (end + 1 < items.length && isCandidate(items[end + 1])) {
      end++;
    }
    final list = items.sublist(start, end + 1);
    return (items: list, selectedIndex: selectedIndex - start);
  }

  Future<HikerPlaybackEntry?> _resolveLazyPlaybackEntry(
    HikerItem item, {
    required bool expectAudio,
  }) async {
    final parts = _splitRuleModifiers(item.url.trim());
    final code = parts.ruleCode;
    if (!expectAudio && (code == null || runtime.isQjsPluginReady)) {
      // 883 视频播放器切集解析显示短暂提示，音乐模式不显示全局加载弹窗；
      // QJS 已确定不可用时直接展示页面阻断态，不提前闪一下解析 Toast。
      showHikerToast('动态解析中...');
    }
    if (code == null) {
      final parsed = HikerPlaybackTarget.parseMediaEntry(item.url);
      return parsed == null
          ? null
          : HikerPlaybackEntry(
              name: item.title,
              url: _normalizePlaybackUrl(parsed.url),
              headers: parsed.headers,
            );
    }
    final codeRule = HikerRule(
      raw: {
        ...rule.raw,
        'displayName': item.title,
        'detail_find_rule': code,
        'detail_col_type': rule.detailColType,
      },
    );
    final result = await _runLazyRule(
      codeRule,
      baseUrl: parts.baseUrl,
      itemParams: item.extra.raw,
    );
    if (result.error != null) {
      _showRuntimeErrorToast(result.error!);
      return null;
    }
    final rawTarget = result.rawResult;
    var target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget is String
        ? rawTarget.trim()
        : '';
    final webRuleTarget = _parseWebRuleTarget(target);
    if (webRuleTarget != null) {
      final resolved = await _resolveWebRuleTarget(
        webRuleTarget,
        item.extra.raw,
        showFeedback: false,
      );
      if (resolved == null) {
        showHikerToast('当前剧集动态解析失败');
        return null;
      }
      target = resolved;
    }
    if (target.startsWith('toast://') || target.startsWith('error:')) {
      final message = target.replaceFirst(RegExp(r'^(?:toast|error)://'), '');
      showHikerToast(message.isEmpty ? '获取播放地址失败' : message);
      return null;
    }
    final playbackTarget = HikerPlaybackTarget.parse(target);
    HikerPlaybackEntry? parsed;
    if (!playbackTarget.isEmpty) {
      for (final entry in playbackTarget.entries) {
        final matches = expectAudio
            ? _looksLikeAudioMedia(entry.url)
            : _looksLikeDirectMedia(entry.url) &&
                  !_looksLikeAudioMedia(entry.url);
        if (matches) {
          parsed = entry;
          break;
        }
      }
      parsed ??= playbackTarget.entries.first;
    } else {
      parsed = HikerPlaybackTarget.parseMediaEntry(target);
    }
    final isAudio =
        parsed != null &&
        (parsed.url.isNotEmpty &&
            (_looksLikeAudioMedia(parsed.url) ||
                target.toLowerCase().contains('#ismusic=true#')));
    final isVideo =
        parsed != null &&
        parsed.url.isNotEmpty &&
        !isAudio &&
        (_looksLikeDirectMedia(target) || _looksLikeDirectMedia(parsed.url));
    if (parsed == null || (expectAudio ? !isAudio : !isVideo)) {
      showHikerToast(expectAudio ? '当前剧集没有返回音频地址' : '当前剧集没有返回视频地址');
      return null;
    }
    return HikerPlaybackEntry(
      name: item.title,
      url: _normalizePlaybackUrl(parsed.url),
      headers: parsed.headers,
    );
  }

  String _descriptionText() {
    return items
        .where(
          (item) => item.colType == 'long_text' || item.colType == 'rich_text',
        )
        .map((item) => item.content.isEmpty ? item.title : item.content)
        .where((value) => value.trim().isNotEmpty)
        .join('\n');
  }

  String _playbackArtwork() {
    for (final value in [pagePic.value, _pendingMediaArtwork ?? '']) {
      final raw = value.trim();
      if (raw.isEmpty || raw == '*') continue;
      final spec = HikerImageSpec.parse(
        raw,
        fallbackReferer: _pageImageReferer,
        fallbackUserAgent: _imageUserAgent,
      );
      if (spec.url.isNotEmpty) return spec.url;
    }
    return '';
  }

  Future<void> _executeLazyRule(
    HikerRule codeRule, {
    required String baseUrl,
    required String itemTitle,
    HikerUrlFlags? flags,
    Map<String, dynamic> itemParams = const {},
    bool rememberCurrent = true,
    bool recordContentVisit = true,
    bool persistHistory = true,
  }) async {
    final showLoading = flags?.noLoading != true;
    final previousOverlayEnabled = loadingOverlayEnabled.value;
    if (showLoading) {
      loadingMessage.value = '动态解析中...';
      // 883 ArticleListFragment.dealLazyRule 默认显示 XPopup loading；
      // 只有链接显式带 #noLoading# 才跳过。剧集解析、线路切换和普通
      // 原位操作都走这里，不能只把 loading 置真却关闭唯一可见的遮罩。
      loadingOverlayEnabled.value = true;
      loading.value = true;
    }
    try {
      await _executeLazyRuleCore(
        codeRule,
        baseUrl: baseUrl,
        itemTitle: itemTitle,
        flags: flags,
        itemParams: itemParams,
        rememberCurrent: rememberCurrent,
        recordContentVisit: recordContentVisit,
        persistHistory: persistHistory,
      );
    } finally {
      if (showLoading) {
        loading.value = false;
        loadingOverlayEnabled.value = previousOverlayEnabled;
      }
    }
  }

  Future<void> _executeLazyRuleCore(
    HikerRule codeRule, {
    required String baseUrl,
    required String itemTitle,
    HikerUrlFlags? flags,
    Map<String, dynamic> itemParams = const {},
    bool rememberCurrent = true,
    bool recordContentVisit = true,
    bool persistHistory = true,
  }) async {
    final previousItems = List<HikerItem>.of(items);
    final result = await _runLazyRule(
      codeRule,
      baseUrl: baseUrl,
      itemParams: itemParams,
    );
    if (result.error != null) {
      lastActionError.value = result.error!;
      _showRuntimeErrorToast(result.error!);
      final progressiveFallback = _takeProgressiveFallback();
      if (progressiveFallback != null) {
        items.assignAll(progressiveFallback);
      }
      ruleLoading.value = false;
      return;
    }
    final itemsMutated = result.itemsMutated;
    final itemsChanged =
        itemsMutated && !_sameItemLists(previousItems, result.items);
    final pageMetaChanged =
        result.pageTitle.trim().isNotEmpty || result.pagePic.trim().isNotEmpty;
    if (itemsChanged || pageMetaChanged) {
      // Hiker 的 @lazyRule 可以直接更新当前页的线路、剧集等列表项。
      // 这类规则通常返回 hiker://empty，不能把空返回值当成刷新或跳转。
      _applyResult(
        result,
        _activeRule ?? codeRule,
        pageRule,
        currentUrl,
        append: false,
      );
    }
    final rawTarget = result.rawResult;
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget is String
        ? rawTarget.trim()
        : result.resultSet && (rawTarget is Map || rawTarget is List)
        ? 'x5Play://${jsonEncode(rawTarget)}'
        : '';
    lastActionTarget.value = target;
    if (result.refreshRequested) {
      var refreshed = false;
      if (target.isNotEmpty && target != 'hiker://empty') {
        if (target.startsWith('hiker-refresh://')) {
          await _refreshPage(
            suppressLoadingOverlay: true,
            showRulePreview: result.refreshFromSelector,
          );
          refreshed = true;
        } else {
          await openUrl(
            target,
            itemTitle: itemTitle,
            itemParams: itemParams,
          );
          refreshed = target.startsWith('hiker-refresh://');
        }
      }
      if (!refreshed) {
        await _refreshPage(
          suppressLoadingOverlay: true,
          showRulePreview: result.refreshFromSelector,
        );
      }
      return;
    }
    if (target.isEmpty || target == 'hiker://empty') {
      // 空返回就是一次原位操作（如切线路/切排序/弹 toast）；海阔不会
      // 因此刷新页面，更不会把详情页退回网页嗅探。
      return;
    }
    if (target.startsWith('error:') || _looksLikeUnresolvedRule(target)) {
      final message = target.startsWith('error:')
          ? target.substring('error:'.length).trim()
          : '动态解析没有返回可播放直链';
      lastActionError.value = message;
      showHikerToast(message);
      return;
    }
    if (target.startsWith('toast://')) {
      final message = target.substring('toast://'.length).trim();
      showHikerToast(message.isEmpty ? '操作没有返回结果' : message);
      return;
    }
    // 883 lazyRule 可直接返回带 #isVideo/#isMusic 标记或媒体扩展名的地址。
    // 这类结果是播放目标，不是新的网页或详情规则；不能再次交给 detail_find_rule。
    final playbackTarget = HikerPlaybackTarget.parse(target);
    if (!playbackTarget.isEmpty) {
      await _openPlaybackEntries(playbackTarget.entries, itemTitle);
      return;
    }
    final media = HikerPlaybackTarget.parseMediaEntry(target);
    final normalizedTarget = target.toLowerCase();
    final forcedAudio = normalizedTarget.contains('#ismusic=true#');
    final forcedVideo = normalizedTarget.contains('#isvideo=true#');
    if (media != null &&
        (forcedAudio ||
            forcedVideo ||
            _looksLikeAudioMedia(media.url) ||
            _looksLikeDirectMedia(media.url))) {
      if (forcedAudio || _looksLikeAudioMedia(media.url)) {
        await _openAudioEntries(
          [
            HikerPlaybackEntry(
              name: itemTitle.isEmpty ? '小程序音乐' : itemTitle,
              url: _normalizePlaybackUrl(media.url),
              headers: media.headers,
            ),
          ],
          itemTitle,
        );
      } else {
        await _openPlaybackEntries(
          [
            HikerPlaybackEntry(
              name: itemTitle.isEmpty ? '小程序视频' : itemTitle,
              url: _normalizePlaybackUrl(media.url),
              headers: media.headers,
            ),
          ],
          itemTitle,
        );
      }
      return;
    }
    await openUrl(
      target,
      itemTitle: itemTitle,
      itemParams: itemParams,
      rememberCurrent: rememberCurrent,
      recordContentVisit: recordContentVisit,
      persistHistory: persistHistory,
    );
  }

  Future<HikerExecutionResult> _runLazyRule(
    HikerRule codeRule, {
    required String baseUrl,
    Map<String, dynamic> itemParams = const {},
    String pageUrlOverride = '',
  }) {
    final lazyCode = codeRule.detailFindRule.trim();
    final isJsLazy = HikerLazyRuleScript.isJavaScript(lazyCode);
    final pageUrl = pageUrlOverride.trim().isNotEmpty
        ? pageUrlOverride.trim()
        : _lazyRulePageUrl();
    String? scriptOverride;
    if (!isJsLazy) {
      final documentUrl = _lazyRuleDocumentUrl(baseUrl, pageUrl);
      final parseBase = _lazyRuleParseBase(baseUrl, pageUrl);
      scriptOverride = HikerLazyRuleScript.selector(
        selectorRule: lazyCode,
        documentUrl: documentUrl,
        parseBase: parseBase,
        headers: _lazyRuleFetchHeaders(documentUrl),
      );
    }
    return _runRuntime(
      HikerExecutionContext(
        rule: codeRule,
        type: HikerExecutionType.eval,
        page: pageRule,
        // 883 LazyRuleParser: input 是点击项的前缀，MY_URL 是宿主当前页。
        url: pageUrl,
        pageNumber: pageNumber.value,
        keyword: keyword,
        className: className,
        classUrl: classUrl,
        areaName: areaName,
        areaUrl: areaUrl,
        yearName: yearName,
        yearUrl: yearUrl,
        sortName: sortName,
        sortUrl: sortUrl,
        params: itemParams,
        input: baseUrl,
        callbackKey: sessionKey,
        currentItems: _currentItemSnapshots(),
        scriptOverride: scriptOverride ?? codeRule.detailFindRule,
      ),
    );
  }

  String _lazyRulePageUrl() {
    return _firstValidHttpUrl([
          currentUrl,
          pageRule?.params['url']?.toString() ?? '',
          rule.url,
        ]) ??
        currentUrl.trim();
  }

  String _lazyRuleDocumentUrl(String baseUrl, String pageUrl) {
    final base = baseUrl.trim();
    if (base.startsWith('http://') || base.startsWith('https://')) {
      return base;
    }
    return _firstValidHttpUrl([base]) ?? pageUrl;
  }

  String _lazyRuleParseBase(String baseUrl, String pageUrl) {
    final base = baseUrl.trim();
    if (base.startsWith('http://') || base.startsWith('https://')) {
      return base;
    }
    return _firstValidHttpUrl([base]) ?? pageUrl;
  }

  Map<String, String> _lazyRuleFetchHeaders(String documentUrl) {
    final request = HikerUrlCodec.parseRequest(documentUrl);
    final headers = <String, String>{...request.headers};
    if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      final userAgent = _playbackUserAgent;
      if (userAgent != null) headers['User-Agent'] = userAgent;
    }
    return headers;
  }

  ({String url, String code})? _parseWebRuleTarget(String raw) {
    final value = raw.trim();
    final lower = value.toLowerCase();
    final prefix = lower.startsWith('x5rule://')
        ? value.substring(0, 'x5Rule://'.length)
        : lower.startsWith('webrule://')
        ? value.substring(0, 'webRule://'.length)
        : null;
    if (prefix == null) return null;
    final payload = value.substring(prefix.length);
    final separator = payload.indexOf('@');
    if (separator <= 0 || separator >= payload.length - 1) return null;
    final url = payload.substring(0, separator).trim();
    final code = payload.substring(separator + 1).trim();
    if (url.isEmpty || code.isEmpty) return null;
    return (url: url, code: code);
  }

  Future<String?> _resolveWebRuleTarget(
    ({String url, String code}) target,
    Map<String, dynamic> extra, {
    HikerUrlFlags? flags,
    bool showFeedback = true,
  }) async {
    final itemExtra = HikerItemExtra(extra);
    final headers = <String, String>{...itemExtra.headers};
    if (itemExtra.referer.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'referer')) {
      headers['Referer'] = itemExtra.referer;
    }
    final userAgent = itemExtra.ua.trim().isNotEmpty
        ? itemExtra.ua.trim()
        : _playbackUserAgent;
    final initScript = itemExtra.js;
    final injectAtDocumentStart = itemExtra.jsLoadingInject;
    if (showFeedback && flags?.noLoading != true) {
      loadingMessage.value = '动态解析中...';
    }
    try {
      var current = target;
      for (var depth = 0; depth < 4; depth++) {
        final executor = webRuleExecutor;
        final result = executor == null
            ? await HikerWebViewRunner.executeRule(
                current.url,
                current.code,
                headers: headers,
                userAgent: userAgent,
                initScript: initScript,
                injectAtDocumentStart: injectAtDocumentStart,
              )
            : await executor(
                current.url,
                current.code,
                headers,
                userAgent,
                initScript,
                injectAtDocumentStart,
              );
        final value = result.trim();
        if (value.isEmpty) return null;
        final nested = _parseWebRuleTarget(value);
        if (nested == null) return value;
        current = nested;
      }
      lastActionError.value = '动态解析嵌套层级过深';
      return null;
    } catch (error) {
      lastActionError.value = '动态解析失败';
      debugPrint('[Hiker] webRule parse failed: $error');
      return null;
    }
  }

  Future<void> _openWebViewFallback(
    String fallbackSource,
    String itemTitle, {
    HikerUrlFlags? flags,
    String failureMessage = '',
    bool persistHistory = true,
  }) async {
    final parsedSource = HikerUrlFlags.parse(fallbackSource);
    final sourceFlags = flags ?? parsedSource;
    final request = HikerUrlCodec.parseRequest(parsedSource.cleanUrl);
    final fallbackUrl = _validHttpUrl(request.url);
    if (fallbackUrl == null) {
      showHikerToast(
        failureMessage.isEmpty ? '内置播放解析失败，未获取到真实网页地址' : failureMessage,
      );
      return;
    }
    if (!sourceFlags.noLoading) {
      loadingMessage.value = '正在网页中嗅探真实播放地址';
    }
    HikerSniffedMedia? sniffed;
    final sniffTimeout = Duration(
      seconds: Platform.isAndroid || Platform.isIOS ? 20 : 12,
    );
    final sniffer = mediaSniffer;
    sniffed = sniffer == null
        ? await HikerWebViewRunner.sniffMedia(
            HikerUrlCodec.requestUrlWithoutFragment(fallbackUrl),
            headers: request.headers,
            userAgent: _playbackUserAgent,
            timeout: sniffTimeout,
          )
        : await sniffer(
            HikerUrlCodec.requestUrlWithoutFragment(fallbackUrl),
            request.headers,
            _playbackUserAgent,
            sniffTimeout,
          );
    if (sniffed != null) {
      showHikerToast('已嗅探到真实播放地址');
      await _openPlaybackEntries(
        [
          HikerPlaybackEntry(
            name: '网页嗅探',
            url: sniffed.url,
            headers: sniffed.headers,
          ),
        ],
        itemTitle,
      );
      return;
    }
    showHikerToast('未嗅探到直链，已打开网页播放');
    await _rememberContentVisit(
      url: HikerUrlCodec.requestUrlWithoutFragment(fallbackUrl),
      title: itemTitle.isEmpty ? fallbackUrl : itemTitle,
      kind: HikerContentRecordKind.webView,
      params: <String, dynamic>{
        'extra': <String, dynamic>{
          'headers': request.headers,
          'ua': _hikerWebViewUserAgent,
        },
      },
      flags: sourceFlags,
      persistHistory: persistHistory,
    );
    await Get.toNamed(
      AppPages.webview,
      arguments: {
        'url': HikerUrlCodec.requestUrlWithoutFragment(fallbackUrl),
        'title': itemTitle.isEmpty ? '小程序播放' : itemTitle,
        'autoSniffMedia': true,
        'fullscreen': sourceFlags.immersivePage,
        'headers': request.headers,
        'userAgent': _hikerWebViewUserAgent,
      },
    );
  }

  Future<void> _openGallery(
    List<String> urls,
    String title,
    int initialIndex,
  ) async {
    final sources = <SourceModel>[];
    final seen = <String>{};
    for (final value in urls) {
      final spec = HikerImageSpec.parse(
        value,
        fallbackReferer: _pageImageReferer,
        fallbackUserAgent: _imageUserAgent,
      );
      if (spec.url.isEmpty || !seen.add(spec.url)) continue;
      sources.add(
        SourceModel(
          url: spec.url,
          headers: spec.headers.isEmpty ? null : spec.headers,
        ),
      );
    }
    if (sources.isEmpty) return;
    final index = initialIndex.clamp(0, sources.length - 1).toInt();
    final launcher = galleryLauncher;
    if (launcher != null) {
      await launcher(sources, index);
      return;
    }
    await Get.to(
      () => GalleryViewer(
        quality: 90,
        sources: sources,
        initIndex: index,
      ),
    );
  }

  Future<void> _openPictureReader(List<String> urls, String title) async {
    final images = _resolvedPictureImages(urls);
    if (images.isEmpty) return;
    final chapterContext = _pendingPictureChapters;
    final chapterItems = chapterContext == null
        ? const <HikerItem>[]
        : List<HikerItem>.of(chapterContext.chapters);
    final hasChapters = chapterItems.length > 1;
    final readerTitle = hasChapters && this.title.value.trim().isNotEmpty
        ? this.title.value.trim()
        : title;
    await Get.toNamed(
      AppPages.mangaReader,
      arguments: {
        'vodId': 'hiker_pictures_${DateTime.now().microsecondsSinceEpoch}',
        'vodName': readerTitle.isEmpty ? '图片阅读' : readerTitle,
        'episodes': const <Map<String, String>>[],
        'initialChapter': hasChapters ? chapterContext!.selectedIndex : 0,
        'sourceName': '小程序',
        'directImages': images,
        ..._directFavoriteRouteArguments(),
        if (hasChapters) ...{
          'directChapters': [
            for (final chapter in chapterItems)
              {'name': chapter.title, 'url': chapter.url},
          ],
          'directChapterLoader': (int index) =>
              _resolvePictureChapterImages(chapterItems[index]),
        },
      },
    );
  }

  List<Map<String, dynamic>> _resolvedPictureImages(Iterable<String> urls) {
    final images = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final value in urls) {
      final spec = HikerImageSpec.parse(
        value,
        fallbackReferer: _pageImageReferer,
        fallbackUserAgent: _imageUserAgent,
      );
      if (spec.url.isEmpty || !seen.add(spec.url)) continue;
      images.add({'url': spec.url, 'headers': spec.headers});
    }
    return images;
  }

  ({List<HikerItem> chapters, int selectedIndex})? _pictureChapterContext(
    HikerItem selected,
  ) {
    if (selected.colType != 'text_1') return null;
    final chapters = <HikerItem>[];
    var selectedIndex = -1;
    for (final candidate in items) {
      if (candidate.colType != 'text_1') continue;
      final parts = _splitRuleModifiers(candidate.url.trim());
      if (!parts.lazy) continue;
      if (identical(candidate, selected) ||
          (candidate.url == selected.url &&
              candidate.title == selected.title)) {
        selectedIndex = chapters.length;
      }
      chapters.add(candidate);
    }
    if (chapters.length < 2 || selectedIndex < 0) return null;
    return (chapters: chapters, selectedIndex: selectedIndex);
  }

  Future<List<Map<String, dynamic>>> _resolvePictureChapterImages(
    HikerItem chapter,
  ) async {
    final parts = _splitRuleModifiers(chapter.url.trim());
    final code = parts.ruleCode;
    if (code == null) {
      return _resolvedPictureImages([
        if (chapter.url.toLowerCase().startsWith('pics://'))
          ...hikerPictureUrls(chapter.url)
        else
          chapter.url,
      ]);
    }
    final codeRule = HikerRule(
      raw: {
        ...rule.raw,
        'displayName': chapter.title,
        'detail_find_rule': code,
        'detail_col_type': rule.detailColType,
      },
    );
    final result = await _runLazyRule(
      codeRule,
      baseUrl: parts.baseUrl,
      itemParams: chapter.extra.raw,
    );
    if (result.error != null) throw StateError(result.error!);
    final rawTarget = result.rawResult;
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget is String
        ? rawTarget.trim()
        : '';
    if (target.startsWith('toast://') || target.startsWith('error:')) {
      final message = target.replaceFirst(RegExp(r'^(?:toast|error)://'), '');
      throw StateError(message.isEmpty ? '当前章节解析失败' : message);
    }
    if (target.toLowerCase().startsWith('pics://')) {
      return _resolvedPictureImages(hikerPictureUrls(target));
    }
    final imageUrl = HikerImageSpec.parse(
      target,
      fallbackReferer: _pageImageReferer,
    ).url;
    if (_looksLikeDirectImage(imageUrl)) {
      return _resolvedPictureImages([target]);
    }
    throw StateError('当前章节没有返回图片组');
  }

  String get _pageImageReferer {
    for (final value in [currentUrl, rule.url]) {
      final uri = Uri.tryParse(value.trim());
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.hasAuthority) {
        return value.trim();
      }
    }
    return '';
  }

  String get _imageUserAgent {
    // 883 GlideUtil 使用解析后的全局图片 UA；规则里的 mobile/pc 只是语义标记。
    return HikerScriptBuilder.mobileUa;
  }

  ({List<String> images, int initialIndex}) _currentPictureSelection(
    HikerItem selected, {
    String fallback = '',
  }) {
    final fallbackSpec = HikerImageSpec.parse(
      fallback,
      fallbackReferer: _pageImageReferer,
      fallbackUserAgent: _imageUserAgent,
    );
    String normalizedUrl(String value) {
      return HikerImageSpec.parse(
        value,
        fallbackReferer: _pageImageReferer,
        fallbackUserAgent: _imageUserAgent,
      ).url;
    }

    String pictureValue(HikerItem item) {
      final rawTarget = item.url.trim();
      final rawPicture = item.pic.trim();
      final picture = normalizedUrl(rawPicture);
      final hasPicture =
          _looksLikeDirectImage(rawPicture) || _looksLikeDirectImage(picture);
      if (rawTarget.toLowerCase().startsWith('pics://')) {
        final entries = hikerPictureUrls(rawTarget);
        if (entries.isEmpty) return hasPicture ? rawPicture : '';
        final target = normalizedUrl(entries.first);
        if (!_looksLikeDirectImage(entries.first) &&
            !_looksLikeDirectImage(target)) {
          return hasPicture ? rawPicture : '';
        }
        // `pics://` 是动作协议，不是图片地址。优先保留 pic 上的请求头；
        // 只有两者指向同一张图片时才复用 pic，避免误取另一张图。
        return hasPicture && picture == target ? rawPicture : entries.first;
      }
      if (_looksLikeDirectImage(rawTarget) ||
          _looksLikeDirectImage(normalizedUrl(rawTarget))) {
        return rawTarget;
      }
      return hasPicture ? rawPicture : '';
    }

    bool isPicture(HikerItem item) {
      return pictureValue(item).isNotEmpty;
    }

    final selectedValue = pictureValue(selected);
    final selectedUrl = normalizedUrl(selectedValue);
    if (selectedValue.isEmpty ||
        selectedUrl.isEmpty ||
        selectedUrl != fallbackSpec.url ||
        (!_looksLikeDirectImage(selectedValue) &&
            !_looksLikeDirectImage(selectedUrl))) {
      return (
        images:
            _looksLikeDirectImage(fallback) ||
                _looksLikeDirectImage(fallbackSpec.url)
            ? [fallback]
            : const [],
        initialIndex: 0,
      );
    }
    final selectedType = selected.colType;
    final selectedIndex = items.indexWhere((item) => identical(item, selected));
    if (selectedType.isEmpty || selectedIndex < 0) {
      return (images: [fallback], initialIndex: 0);
    }

    var start = selectedIndex;
    var end = selectedIndex;
    final inlineDetailGallery =
        isSecondaryPage &&
        (selectedType == 'pic_1_full' || selectedType == 'pic_1_center');
    if (inlineDetailGallery) {
      // 图文详情规则常按“图片 + 正文”逐段产出；分享迷还会给每个段落额外
      // 生成一个空 pic_1_full。这里只在二级详情里跨过正文与同类型空占位，
      // 把当前正文组内的图片都交给大图查看；遇到按钮、卡片、分割线等
      // 结构项立即停止，不能把页面其它区域的内容混进来。
      bool isInlineBridge(HikerItem candidate) {
        if (candidate.colType == selectedType && !isPicture(candidate)) {
          return true;
        }
        if (candidate.colType != 'rich_text' &&
            candidate.colType != 'long_text') {
          return false;
        }
        final target = candidate.url.trim().toLowerCase();
        return target.isEmpty || target == 'hiker://empty';
      }

      for (var index = selectedIndex - 1; index >= 0; index--) {
        final candidate = items[index];
        if (candidate.colType == selectedType && isPicture(candidate)) {
          start = index;
          continue;
        }
        if (isInlineBridge(candidate)) continue;
        break;
      }
      for (var index = selectedIndex + 1; index < items.length; index++) {
        final candidate = items[index];
        if (candidate.colType == selectedType && isPicture(candidate)) {
          end = index;
          continue;
        }
        if (isInlineBridge(candidate)) continue;
        break;
      }
    } else {
      // 883 ArticleListFragment 只聚合相邻同类型图片：向前最多 8 张，
      // 向后最多 15 张，遇到类型或资源边界立即停止。根页与图库列表保持
      // 这一原始边界，不扫描正文。
      for (var count = 0; start > 0 && count < 8; count++) {
        final candidate = items[start - 1];
        if (candidate.colType != selectedType || !isPicture(candidate)) break;
        start--;
      }
      for (var count = 0; end + 1 < items.length && count < 15; count++) {
        final candidate = items[end + 1];
        if (candidate.colType != selectedType || !isPicture(candidate)) break;
        end++;
      }
    }

    final values = <String>[];
    final seen = <String>{};
    var initialIndex = 0;
    void add(String value) {
      final spec = HikerImageSpec.parse(
        value,
        fallbackReferer: _pageImageReferer,
        fallbackUserAgent: _imageUserAgent,
      );
      if (spec.url.isNotEmpty &&
          (_looksLikeDirectImage(value) || _looksLikeDirectImage(spec.url))) {
        if (seen.add(spec.url)) {
          if (spec.url == selectedUrl) initialIndex = values.length;
          values.add(value);
        }
      }
    }

    for (var index = start; index <= end; index++) {
      add(pictureValue(items[index]));
    }
    return (
      images: values.isEmpty ? [fallback] : values,
      initialIndex: initialIndex,
    );
  }

  Future<void> _downloadToLibrary(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      showHikerToast('下载地址无效');
      return;
    }
    final fileName = path.basename(
      uri.pathSegments.isEmpty ? 'hiker_download' : uri.pathSegments.last,
    );
    final target = File(path.join(store.paths.downloads.path, fileName));
    final client = HttpClient();
    try {
      showOwnedHikerLoading(
        '正在下载',
        owner: _loadingOwner,
        canShow: _canShowLoading,
      );
      final request = await client.getUrl(uri);
      final response = await request.close();
      await target.parent.create(recursive: true);
      final sink = target.openWrite();
      await response.pipe(sink);
      showHikerToast('已保存到 ${target.path}');
    } catch (error) {
      showHikerToast('下载失败：$error');
    } finally {
      client.close(force: true);
      await hideHikerLoading(owner: _loadingOwner);
    }
  }

  Future<void> _sharePath(String rawPath) async {
    final file = File(rawPath);
    if (!file.existsSync()) {
      showHikerToast('文件不存在');
      return;
    }
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }

  Future<void> _openLocalPath(String rawPath) async {
    final file = File(rawPath);
    if (!file.existsSync()) {
      showHikerToast('文件不存在');
      return;
    }
    final opened = await launchUrl(
      file.uri,
      mode: LaunchMode.externalApplication,
    );
    if (!opened) showHikerToast('系统没有可打开该文件的应用');
  }

  Future<void> _showDebugData(String itemTitle) async {
    final context = Get.context;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: Text(itemTitle.isEmpty ? '小程序调试数据' : itemTitle),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert({
                'rule': rule.raw,
                'items': [for (final item in items) item.raw],
                'warnings': warnings,
                'error': error.value,
              }),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _openQrCode(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    var text = uri?.queryParameters['text']?.trim() ?? '';
    final direct = uri?.queryParameters['direct'] != '0';
    final context = Get.context;
    if (context == null) {
      showHikerToast('当前页面无法显示二维码');
      return;
    }
    if (!direct || text.isEmpty) {
      final input = await showHikerQrInputDialog(context, text);
      if (input == null) return;
      text = input;
    }
    if (text.isEmpty) {
      showHikerToast('二维码内容不能为空');
      return;
    }
    if (!context.mounted) return;
    await showHikerQrDialog(context, text);
  }

  Future<void> executeInput(HikerItem item, String value) {
    return _runQjsRetryable(
      () => _enqueueInteraction(() async {
        await _executeInput(item, value);
        inputCommitRevision.value++;
      }),
    );
  }

  Future<void> _executeInput(HikerItem item, String value) async {
    final inlineAction = _parseInlineAction(item.url.trim());
    final code =
        inlineAction?.config['js']?.toString().trim() ??
        inlineAction?.config['confirm']?.toString().trim() ??
        item.url.trim();
    if (code.isEmpty) return;
    if (inlineAction != null) {
      await _executeInlineCode(
        code,
        input: value,
        params: inlineAction.config,
        resultStartsNewPage: true,
      );
      return;
    }
    await _executeInlineCode(
      code,
      input: value,
      params: item.extra.raw,
      resultStartsNewPage: true,
    );
  }

  Future<void> executeInputChange(HikerItem item, String value) {
    return _runQjsRetryable(
      () => _enqueueInteraction(() async {
        await _executeInputChange(item, value);
      }),
    );
  }

  Future<void> _executeInputChange(HikerItem item, String value) async {
    final script = item.extra.onChange.trim();
    if (script.isEmpty) return;
    final result = await _runInlineScript(
      script,
      input: value,
      params: item.extra.raw,
    );
    // 883 ArticleListAdapter.onInputChange 只 evalJS 并忽略返回值。很多规则
    // 写成 onChange: "putMyVar('kw', input)"，宿主返回值是 null；若把 null
    // 当作 setResult 数据，会把当前页面清空成“这个页面没有返回内容”。
    // onChange 只允许通过 updateItem/deleteItem 等显式列表副作用修改页面，
    // 以及通过 refreshPage 请求刷新；普通返回值/actionUrl 一律忽略。
    if (result.error != null) {
      lastActionError.value = result.error!;
      _showRuntimeErrorToast(result.error!);
      ruleLoading.value = false;
      return;
    }
    if (result.itemsMutated) {
      _applyResult(
        result,
        _activeRule ?? rule,
        pageRule,
        currentUrl,
        append: false,
      );
    }
    if (result.refreshRequested) {
      await _refreshPage(
        suppressLoadingOverlay: true,
        showRulePreview: result.refreshFromSelector,
      );
    }
  }

  Future<void> _handleInlineAction(
    _HikerInlineAction action,
    String itemTitle,
  ) async {
    final context = Get.context;
    if (context == null) {
      showHikerToast('当前页面无法显示交互操作');
      return;
    }
    switch (action.scheme) {
      case 'input':
        final value = await showHikerInputDialog(
          context,
          title: action.config['title']?.toString().trim().isNotEmpty == true
              ? action.config['title'].toString().trim()
              : itemTitle.isEmpty
              ? '请输入'
              : itemTitle,
          initialValue: action.config['value']?.toString() ?? '',
          hint: action.config['hint']?.toString() ?? '',
          confirmText: action.config['confirmText']?.toString() ?? '确定',
        );
        if (value == null) return;
        await _executeInlineCode(
          action.config['js']?.toString() ?? '',
          input: value,
          params: action.config,
        );
        return;
      case 'select':
        final options = _inlineOptions(action.config['options']);
        if (options.isEmpty) {
          showHikerToast('选择列表为空');
          return;
        }
        final selectedIndex = await showHikerChoiceGridDialog<int>(
          context: context,
          title: action.config['title']?.toString().trim().isNotEmpty == true
              ? action.config['title'].toString().trim()
              : itemTitle.isEmpty
              ? '请选择'
              : itemTitle,
          entries: [
            for (var index = 0; index < options.length; index++)
              HikerChoiceEntry<int>(
                value: index,
                label: options[index],
                selected:
                    index ==
                    ((action.config['selectedIndex'] as num?)?.toInt() ?? -1),
              ),
          ],
        );
        if (selectedIndex == null) return;
        final value = options[selectedIndex];
        await _executeInlineCode(
          action.config['js']?.toString() ?? '',
          input: value,
          params: {
            ...action.config,
            'index': selectedIndex,
          },
        );
        return;
      case 'confirm':
        final accepted = await showHikerConfirmDialog(
          context,
          title: action.config['title']?.toString() ?? '提示',
          content: action.config['content']?.toString() ?? '',
          confirmText: action.config['confirmText']?.toString() ?? '确定',
        );
        if (!accepted) return;
        await _executeInlineCode(
          action.config['confirmJs']?.toString() ??
              action.config['confirm']?.toString() ??
              '',
          input: 'true',
          params: action.config,
        );
        return;
      default:
        showHikerToast('暂不支持交互类型：${action.scheme}');
    }
  }

  Future<void> _executeInlineCode(
    String code, {
    required String input,
    required Map<String, dynamic> params,
    bool resultStartsNewPage = false,
  }) async {
    final script = code.trim();
    if (script.isEmpty) return;
    final previousItems = List<HikerItem>.of(items);
    final result = await _runInlineScript(
      script,
      input: input,
      params: params,
    );
    if (result.error != null) {
      lastActionError.value = result.error!;
      _showRuntimeErrorToast(result.error!);
      final progressiveFallback = _takeProgressiveFallback();
      if (progressiveFallback != null) {
        items.assignAll(progressiveFallback);
      }
      ruleLoading.value = false;
      return;
    }
    final itemsChanged = !_sameItemLists(previousItems, result.items);
    final pageMetaChanged =
        result.pageTitle.trim().isNotEmpty || result.pagePic.trim().isNotEmpty;
    if (itemsChanged || pageMetaChanged) {
      var resultUrl = currentUrl;
      if (resultStartsNewPage && (itemsChanged || result.resultSet)) {
        final flags = (pageFlags.value ?? HikerUrlFlags.parse(currentUrl))
            .withoutPageLayout();
        pageFlags.value = flags;
        resultUrl = flags.source;
      }
      _applyResult(
        result,
        _activeRule ?? rule,
        pageRule,
        resultUrl,
        append: false,
      );
    }
    final rawTarget = result.rawResult is String
        ? (result.rawResult as String).trim()
        : '';
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget;
    lastActionTarget.value = target;
    var refreshed = false;
    if (target.isNotEmpty && target != 'hiker://empty') {
      if (target.startsWith('hiker-refresh://')) {
        await _refreshPage(
          suppressLoadingOverlay: true,
          showRulePreview: result.refreshFromSelector,
        );
        refreshed = true;
      } else {
        await openUrl(target);
      }
    }
    if (result.refreshRequested && !refreshed) {
      await _refreshPage(
        suppressLoadingOverlay: true,
        showRulePreview: result.refreshFromSelector,
      );
    }
  }

  Future<HikerExecutionResult> _runInlineScript(
    String script, {
    required String input,
    required Map<String, dynamic> params,
  }) {
    return _runRuntime(
      HikerExecutionContext(
        rule: _activeRule ?? rule,
        type: HikerExecutionType.eval,
        page: pageRule,
        url: currentUrl,
        pageNumber: pageNumber.value,
        keyword: keyword,
        className: className,
        classUrl: classUrl,
        areaName: areaName,
        areaUrl: areaUrl,
        yearName: yearName,
        yearUrl: yearUrl,
        sortName: sortName,
        sortUrl: sortUrl,
        params: params,
        input: input,
        callbackKey: sessionKey,
        currentItems: [
          ..._currentItemSnapshots(),
        ],
        scriptOverride: script,
      ),
    );
  }

  static bool _sameItemLists(List<HikerItem> left, List<HikerItem> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (_itemFingerprint(left[index]) != _itemFingerprint(right[index])) {
        return false;
      }
    }
    return true;
  }

  List<Map<String, dynamic>> _currentItemSnapshots() {
    return [
      for (final item in items)
        <String, dynamic>{
          ...item.raw,
          'extra': <String, dynamic>{...item.extra.raw},
        },
    ];
  }

  /// 打开当前小程序的网站首页（而不是应用工作台）。
  ///
  /// 海阔 883 的“网站首页”会从规则地址提取网站根域名；对动态规则则继续
  /// 从当前页面和卡片地址寻找可用 HTTP(S) 来源。没有网页来源时给出明确
  /// 反馈，避免点击后无任何反应。
  Future<void> openWebsiteHome({String itemUrl = ''}) async {
    for (final source in [
      _activeRule?.url ?? '',
      rule.url,
      currentUrl,
      itemUrl,
    ]) {
      final homeUrl = HikerUrlCodec.websiteHomeUrl(source);
      if (homeUrl == null) continue;
      await openUrl(homeUrl, itemTitle: '网站首页');
      return;
    }
    showHikerToast('当前小程序没有可访问的网站首页');
  }

  Future<void> openWebPlayback(String payload, {String title = ''}) async {
    if (payload.trim().isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      try {
        decoded = JSON5.parse(payload);
      } on FormatException {
        decoded = null;
      }
    }
    final values = decoded is List ? decoded : [decoded];
    final entries = <HikerPlaybackEntry>[];
    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      if (value is! Map) continue;
      final rawUrl = value['url']?.toString().trim() ?? '';
      final parsed = HikerPlaybackTarget.parseMediaEntry(rawUrl);
      if (parsed == null || parsed.url.isEmpty) continue;
      final explicitHeaders = value['headers'] is Map
          ? {
              for (final entry in (value['headers'] as Map).entries)
                if (entry.value != null)
                  entry.key.toString(): entry.value.toString(),
            }
          : const <String, String>{};
      entries.add(
        HikerPlaybackEntry(
          name: value['title']?.toString().trim().isNotEmpty == true
              ? value['title'].toString().trim()
              : '线路 ${index + 1}',
          url: parsed.url,
          headers: {...parsed.headers, ...explicitHeaders},
        ),
      );
    }
    if (entries.isEmpty) {
      showHikerToast('网页播放器没有返回可播放地址');
      return;
    }
    final selected = [
      for (
        var index = 0;
        index < values.length && index < entries.length;
        index++
      )
        if (values[index] is Map && (values[index] as Map)['use'] == true)
          entries[index],
    ];
    await _openPlaybackEntries(
      selected.isEmpty ? entries : selected,
      title,
    );
  }

  Future<String?> evaluateWebUrlInterceptor(
    HikerItem item,
    String url,
  ) async {
    final source = item.extra.urlInterceptor.trim();
    if (source.isEmpty) return null;
    final trimmed = source.trim();
    final alreadyInvoked =
        trimmed.startsWith('(') && RegExp(r'\)\s*\(').hasMatch(trimmed);
    final script =
        !alreadyInvoked &&
            (trimmed.startsWith('(') ||
                trimmed.startsWith('function') ||
                trimmed.startsWith('async '))
        ? 'return ($trimmed)();'
        : trimmed;
    final context = HikerExecutionContext(
      rule: _activeRule ?? rule,
      type: HikerExecutionType.eval,
      page: pageRule,
      url: url,
      pageNumber: pageNumber.value,
      keyword: keyword,
      className: className,
      classUrl: classUrl,
      areaName: areaName,
      areaUrl: areaUrl,
      yearName: yearName,
      yearUrl: yearUrl,
      sortName: sortName,
      sortUrl: sortUrl,
      params: item.extra.raw,
      input: url,
      callbackKey: sessionKey,
      scriptOverride: script,
    );
    final result = await _runRuntime(context);
    if (result.error != null) {
      lastActionError.value = result.error!;
      return null;
    }
    if (result.actionUrl?.trim().isNotEmpty == true) {
      return result.actionUrl!.trim();
    }
    final value = result.rawResult;
    if (value == true || value?.toString().toLowerCase() == 'true') return '';
    if (value is String &&
        value.trim().isNotEmpty &&
        value.trim() != 'false' &&
        value.trim() != 'null') {
      // 883 会把非 "true" 的拦截结果交给 webView.evaluateJavascript()；
      // 规则常返回一段立即执行的桥接 JS，必须原样交给 WebView 执行，
      // 不能当作 URL 交给 openUrl，也不能误判成普通导航直接放行。
      return value.trim();
    }
    return null;
  }

  Future<void> openWebRule(String payload, {String title = ''}) async {
    if (payload.trim().isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      try {
        decoded = JSON5.parse(payload);
      } on FormatException {
        decoded = null;
      }
    }
    if (decoded is Map) {
      final target = decoded['url']?.toString().trim() ?? '';
      if (target.isNotEmpty) {
        await openUrl(
          target,
          itemTitle: title.isNotEmpty
              ? title
              : decoded['title']?.toString() ?? '',
        );
      }
    }
  }

  /// 执行内嵌网页通过 `fy_bridge_app.parseLazyRuleAsync` 提交的懒规则。
  ///
  /// 海阔 883 的 JsBridgeHolder 并不在 WebView 里模拟 `$.require`，而是把
  /// `@lazyRule=.js:...` 交回宿主 JSEngine，以网页当前地址作为 MY_URL 求值，
  /// 再把结果注入网页执行回调。微博 x5 的 `$.require('hiker://page/x5')`
  /// 正是在这个宿主环境里读取规则子页面；浏览器同步 XHR 无法访问
  /// hiker://，因此必须保留同样的宿主执行边界。
  Future<String> evaluateWebLazyRule(
    String code, {
    String baseUrl = '',
  }) async {
    final raw = code.trim();
    if (raw.isEmpty) return '';
    final parts = _splitRuleModifiers(raw);
    final lazyCode = parts.ruleCode;
    if (!parts.lazy || lazyCode == null) return raw;
    final codeRule = HikerRule(
      raw: {
        ...(_activeRule ?? rule).raw,
        'detail_find_rule': lazyCode,
      },
    );
    HikerExecutionResult result;
    try {
      result = await _runLazyRule(
        codeRule,
        baseUrl: parts.baseUrl,
        pageUrlOverride: baseUrl,
      );
    } catch (error, stackTrace) {
      debugPrint('[Hiker][webview-lazy] $error\n$stackTrace');
      return '';
    }
    if (result.error != null) {
      debugPrint('[Hiker][webview-lazy] ${result.error}');
      return '';
    }
    final action = result.actionUrl?.trim() ?? '';
    if (action.isNotEmpty) return action;
    final value = result.rawResult;
    if (value == null) return '';
    if (value is String) return value;
    try {
      return jsonEncode(value);
    } catch (_) {
      return value.toString();
    }
  }

  static bool _looksLikeHikerNovelChapterUrl(String value) {
    if (hikerNativeNovelChapterUrl(value).isNotEmpty) return true;
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static bool _isHikerNovelTurnTitle(String value) {
    final compact = hikerPlainText(
      value,
    ).replaceAll(RegExp(r'[\s【】\[\]<>《》]'), '');
    return compact.contains('上一章') ||
        compact.contains('下一章') ||
        compact.contains('上一页') ||
        compact.contains('下一页');
  }

  /// 海阔 883 用 `#readTheme#` / `#autoReader#` 标记阅读主题页。只有带该
  /// 标记的章节链接才交给通用小说阅读器；普通详情、播放器和外链都不会经过。
  Future<bool> _openHikerNovelReader({
    required String sourceUrl,
    required ({String baseUrl, String? ruleCode, bool lazy}) ruleParts,
    required String itemTitle,
    required Map<String, dynamic> itemParams,
  }) async {
    final fallbackRuleCode = ruleParts.ruleCode?.trim() ?? '';
    if (fallbackRuleCode.isEmpty) return false;
    final chapters = <HikerNovelReaderChapter>[];
    final seen = <String>{};
    for (final item in items) {
      final navigationUrl = item.url.trim();
      if (navigationUrl.isEmpty) continue;
      final itemFlags = HikerUrlFlags.parse(navigationUrl);
      if (!itemFlags.readTheme && !itemFlags.autoReader) continue;
      final parts = _splitRuleModifiers(itemFlags.cleanUrl);
      if (!_looksLikeHikerNovelChapterUrl(parts.baseUrl)) continue;
      final displayTitle = hikerPlainText(item.title).trim();
      if (_isHikerNovelTurnTitle(displayTitle)) continue;
      final id = hikerNovelChapterId(navigationUrl);
      if (id.isEmpty || !seen.add(id)) continue;
      final extraTitle = hikerPlainText(
        item.extra.raw['title']?.toString() ?? '',
      ).trim();
      chapters.add(
        HikerNovelReaderChapter(
          id: id,
          title: extraTitle.isNotEmpty ? extraTitle : displayTitle,
          navigationUrl: navigationUrl,
          params: Map<String, dynamic>.of(item.extra.raw),
        ),
      );
    }

    final clickedId = hikerNovelChapterId(sourceUrl);
    var initialIndex = chapters.indexWhere(
      (chapter) => chapter.id == clickedId,
    );
    if (initialIndex < 0) {
      chapters.insert(
        0,
        HikerNovelReaderChapter(
          id: clickedId,
          title: hikerPlainText(itemTitle).trim(),
          navigationUrl: sourceUrl,
          params: Map<String, dynamic>.of(itemParams),
        ),
      );
      initialIndex = 0;
    }

    final identitySeed = currentUrl.trim().isNotEmpty
        ? currentUrl.trim()
        : chapters[initialIndex].id;
    final bookName = title.value.trim().isNotEmpty
        ? title.value.trim()
        : rule.displayTitle;
    final source = HikerNovelReaderSource(
      bookId:
          'hiker_${Uri.encodeComponent(rule.title)}_'
          '${Uri.encodeComponent(identitySeed)}',
      bookName: bookName,
      bookCover: pagePic.value.trim() == '*' ? '' : pagePic.value.trim(),
      sourceName: rule.displayTitle,
      chapters: chapters,
      initialIndex: initialIndex,
      fallbackRuleCode: fallbackRuleCode,
      loader: _loadHikerNovelPageData,
    );
    await Get.toNamed(
      AppPages.novelReader,
      arguments: <String, dynamic>{
        'chapterSource': source,
        'vodName': bookName,
      },
    );
    return true;
  }

  Future<HikerNovelPageData> _loadHikerNovelPageData(
    HikerNovelReaderChapter chapter,
    String fallbackRuleCode,
  ) async {
    final flags = HikerUrlFlags.parse(chapter.navigationUrl);
    final parts = _splitRuleModifiers(flags.cleanUrl);
    final code = parts.ruleCode?.trim().isNotEmpty == true
        ? parts.ruleCode!.trim()
        : fallbackRuleCode;
    if (code.isEmpty) throw StateError('阅读规则缺少正文解析代码');
    final pageRule = HikerRule(
      raw: {
        ...rule.raw,
        'displayName': chapter.title,
        'detail_find_rule': code,
        'detail_col_type': 'rich_text',
      },
    );
    final params = <String, dynamic>{...chapter.params};
    if ((params['url']?.toString().trim() ?? '').isEmpty) {
      params['url'] = parts.baseUrl;
    }
    final result = await _runLazyRule(
      pageRule,
      baseUrl: parts.baseUrl,
      itemParams: params,
    );
    if (result.error != null) throw StateError(result.error!);
    final data = decodeHikerNovelPage(
      result.items,
      fallbackTitle: chapter.title,
    );
    if (data.text.trim().isEmpty) {
      throw StateError('本章正文为空或规则返回了错误页面');
    }
    return data;
  }

  Future<void> executeLongAction(
    HikerItem item,
    Map<String, dynamic> action,
  ) {
    return _runQjsRetryable(
      () => _enqueueInteraction(() async {
        await _executeLongAction(item, action);
      }),
    );
  }

  Future<void> _executeLongAction(
    HikerItem item,
    Map<String, dynamic> action,
  ) async {
    final code = action['js']?.toString().trim() ?? '';
    if (code.isEmpty) return;
    final result = await _runRuntime(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        page: pageRule,
        url: currentUrl,
        pageNumber: pageNumber.value,
        keyword: keyword,
        className: className,
        classUrl: classUrl,
        areaName: areaName,
        areaUrl: areaUrl,
        yearName: yearName,
        yearUrl: yearUrl,
        sortName: sortName,
        sortUrl: sortUrl,
        params: item.extra.raw,
        input: item.url,
        callbackKey: sessionKey,
        scriptOverride: code,
      ),
    );
    if (result.error != null) {
      lastActionError.value = result.error!;
      _showRuntimeErrorToast(result.error!);
      return;
    }
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : result.rawResult?.toString().trim() ?? '';
    lastActionTarget.value = target;
    if (target.isNotEmpty && target != 'hiker://empty') {
      await openUrl(target, itemTitle: item.title);
    }
  }

  /// 交互脚本会共享 Hiker 的全局变量，输入框 onChange 与按钮提交不能并发。
  /// 例如用户先清空明文、再点“解密”，若两个 QuickJS 任务同时完成，旧的
  /// onChange 可能在新填入的明文之后执行，把结果覆盖为空。
  Future<void> _enqueueInteraction(Future<void> Function() task) {
    final operation = _interactionTail.then<void>((_) => task());
    _interactionTail = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return operation;
  }

  Future<void> goBack() async {
    if (history.isEmpty) return;
    // 新页面采用“先进入目标空页，再异步加载”的模式；返回时使正在执行的
    // 详情请求失效，避免它完成后覆盖刚恢复的上一页。
    runGeneration++;
    _showRulePreviewForRun = false;
    showTopPageProgress.value = false;
    loading.value = false;
    ruleLoading.value = false;
    loadingNext.value = false;
    _pendingPageFlags = null;
    await runtime.emitListeners(sessionKey, 'onClose', input: currentUrl);
    runtime.clearListeners(sessionKey);
    final frame = history.removeLast();
    sessionKey = frame.sessionKey;
    pageRule = frame.page;
    _activeRule = frame.rule;
    _activeType = frame.type;
    pageFlags.value = frame.flags;
    loadingOverlayEnabled.value = !frame.flags.noLoading;
    currentUrl = frame.url;
    title.value = frame.title;
    pagePic.value = frame.pagePic;
    warnings.assignAll(frame.warnings);
    items.assignAll(frame.items);
    pageNumber.value = frame.pageNumber;
    hasNextPage.value = frame.hasNextPage;
    noMore.value = frame.noMore;
    loadingNext.value = false;
    error.value = '';
    loading.value = false;
    pageRevision.value++;
  }

  Future<void> backToHome() async {
    while (history.isNotEmpty) {
      await goBack();
    }
    await refreshPage();
  }

  Future<void> closePage() async {
    await runtime.emitListeners(sessionKey, 'onClose', input: currentUrl);
    runtime.clearListeners(sessionKey);
    for (final frame in history) {
      runtime.clearListeners(frame.sessionKey);
    }
  }

  void selectClass(String name, String url) {
    className = name;
    classUrl = url;
    _resetPaging();
    refreshPage();
  }

  void selectArea(String name, String url) {
    areaName = name;
    areaUrl = url;
    _resetPaging();
    refreshPage();
  }

  void selectYear(String name, String url) {
    yearName = name;
    yearUrl = url;
    _resetPaging();
    refreshPage();
  }

  void selectSort(String name, String url) {
    sortName = name;
    sortUrl = url;
    _resetPaging();
    refreshPage();
  }

  Future<void> loadNextPage() => _runQjsRetryable(_loadNextPage);

  Future<void> _loadNextPage() async {
    if (loading.value ||
        loadingNext.value ||
        !hasNextPage.value ||
        !_supportsPagination) {
      return;
    }
    final previousCount = items.length;
    loadingNext.value = true;
    pageNumber.value++;
    try {
      final type =
          _activeType ??
          (pageRule == null
              ? HikerExecutionType.home
              : HikerExecutionType.detail);
      // 原页面通过 `@rule` / `@lazyRule` 进入时，当前会话规则是临时规则，
      // 不是小程序根规则。883 翻页始终复用当前 ArticleListRule；若这里重新
      // 用根规则执行，歌词适配等二级页会把详情翻页误当成首页请求。
      await _executeWithRule(
        _activeRule ?? rule,
        type: type,
        url: currentUrl,
        page: pageRule,
        append: true,
        // 只有内容/分类滚动翻页由底部状态条承担反馈；搜索分页属于
        // 独立业务路径，仍保持原有页面级加载浮层。
        suppressLoadingOverlay: type != HikerExecutionType.search,
      );
      if (qjsBlockedState.value != null) {
        // 重试会重新进入 loadNextPage，先回退本次预增的页码，避免跳页。
        if (pageNumber.value > 1) pageNumber.value--;
        return;
      }
      if (items.length == previousCount || error.value.isNotEmpty) {
        hasNextPage.value = false;
      }
    } finally {
      loadingNext.value = false;
    }
  }

  Future<void> _execute({
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    bool append = false,
    bool suppressLoadingOverlay = false,
    HikerUrlFlags? flags,
    Map<String, dynamic> params = const {},
    bool showRulePreview = false,
    bool replaceVisiblePage = false,
    String transitionTitle = '',
  }) {
    return _executeWithRule(
      rule,
      type: type,
      url: url,
      page: page,
      append: append,
      suppressLoadingOverlay: suppressLoadingOverlay,
      flagsOverride: flags,
      params: params,
      showRulePreview: showRulePreview,
      replaceVisiblePage: replaceVisiblePage,
      transitionTitle: transitionTitle,
    );
  }

  Future<void> _executeWithRule(
    HikerRule executionRule, {
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    String input = '',
    bool append = false,
    bool suppressLoadingOverlay = false,
    HikerUrlFlags? flagsOverride,
    Map<String, dynamic> params = const {},
    bool showRulePreview = false,
    bool replaceVisiblePage = false,
    String transitionTitle = '',
  }) async {
    final generation = ++runGeneration;
    _showRulePreviewForRun = showRulePreview;
    final progressiveFallback = _takeProgressiveFallback();
    if (progressiveFallback != null && !replaceVisiblePage) {
      items.assignAll(progressiveFallback);
    }
    ruleLoading.value = false;
    final flags = flagsOverride ?? HikerUrlFlags.parse(url);
    if (!append) _pendingPageFlags = flags;
    if (!append) _activeParams = Map<String, dynamic>.unmodifiable(params);
    // 宿主自动请求不再弹中央模态框；海阔的默认列表请求由顶部细进度条
    // 接管。中央 loading 只保留给脚本显式 showLoading 等独立通道。
    loadingOverlayEnabled.value = false;
    // 对齐海阔 ArticleListFragment.loading(true)：首屏、下拉刷新、分类
    // refreshPage、进入详情等 page==1 的列表请求在内容区顶部显示横向细
    // 进度条。翻页 append 不走这条反馈；规则提交了中间快照或允许消费的
    // setPreResult 到位后由规则内容接管（例如 Loading.gif），避免叠加。
    showTopPageProgress.value =
        !append &&
        pageNumber.value == 1 &&
        (type == HikerExecutionType.home ||
            type == HikerExecutionType.search ||
            type == HikerExecutionType.detail);
    _activeRule = executionRule;
    _activeType = type;
    if (replaceVisiblePage) {
      // 对齐海阔卡片点击：普通详情和 hiker://page 子页先启动目标页面，
      // 再在目标页内等待数据。旧页已由 _rememberCurrent 保存到返回栈，
      // 这里只切换可见状态，不修改加载反馈或最终结果写入逻辑。
      pageRule = page;
      currentUrl = url;
      items.clear();
      pagePic.value = '';
      warnings.clear();
      final nextTitle = transitionTitle.trim();
      if (nextTitle.isNotEmpty) {
        title.value = nextTitle;
      } else if (page != null && page.name.trim().isNotEmpty) {
        title.value = page.name.trim();
      }
    }
    if (!append) {
      // 沉浸式/全屏等页面标志属于目标页面布局的一部分，必须在请求开始的
      // 同一帧生效。若等最终结果才从 _pendingPageFlags 写入，详情加载帧
      // 会先套用上一页的普通操作栏，数据返回后才突然隐藏，产生闪栏。
      // pageFlags 是响应式状态，外层工作区 Tab 栏也会同步立即让位。
      pageFlags.value = flags;
    }
    loading.value = true;
    loadingMessage.value = '加载中...';
    error.value = '';
    qjsBlockedState.value = null;
    try {
      final skipPreRule =
          flags.has('#noPre#') || executionRule.url.contains('#noPre#');
      if (_shouldRunPreRule(
        executionRule,
        type,
        page,
        skipPreRule: skipPreRule,
      )) {
        final preResult = await _runRuntime(
          _buildExecutionContext(
            executionRule,
            type: HikerExecutionType.preHome,
            url: url,
            page: page,
            params: params,
          ),
        );
        if (generation != runGeneration) return;
        if (preResult.error != null) {
          _pendingPageFlags = null;
          error.value = preResult.error!;
          warnings.assignAll(preResult.warnings);
          return;
        }
      }
      var result = await _runRuntime(
        _buildExecutionContext(
          executionRule,
          type: type,
          url: url,
          page: page,
          input: input,
          params: params,
          // 883 的 hiker://page 临时规则与父 preRule 在同一个 JSEngine 里
          // 执行，preRule 顶部声明的函数/变量对页面正文可见。源影每次
          // runtime.execute 都是独立 JS 实例，因此子页首屏需把 preRule
          // 与正文合并到同一次执行；公共插件导入仍由 Hikerurl.goPreRule
          // 在正文之前完成，避免声明丢失或只依赖“未定义”异常回退。
          includePreRule: page != null && !skipPreRule,
        ),
      );
      if (generation != runGeneration) return;
      if (_shouldRetryWithInlinePreRule(
        executionRule,
        type,
        page,
        result,
        skipPreRule: skipPreRule,
      )) {
        debugPrint('[Hiker] preRule 独立执行成功，但主规则引用其声明；启用兼容合并回退');
        result = await _runRuntime(
          _buildExecutionContext(
            executionRule,
            type: type,
            url: url,
            page: page,
            input: input,
            params: params,
            includePreRule: true,
          ),
        );
        if (generation != runGeneration) return;
      }
      final rawTarget = result.rawResult;
      final fallbackTarget = rawTarget is String ? rawTarget.trim() : '';
      if (result.items.isEmpty &&
          result.actionUrl?.trim().isEmpty != false &&
          _looksLikeActionTarget(fallbackTarget)) {
        await openUrl(fallbackTarget);
        return;
      }
      _applyResult(result, executionRule, page, url, append: append);
      final actionUrl = result.actionUrl?.trim() ?? '';
      if (actionUrl.isNotEmpty) {
        Future<void>.microtask(() async {
          if (generation == runGeneration) {
            await openUrl(actionUrl);
          }
        });
      }
    } catch (caught) {
      if (generation != runGeneration) return;
      final pendingFallback = _takeProgressiveFallback();
      if (pendingFallback != null) {
        items.assignAll(pendingFallback);
      }
      _pendingPageFlags = null;
      error.value = caught.toString();
    } finally {
      if (generation == runGeneration) {
        _showRulePreviewForRun = false;
        loading.value = false;
        ruleLoading.value = false;
        showTopPageProgress.value = false;
      }
    }
  }

  HikerExecutionContext _buildExecutionContext(
    HikerRule executionRule, {
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    String input = '',
    bool includePreRule = false,
    Map<String, dynamic> params = const {},
  }) {
    return HikerExecutionContext(
      rule: executionRule,
      type: type,
      page: page,
      url: url,
      pageNumber: pageNumber.value,
      keyword: keyword,
      className: className,
      classUrl: classUrl,
      areaName: areaName,
      areaUrl: areaUrl,
      yearName: yearName,
      yearUrl: yearUrl,
      sortName: sortName,
      sortUrl: sortUrl,
      params: params,
      input: input,
      callbackKey: sessionKey,
      includePreRule: includePreRule,
    );
  }

  bool _shouldRunPreRule(
    HikerRule executionRule,
    HikerExecutionType type,
    HikerPageRule? page, {
    bool skipPreRule = false,
  }) {
    return pageNumber.value == 1 &&
        type == HikerExecutionType.home &&
        page == null &&
        !skipPreRule &&
        executionRule.preRule.trim().isNotEmpty &&
        !executionRule.url.contains('#noPre#');
  }

  static bool _shouldRetryWithInlinePreRule(
    HikerRule executionRule,
    HikerExecutionType type,
    HikerPageRule? page,
    HikerExecutionResult result, {
    bool skipPreRule = false,
  }) {
    if (type != HikerExecutionType.home ||
        page != null ||
        skipPreRule ||
        result.error == null ||
        executionRule.preRule.trim().isEmpty ||
        executionRule.url.contains('#noPre#')) {
      return false;
    }
    final error = result.error!;
    if (!RegExp(
      r'(?:ReferenceError|[A-Za-z_$][\w$]*\s+is not defined|not defined|undefined variable)',
      caseSensitive: false,
    ).hasMatch(error)) {
      return false;
    }
    return RegExp(
      r'\b(?:function|class|var|let|const)\b',
    ).hasMatch(executionRule.preRule);
  }

  void _applyResult(
    HikerExecutionResult result,
    HikerRule executionRule,
    HikerPageRule? page,
    String url, {
    required bool append,
  }) {
    final progressiveFallback = _takeProgressiveFallback();
    warnings.assignAll(result.warnings);
    pageRule = page;
    currentUrl = url;
    ruleTitleFallback(executionRule);
    if (result.pageTitle.isNotEmpty) title.value = result.pageTitle;
    if (result.pagePic.isNotEmpty) pagePic.value = result.pagePic;
    if (result.error != null) {
      _pendingPageFlags = null;
      error.value = result.error!;
      if (progressiveFallback != null) {
        items.assignAll(progressiveFallback);
      }
      return;
    }
    if (!append && _pendingPageFlags != null) {
      pageFlags.value = _pendingPageFlags;
      _pendingPageFlags = null;
    }
    final pageColType = page?.colType.trim() ?? '';
    final detailColType = executionRule.detailColType.trim();
    final effectiveColType =
        _activeType == HikerExecutionType.detail &&
            detailColType.isNotEmpty &&
            detailColType != '*'
        ? detailColType
        : executionRule.colType.trim();
    final fallbackColType = pageColType.isNotEmpty && pageColType != '*'
        ? pageColType
        : effectiveColType.isNotEmpty
        ? effectiveColType
        : 'movie_3';
    final normalizedItems = [
      for (final item in result.items)
        _preferNativeDetailHeader(
          _resolveItemUrls(
            item.withDefaultColType(fallbackColType),
            url,
          ),
        ),
    ];
    final detailItems = _activeType == HikerExecutionType.detail
        ? hikerNormalizeDetailHeaderItems(normalizedItems)
        : normalizedItems;
    if (result.rawResult is String && result.items.isEmpty) {
      items.assignAll([
        HikerItem(
          raw: {
            'title': result.rawResult,
            'col_type': 'long_text',
          },
        ),
      ]);
    } else if (append) {
      final existing = items.map(_itemFingerprint).toSet();
      final additions = [
        for (final item in detailItems)
          if (existing.add(_itemFingerprint(item))) item,
      ];
      if (detailItems.isNotEmpty && additions.isEmpty) {
        hasNextPage.value = false;
        noMore.value = true;
        return;
      }
      items.addAll(additions);
    } else {
      items.assignAll(detailItems);
    }
    if (append) {
      if (detailItems.isEmpty) {
        hasNextPage.value = false;
        noMore.value = true;
      }
    } else {
      hasNextPage.value = _supportsPagination;
      noMore.value = false;
      pageRevision.value++;
    }
  }

  Object? _handleProgressiveResult(
    Object? value,
    HikerExecutionContext context,
  ) {
    // 规则里的 setPreResult 是通用渐进结果，不代表这次刷新来自切源。
    // 普通分类刷新（包括根首页分类与 hiker://page 子页）都保留旧数据直到
    // 最终 setResult；只有首屏、主动刷新及 hikerPop / showSelectOptions
    // 选源回调等明确允许预览的运行才消费临时 loading。
    return _applyProgressiveItems(value, context);
  }

  Object? _handleResultSnapshot(
    Object? value,
    HikerExecutionContext context,
  ) {
    // setResult 与 setPreResult 不同：它是规则真正开始提交列表页结果。
    // 海阔在第一次 setResult 时就刷新界面，爱看随后同步请求并用
    // deleteItem/addItemAfter 原地换成最终内容。这里只对首屏的列表请求
    // 转发快照；翻页 append、lazyRule 的 eval 更新不走这条通道。
    final isListRequest =
        context.type == HikerExecutionType.home ||
        context.type == HikerExecutionType.search ||
        context.type == HikerExecutionType.detail;
    if (!isListRequest || context.pageNumber != 1) return null;
    return _applyProgressiveItems(value, context, fromResultSnapshot: true);
  }

  Object? _applyProgressiveItems(
    Object? value,
    HikerExecutionContext context, {
    bool fromResultSnapshot = false,
  }) {
    if (context.callbackKey.trim() != sessionKey) return null;
    if (!fromResultSnapshot &&
        (context.page != null || !_showRulePreviewForRun)) {
      return null;
    }
    final raw = value is Map && value.containsKey('data')
        ? value['data']
        : value;
    final parsed = HikerItem.parseMany(raw);
    if (parsed.isEmpty) return null;
    if (_progressiveFallbackItems == null) {
      _progressiveFallbackItems = List<HikerItem>.of(items);
      progressivePreviewRevision.value++;
    }
    final executionRule = context.rule;
    final pageColType = context.page?.colType.trim() ?? '';
    final detailColType = executionRule.detailColType.trim();
    final effectiveColType =
        context.type == HikerExecutionType.detail &&
            detailColType.isNotEmpty &&
            detailColType != '*'
        ? detailColType
        : executionRule.colType.trim();
    final fallbackColType = pageColType.isNotEmpty && pageColType != '*'
        ? pageColType
        : effectiveColType.isNotEmpty
        ? effectiveColType
        : 'movie_3';
    final normalized = [
      for (final item in parsed)
        _preferNativeDetailHeader(
          _resolveItemUrls(
            item.withDefaultColType(fallbackColType),
            context.url,
          ),
        ),
    ];
    items.assignAll(
      context.type == HikerExecutionType.detail
          ? hikerNormalizeDetailHeaderItems(normalized)
          : normalized,
    );
    error.value = '';
    return null;
  }

  Future<Object?> _handleRuleLoading(
    String method,
    List<dynamic> args,
    HikerExecutionContext context,
  ) async {
    if (context.callbackKey.trim() != sessionKey) return null;
    if (method == 'showLoading') {
      final message = args.isEmpty ? '' : args.first?.toString().trim() ?? '';
      ruleLoadingMessage.value = message.isEmpty ? '加载中...' : message;
      ruleLoading.value = true;
    } else {
      ruleLoading.value = false;
    }
    return null;
  }

  void ruleTitleFallback(HikerRule executionRule) {
    if (title.value.isEmpty || title.value == rule.displayTitle) {
      title.value = executionRule.displayTitle;
    }
  }

  void _rememberCurrent() {
    // File pickers and other transient helper pages can finish without any
    // renderable items before forwarding to their real destination. Saving
    // such an empty frame makes Back restore the shell placeholder instead of
    // the useful previous page.
    if (items.isEmpty && error.value.isEmpty) return;
    history.add(
      _HikerPageFrame(
        // 动态当前页和 @rule 页面同样没有 pageRule，但它们是二级页；
        // 不能用 pageRule 推断类型，否则返回这一帧后会丢失顶部返回栏。
        type:
            _activeType ??
            (pageRule == null
                ? HikerExecutionType.home
                : HikerExecutionType.detail),
        url: currentUrl,
        page: pageRule,
        title: title.value,
        pagePic: pagePic.value,
        warnings: List<String>.unmodifiable(warnings),
        items: List<HikerItem>.unmodifiable(items),
        pageNumber: pageNumber.value,
        hasNextPage: hasNextPage.value,
        noMore: noMore.value,
        rule: _activeRule ?? rule,
        sessionKey: sessionKey,
        flags: pageFlags.value ?? HikerUrlFlags.parse(currentUrl),
      ),
    );
    sessionKey = _newSessionKey();
  }

  String _newSessionKey() =>
      'hiker-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';

  static String _replaceKeyword(String value, String keyword) {
    final encoded = Uri.encodeQueryComponent(keyword);
    return value.replaceAll('**', encoded).replaceAll('%%', encoded);
  }

  static String _firstValue(String value) {
    return value
        .replaceAll('&amp;', '&')
        .split('&')
        .map((entry) => entry.trim())
        .firstWhere((entry) => entry.isNotEmpty, orElse: () => '');
  }

  static bool _isSearchEntry(HikerItem item) {
    final title = item.title.replaceAll(RegExp(r'<[^>]+>'), '').trim();
    return item.url.trim().isNotEmpty &&
        (title.startsWith('搜索 =>') ||
            title.startsWith('搜索：') ||
            title.contains('点击搜索') ||
            item.desc.contains('高级搜索'));
  }

  static bool _looksLikeDirectMedia(String value) {
    final normalized = value.toLowerCase();
    if (normalized.contains('#isvideo=true#') ||
        normalized.contains('#ism3u8#') ||
        normalized.contains('#ismusic=true#')) {
      return true;
    }
    final extension = _extension(value);
    return const {
      '.mp4',
      '.m3u8',
      '.flv',
      '.mkv',
      '.mov',
      '.webm',
      '.mp3',
      '.m4a',
      '.aac',
      '.wav',
      '.flac',
      '.ogg',
      '.opus',
      '.wma',
    }.contains(extension);
  }

  static bool _looksLikeAudioMedia(String value) {
    final normalized = value.toLowerCase();
    if (normalized.contains('#ismusic=true#') ||
        normalized.contains('/mp3/') ||
        normalized.contains('/audio/')) {
      return true;
    }
    return const {
      '.mp3',
      '.m4a',
      '.aac',
      '.wav',
      '.flac',
      '.ogg',
      '.opus',
    }.contains(_extension(value));
  }

  static bool _looksLikeUnresolvedRule(String value) {
    final normalized = value.trim().toLowerCase();
    return normalized.startsWith('js:') ||
        normalized.startsWith('.js:') ||
        normalized.contains('@lazyrule=') ||
        normalized.contains('@rule=');
  }

  String _normalizePlaybackUrl(String raw) {
    var value = raw.trim().replaceAll(
      RegExp(r'#(?:isMusic|isVideo|isM3u8|ignoreVideo|ignoreMusic)=[^#]*#'),
      '',
    );
    if (RegExp(r'^[A-Za-z]:[/\\]').hasMatch(value)) {
      return Uri.file(value.replaceAll('\\', '/')).toString();
    }
    if (value.startsWith('file://') && !value.startsWith('file:///')) {
      final filePath = value.substring('file://'.length);
      if (RegExp(r'^[A-Za-z]:[/\\]').hasMatch(filePath)) {
        return Uri.file(filePath.replaceAll('\\', '/')).toString();
      }
    }
    final uri = Uri.tryParse(value);
    if (uri != null && uri.scheme == 'file') {
      final normalized = uri
          .toFilePath(windows: Platform.isWindows)
          .replaceAll(
            '\\',
            '/',
          );
      final mapped = _mapAndroidStoragePath(normalized);
      if (mapped != null) return Uri.file(mapped).toString();
    }
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.path.contains('//')) {
      // just_audio 的本地请求头代理按 URI.path 注册处理器。熊猫 DJ 的接口
      // 返回 `https://host//uploadfiles/...`，双斜杠会被代理归一成单斜杠，
      // 随后查找处理器得到 null。入口路径重复斜杠在 HTTP 语义上等价，
      // 这里统一折叠，查询参数中的回调地址保持不动。
      return uri
          .replace(path: uri.path.replaceAll(RegExp(r'/+'), '/'))
          .toString();
    }
    return value;
  }

  String? _mapAndroidStoragePath(String value) {
    const prefixes = ['/storage/emulated/0/', '/sdcard/'];
    String? relative;
    for (final prefix in prefixes) {
      if (value == prefix.substring(0, prefix.length - 1)) {
        relative = '';
        break;
      }
      if (value.startsWith(prefix)) {
        relative = value.substring(prefix.length);
        break;
      }
    }
    if (relative == null) return null;
    final segments = relative
        .split('/')
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) return store.paths.root.path;
    final category = segments.first;
    final rest = segments.skip(1).join('/');
    return switch (category) {
      'cache' => path.join(store.paths.cache.path, rest),
      'libs' => path.join(store.paths.libsFor(rule.title).path, rest),
      'data' => path.join(store.paths.dataFor(rule.title).path, rest),
      'data2' => path.join(store.paths.data2For(rule.title).path, rest),
      'rules' => path.join(store.paths.rulePackageFor(rule.title).path, rest),
      _ => path.join(store.paths.root.path, relative),
    };
  }

  String? get _playbackUserAgent => hikerRuleUserAgent(rule);

  String get _hikerWebViewUserAgent => hikerWebViewUserAgent(rule);

  static String? _firstValidHttpUrl(Iterable<String> values) {
    for (final value in values) {
      final direct = _validHttpUrl(value);
      if (direct != null) return direct;
      final separator = value.indexOf('##');
      if (separator >= 0) {
        final nested = _validHttpUrl(value.substring(separator + 2));
        if (nested != null) return nested;
      }
    }
    return null;
  }

  static String? _validHttpUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.trim().isEmpty) {
      return null;
    }
    final placeholder = uri.toString().trim().toLowerCase();
    if (const {'target', 'undefined', 'null'}.contains(placeholder)) {
      return null;
    }
    return uri.toString();
  }

  bool get _supportsPagination {
    // 单个全视口 WebView 是完整嵌入文档，搜索、翻页和到底提示都在网页内部
    // 完成。不能因为规则 URL 含 fypage 就把同一 WebView 再当下一页请求，
    // 否则会在网页底部追加“没有更多了”和额外安全留白。
    if (hikerIsFullViewportEmbeddedWeb(items)) return false;
    if (pageRule != null || _activeType == HikerExecutionType.detail) {
      final detailCandidates = <String>[
        currentUrl,
        pageRule?.params['url']?.toString() ?? '',
      ];
      // 883 ArticleListFragment only enables load-more when the concrete
      // detail URL contains fypage. A page script may mention MY_PAGE without
      // being paginated, so script contents must not affect this decision.
      return detailCandidates.any(hikerHasConcreteDetailPagination);
    }
    final candidates = <String>[
      currentUrl,
      _activeRule?.url ?? '',
      rule.url,
      if (_activeType == HikerExecutionType.search) ...[
        _activeRule?.searchUrl ?? '',
        rule.searchUrl,
      ],
    ];
    if (candidates.any(HikerUrlCodec.hasMeaningfulPaginationMarker)) {
      return true;
    }
    final script = switch (_activeType) {
      HikerExecutionType.search => _activeRule?.searchFind ?? rule.searchFind,
      _ => _activeRule?.findRule ?? rule.findRule,
    };
    return script.contains('MY_PAGE') || script.contains('fypage');
  }

  @visibleForTesting
  static bool hikerHasConcreteDetailPagination(String value) {
    final cleanUrl = HikerUrlFlags.parse(value).cleanUrl.trim();
    if (cleanUrl.isEmpty) return false;
    // `hiker://empty?p=fypage`、`hiker://empty/$page{fypage}/` 和
    // `hiker://page/movie_list?...start=fypage` 都是 883 二级规则真实使用的
    // 翻页模板。只需排除仅位于 # 展示片段中的伪标记，不能按 scheme 一刀切。
    return HikerUrlCodec.hasMeaningfulPaginationMarker(cleanUrl);
  }

  void _resetPaging() {
    pageNumber.value = 1;
    hasNextPage.value = true;
    loadingNext.value = false;
    noMore.value = false;
  }

  static String _itemFingerprint(HikerItem item) {
    final keys = item.raw.keys.toList(growable: false)..sort();
    return jsonEncode({
      for (final key in keys) key: item.raw[key],
    });
  }

  static HikerItem _resolveItemUrls(HikerItem item, String baseUrl) {
    final rawUrl = item.url.trim();
    if (rawUrl.isEmpty) return item;
    final resolved = _resolveHikerReference(rawUrl, baseUrl);
    return resolved == rawUrl ? item : item.copyWith({'url': resolved});
  }

  /// 聚阅新版接口会用 X5 单页承载封面详情：整张封面铺满背景，标题和元信息
  /// 覆盖在下方渐变层上，而不是普通列表的“左海报、右文字”布局。
  static HikerItem _preferNativeDetailHeader(HikerItem item) {
    if (item.colType != 'x5_webview_single') return item;
    final sourceUrl = item.url.trim();
    const marker = '?url=';
    final start = sourceUrl.indexOf(marker);
    if (start < 0) return item;
    final payloadStart = start + marker.length;
    final caseIndex = sourceUrl.indexOf('&case=', payloadStart);
    final payloadEnd = caseIndex >= 0 ? caseIndex : sourceUrl.length;
    var payload = sourceUrl.substring(payloadStart, payloadEnd);
    if (payload.contains('%')) {
      try {
        payload = Uri.decodeComponent(payload);
      } on ArgumentError {
        // Keep the original query for legacy rules with broken escapes.
      }
    }
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      return item;
    }
    if (decoded is! Map) return item;
    final title = decoded['片名']?.toString().trim() ?? '';
    final pic = decoded['图片']?.toString().trim() ?? '';
    if (title.isEmpty && pic.isEmpty) return item;
    final metaItems = [
      decoded['年份']?.toString().trim() ?? '',
      decoded['类型']?.toString().trim() ?? '',
      decoded['状态']?.toString().trim() ?? '',
    ].where((value) => value.isNotEmpty).toList(growable: false);
    final info = metaItems.join('\n');
    final extra = Map<String, dynamic>.from(item.extra.raw)
      ..['gradient'] = true
      ..['nativeView'] = <String, dynamic>{
        'kind': 'fullCoverDetailHeader',
        'item': <String, dynamic>{
          'title': title,
          'cover': pic,
          'metaItems': metaItems,
        },
      };
    return item.copyWith({
      'title': title,
      'pic_url': pic,
      'desc': info,
      'url': 'hiker://empty',
      'col_type': 'movie_1_vertical_pic_blur',
      'extra': extra,
    });
  }

  static String _resolveHikerReference(String reference, String baseUrl) {
    final value = reference.trim();
    if (value.isEmpty) return value;
    final uri = Uri.tryParse(value);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (scheme.isNotEmpty && scheme != 'http' && scheme != 'https') {
      return value;
    }
    final base = _firstValidHttpUrl([
      baseUrl,
      uri?.queryParameters['url'] ?? '',
    ]);
    if (base == null) return value;
    if (scheme == 'http' || scheme == 'https') return value;

    var path = value;
    var suffix = '';
    final modifierIndex =
        [
              path.indexOf('@rule='),
              path.indexOf('@lazyRule='),
            ]
            .where((index) => index >= 0)
            .fold<int?>(
              null,
              (current, index) =>
                  current == null || index < current ? index : current,
            );
    if (modifierIndex != null) {
      suffix = path.substring(modifierIndex);
      path = path.substring(0, modifierIndex);
    }
    final fragmentIndex = path.indexOf('#');
    if (fragmentIndex >= 0) {
      suffix = '${path.substring(fragmentIndex)}$suffix';
      path = path.substring(0, fragmentIndex);
    }
    try {
      return '${Uri.parse(base).resolve(path).toString()}$suffix';
    } on FormatException {
      return value;
    }
  }

  static bool _looksLikeDirectImage(String value) {
    final raw = value.trim();
    if (raw.isEmpty ||
        raw.startsWith('x5Play://') ||
        raw.contains('@rule=') ||
        raw.contains('@lazyRule=') ||
        raw.contains('isVideo=true')) {
      return false;
    }
    final rawUri = Uri.tryParse(raw);
    final rawScheme = rawUri?.scheme.toLowerCase() ?? '';
    if (const {
      'hiker',
      'x5',
      'x5play',
      'x5rule',
      'web',
      'webview',
      'x5webview',
      'webrule',
    }.contains(rawScheme)) {
      return false;
    }
    final normalized = HikerImageSpec.parse(raw).url.trim();
    if (normalized.isEmpty) return false;
    final uri = Uri.tryParse(normalized);
    final rawFragment = rawUri?.fragment ?? '';
    final searchable = uri != null && uri.hasScheme
        ? '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}'
              '${rawFragment.isNotEmpty ? '#$rawFragment' : (uri.hasFragment ? '#${uri.fragment}' : '')}'
        : normalized;
    final lower = searchable.toLowerCase();
    const extensions = {
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.bmp',
      '.avif',
    };
    return extensions.any(lower.contains);
  }

  static String _extension(String value) {
    final path = Uri.tryParse(value)?.path ?? value;
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    if (dot <= slash) return '';
    return path.substring(dot).toLowerCase();
  }

  static _HikerMediaTarget? _parseMediaTarget(String raw) {
    final parsed = HikerPlaybackTarget.parseMediaEntry(raw);
    if (parsed == null) return null;
    return _HikerMediaTarget(url: parsed.url, headers: parsed.headers);
  }

  static _HikerInlineAction? _parseInlineAction(String raw) {
    for (final scheme in const ['input', 'select', 'confirm']) {
      final prefix = '$scheme://';
      if (!raw.startsWith(prefix)) continue;
      final payload = raw.substring(prefix.length).trim();
      if (payload.isEmpty) return _HikerInlineAction(scheme, const {});
      final scriptMarker = payload.indexOf('.js:');
      if (scriptMarker >= 0) {
        final before = payload.substring(0, scriptMarker).trim();
        final script = payload.substring(scriptMarker + '.js:'.length).trim();
        if (scheme == 'input') {
          final separator = before.indexOf('////');
          final value = separator < 0 ? before : before.substring(0, separator);
          final hint = separator < 0 ? '' : before.substring(separator + 4);
          return _HikerInlineAction(scheme, {
            'value': value,
            'hint': hint,
            'js': script,
          });
        }
        if (scheme == 'confirm') {
          return _HikerInlineAction(scheme, {
            'title': '提示',
            'content': before,
            'confirmJs': script,
          });
        }
        if (scheme == 'select') {
          return _HikerInlineAction(scheme, {
            'options': before
                .split('&&')
                .map((value) => value.trim())
                .where((value) => value.isNotEmpty)
                .toList(growable: false),
            'js': script,
          });
        }
      }
      Object? decoded;
      try {
        decoded = jsonDecode(payload);
      } catch (_) {
        try {
          decoded = JSON5.parse(payload);
        } catch (_) {
          decoded = null;
        }
      }
      if (decoded is! Map) return _HikerInlineAction(scheme, const {});
      return _HikerInlineAction(
        scheme,
        {
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        },
      );
    }
    return null;
  }

  static List<String> _inlineOptions(Object? value) {
    if (value is! List) return const [];
    return [
      for (final option in value)
        if (option is Map)
          (option['title'] ??
                  option['name'] ??
                  option['label'] ??
                  option['value'] ??
                  '')
              .toString()
              .trim()
        else
          option.toString().trim(),
    ].where((option) => option.isNotEmpty).toList(growable: false);
  }

  static bool _looksLikeActionTarget(String value) {
    if (value.isEmpty || value == 'hiker://empty') return false;
    if (value.startsWith('海阔视界')) return true;
    final uri = Uri.tryParse(value);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (const {
      'toast',
      'copy',
      'back',
      'pics',
      'video',
      'x5play',
      'x5',
      'x5rule',
      'webrule',
      'hiker',
      'webview',
      'x5webview',
    }.contains(scheme)) {
      return true;
    }
    return scheme == 'http' || scheme == 'https';
  }

  static ({
    String baseUrl,
    String? ruleCode,
    bool lazy,
  })
  _splitRuleModifiers(String url) {
    final ruleIndex = url.indexOf('@rule=');
    final lazyIndex = url.indexOf('@lazyRule=');
    if (ruleIndex < 0 && lazyIndex < 0) {
      return (baseUrl: url, ruleCode: null, lazy: false);
    }
    final lazy = lazyIndex >= 0 && (ruleIndex < 0 || lazyIndex < ruleIndex);
    final index = lazy ? lazyIndex : ruleIndex;
    final markerLength = lazy ? '@lazyRule='.length : '@rule='.length;
    final code = url.substring(index + markerLength);
    return (
      baseUrl: url.substring(0, index),
      ruleCode: code.startsWith('.js:') ? code.substring(1) : code,
      lazy: lazy,
    );
  }
}

class _HikerMediaTarget {
  const _HikerMediaTarget({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;
}

class _HikerInlineAction {
  const _HikerInlineAction(this.scheme, this.config);

  final String scheme;
  final Map<String, dynamic> config;
}

class _HikerPageFrame {
  const _HikerPageFrame({
    required this.type,
    required this.url,
    required this.page,
    required this.title,
    required this.pagePic,
    required this.warnings,
    required this.items,
    required this.pageNumber,
    required this.hasNextPage,
    required this.noMore,
    required this.rule,
    required this.sessionKey,
    required this.flags,
  });

  final HikerExecutionType type;
  final String url;
  final HikerPageRule? page;
  final String title;
  final String pagePic;
  final List<String> warnings;
  final List<HikerItem> items;
  final int pageNumber;
  final bool hasNextPage;
  final bool noMore;
  final HikerRule rule;
  final String sessionKey;
  final HikerUrlFlags flags;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
