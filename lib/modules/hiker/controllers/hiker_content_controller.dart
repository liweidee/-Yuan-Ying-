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
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_playback_target.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_lazy_rule_script.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_webview_runner.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_qr_dialog.dart';
import 'package:yuanying/modules/video/models/direct_video_resolver.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';
import 'package:yuanying/t4/models/video_detail.dart';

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

class HikerContentController extends GetxController {
  HikerContentController(
    this.rule,
    this.store, {
    HikerRuntimeService? runtime,
    this.mediaSniffer,
    this.galleryLauncher,
    this.webRuleExecutor,
  }) : runtime = runtime ?? HikerRuntimeService(store) {
    sessionKey = _newSessionKey();
    className = _firstValue(rule.className);
    classUrl = _firstValue(rule.classUrl);
  }

  final HikerRule rule;
  final HikerRuleStore store;
  final HikerRuntimeService runtime;
  final HikerMediaSniffer? mediaSniffer;
  final HikerGalleryLauncher? galleryLauncher;
  final HikerWebRuleExecutor? webRuleExecutor;
  late String sessionKey;

  final loading = false.obs;
  final title = ''.obs;
  final pagePic = ''.obs;
  final error = ''.obs;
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
  final loadingOverlayEnabled = true.obs;
  final loadingMessage = '加载中...'.obs;
  final history = <_HikerPageFrame>[];

  HikerPageRule? pageRule;
  HikerRule? _activeRule;
  HikerExecutionType? _activeType;
  String currentUrl = '';
  int runGeneration = 0;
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

  String get displayTitle =>
      title.value.isEmpty ? rule.displayTitle : title.value;

  /// 复制页面链接时恢复请求前的完整标识，保持与海阔一致。
  String get copyablePageUrl {
    final source = pageFlags.value?.source.trim() ?? '';
    return source.isNotEmpty ? source : currentUrl;
  }

  /// 海阔 883 只允许二级页和 hiker://page 子页面使用沉浸式布局。
  bool get isSecondaryPage =>
      pageRule != null || _activeType == HikerExecutionType.detail;

  @override
  void onInit() {
    super.onInit();
    title.value = rule.displayTitle;
    pageFlags.value = HikerUrlFlags.parse(rule.url);
    _openInitial();
  }

  Future<void> _openInitial() async {
    await _execute(
      type: HikerExecutionType.home,
      url: rule.url,
      page: null,
    );
  }

  Future<void> refreshPage() async {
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
    );
  }

  Future<void> search(String value) async {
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
    return _enqueueInteraction(() => _openItem(item));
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
    final targetImage = HikerImageSpec.parse(
      target,
      fallbackReferer: _pageImageReferer,
    ).url;
    if (_looksLikeDirectImage(target) || _looksLikeDirectImage(targetImage)) {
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
  }) async {
    final sourceUrl = rawUrl.trim();
    final flags = HikerUrlFlags.parse(sourceUrl);
    final url = flags.cleanUrl;
    lastActionTarget.value = sourceUrl;
    lastActionError.value = '';
    if (url.isEmpty || url == 'hiker://empty') return;
    final ruleParts = _splitRuleModifiers(url);
    if (_isDynamicCurrentPageUrl(url) && ruleParts.ruleCode == null) {
      if (!flags.noHistory && !flags.noRecordHistory) {
        _rememberCurrent();
      }
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
        params: itemParams,
      );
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
      if (keyword.isEmpty) {
        showHikerToast('搜索关键词为空');
        return;
      }
      if (targetTitle.isEmpty ||
          targetTitle == rule.title ||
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
          'preRule': '',
        },
      );
      if (ruleParts.lazy) {
        await _executeLazyRule(
          codeRule,
          baseUrl: ruleParts.baseUrl,
          fallbackPageUrl: pageUrl,
          itemTitle: itemTitle,
          flags: flags,
          itemParams: itemParams,
        );
        return;
      }
      _rememberCurrent();
      _resetPaging();
      await _executeWithRule(
        codeRule,
        type: HikerExecutionType.detail,
        url: ruleParts.baseUrl,
        input: ruleParts.baseUrl,
        page: null,
        flagsOverride: flags,
        params: itemParams,
      );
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
      final page = rule.pageList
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
      final queryUrl = pageUrl.trim().isNotEmpty
          ? pageUrl.trim()
          : (uri?.queryParameters['url'] ?? url);
      _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.home,
        url: queryUrl,
        page: page,
        flags: flags,
      );
      return;
    }

    if (url.startsWith('hiker://empty/') &&
        rule.detailFindRule.trim().isNotEmpty) {
      _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
        params: itemParams,
      );
      return;
    }

    if (rule.detailFindRule.trim().isNotEmpty &&
        !url.startsWith('video://') &&
        (url.startsWith('http://') || url.startsWith('https://'))) {
      _rememberCurrent();
      _resetPaging();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
        flags: flags,
      );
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
        );
        return;
      }
      await _openWebViewFallback(
        webRuleTarget.url,
        itemTitle,
        flags: flags,
        failureMessage: '动态解析没有返回播放地址',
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
        await Get.toNamed(
          AppPages.webview,
          arguments: {
            'url': target,
            'title': itemTitle,
            'fullscreen': flags.immersivePage,
          },
        );
        return;
      }
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      await Get.toNamed(
        AppPages.webview,
        arguments: {
          'url': url,
          'title': itemTitle,
          'fullscreen': flags.immersivePage,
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
    final result = await runtime.execute(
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
      showHikerToast(result.error!);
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
    if (playbackEntries.every((entry) => _looksLikeAudioMedia(entry.url))) {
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
    String playUrl(HikerPlaybackEntry entry) =>
        entry.headers.isEmpty || _isLocalFileUrl(entry.url)
        ? entry.url
        : ProxyContract.buildMediaProxyUrl(
            port: backend.port,
            targetUrl: entry.url,
            headers: entry.headers,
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
      'directSupportsFavorite': false,
      'directSupportsHistory': false,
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
    return value.startsWith('hiker://empty') && value.contains(r'$page{');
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
                'url': resolvedCache[index]?.url ?? lazyList.items[index].url,
                'sourceId': '$index',
                'headers':
                    resolvedCache[index]?.headers ?? const <String, String>{},
              },
          ]
        : [
            for (final entry in playbackEntries)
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
        return <String, dynamic>{
          'url': resolved.url,
          'headers': resolved.headers,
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
      'directSupportsFavorite': false,
      'directSupportsHistory': false,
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
    if (!expectAudio) {
      // 883 视频播放器切集解析显示短暂提示，音乐模式不显示全局加载弹窗。
      showHikerToast('动态解析规则中...');
    }
    final parts = _splitRuleModifiers(item.url.trim());
    final code = parts.ruleCode;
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
        'preRule': '',
      },
    );
    final result = await _runLazyRule(
      codeRule,
      baseUrl: parts.baseUrl,
      itemParams: item.extra.raw,
    );
    if (result.error != null) {
      showHikerToast(result.error!);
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
    String fallbackPageUrl = '',
    required String itemTitle,
    HikerUrlFlags? flags,
    Map<String, dynamic> itemParams = const {},
  }) async {
    final showLoading = flags?.noLoading != true;
    if (showLoading) {
      loadingMessage.value = '动态解析规则中...';
      loadingOverlayEnabled.value = true;
      loading.value = true;
    }
    try {
      await _executeLazyRuleCore(
        codeRule,
        baseUrl: baseUrl,
        fallbackPageUrl: fallbackPageUrl,
        itemTitle: itemTitle,
        flags: flags,
        itemParams: itemParams,
      );
    } finally {
      if (showLoading) loading.value = false;
    }
  }

  Future<void> _executeLazyRuleCore(
    HikerRule codeRule, {
    required String baseUrl,
    String fallbackPageUrl = '',
    required String itemTitle,
    HikerUrlFlags? flags,
    Map<String, dynamic> itemParams = const {},
  }) async {
    final result = await _runLazyRule(
      codeRule,
      baseUrl: baseUrl,
      itemParams: itemParams,
    );
    final fallbackSource = _firstValidHttpUrl([
      fallbackPageUrl,
      pageRule?.params['url']?.toString() ?? '',
      baseUrl,
      currentUrl,
    ]);
    if (result.error != null) {
      lastActionError.value = result.error!;
      if (fallbackSource != null) {
        await _openWebViewFallback(
          fallbackSource,
          itemTitle,
          flags: flags,
        );
        return;
      }
      showHikerToast(result.error!);
      return;
    }
    final rawTarget = result.rawResult;
    final target = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : rawTarget is String
        ? rawTarget.trim()
        : rawTarget is Map || rawTarget is List
        ? 'x5Play://${jsonEncode(rawTarget)}'
        : '';
    lastActionTarget.value = target;
    if (result.refreshRequested) {
      var refreshed = false;
      if (target.isNotEmpty && target != 'hiker://empty') {
        await openUrl(
          target,
          itemTitle: itemTitle,
          itemParams: itemParams,
        );
        refreshed = target.startsWith('hiker-refresh://');
      }
      if (!refreshed) await refreshPage();
      return;
    }
    if (target.isEmpty || target == 'hiker://empty') {
      if (fallbackSource != null) {
        await _openWebViewFallback(
          fallbackSource,
          itemTitle,
          flags: flags,
        );
        return;
      }
      await refreshPage();
      return;
    }
    if (target.startsWith('error:') || _looksLikeUnresolvedRule(target)) {
      final message = target.startsWith('error:')
          ? target.substring('error:'.length).trim()
          : '动态解析没有返回可播放直链';
      lastActionError.value = message;
      if (fallbackSource != null) {
        await _openWebViewFallback(
          fallbackSource,
          itemTitle,
          flags: flags,
          failureMessage: message,
        );
      } else {
        showHikerToast(message);
      }
      return;
    }
    if (target.startsWith('toast://') && fallbackSource != null) {
      final message = target.substring('toast://'.length).trim();
      await _openWebViewFallback(
        fallbackSource,
        itemTitle,
        flags: flags,
        failureMessage: message,
      );
      return;
    }
    await openUrl(
      target,
      itemTitle: itemTitle,
      itemParams: itemParams,
    );
  }

  Future<HikerExecutionResult> _runLazyRule(
    HikerRule codeRule, {
    required String baseUrl,
    Map<String, dynamic> itemParams = const {},
  }) {
    _activeParams = Map<String, dynamic>.unmodifiable(itemParams);
    final lazyCode = codeRule.detailFindRule.trim();
    final isJsLazy = HikerLazyRuleScript.isJavaScript(lazyCode);
    final pageUrl = _lazyRulePageUrl();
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
    return runtime.execute(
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
    final usePageLoading =
        loading.value && loadingOverlayEnabled.value && items.isNotEmpty;
    final showLoading =
        showFeedback && flags?.noLoading != true && !usePageLoading;
    if (showLoading) showHikerLoading('动态解析规则中...');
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
    } finally {
      if (showLoading) await hideHikerLoading();
    }
  }

  Future<void> _openWebViewFallback(
    String fallbackSource,
    String itemTitle, {
    HikerUrlFlags? flags,
    String failureMessage = '',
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
    final showLoading = !sourceFlags.noLoading;
    final usePageLoadingOverlay =
        loadingOverlayEnabled.value && loading.value && items.isNotEmpty;
    if (showLoading && usePageLoadingOverlay) {
      loadingMessage.value = '正在网页中嗅探真实播放地址';
    } else if (showLoading) {
      showHikerLoading('正在网页中嗅探真实播放地址');
    }
    HikerSniffedMedia? sniffed;
    try {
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
    } finally {
      if (showLoading && !usePageLoadingOverlay) await hideHikerLoading();
    }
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
    await Get.toNamed(
      AppPages.webview,
      arguments: {
        'url': HikerUrlCodec.requestUrlWithoutFragment(fallbackUrl),
        'title': itemTitle.isEmpty ? '小程序播放' : itemTitle,
        'autoSniffMedia': true,
        'fullscreen': sourceFlags.immersivePage,
        'headers': request.headers,
        if (_playbackUserAgent != null) 'userAgent': _playbackUserAgent,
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
        'preRule': '',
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

    // 883 ArticleListFragment 只聚合相邻同类型图片：向前最多 8 张，
    // 向后最多 15 张，遇到类型或资源边界立即停止。
    var start = selectedIndex;
    var end = selectedIndex;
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
      showHikerLoading('正在下载');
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
      await hideHikerLoading();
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
    return _enqueueInteraction(() async {
      await _executeInput(item, value);
      inputCommitRevision.value++;
    });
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
    return _enqueueInteraction(() async {
      await _executeInputChange(item, value);
    });
  }

  Future<void> _executeInputChange(HikerItem item, String value) async {
    final code = item.extra.onChange.trim();
    if (code.isEmpty) return;
    await _executeInlineCode(
      code,
      input: value,
      params: item.extra.raw,
    );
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
        final value = await showHikerSelectDialog(
          context,
          title: action.config['title']?.toString().trim().isNotEmpty == true
              ? action.config['title'].toString().trim()
              : itemTitle.isEmpty
              ? '请选择'
              : itemTitle,
          options: options,
        );
        if (value == null) return;
        final selectedIndex = options.indexOf(value);
        await _executeInlineCode(
          action.config['js']?.toString() ?? '',
          input: value,
          params: {
            ...action.config,
            'index': selectedIndex < 0 ? 0 : selectedIndex,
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
    final result = await runtime.execute(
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
          for (final item in items)
            <String, dynamic>{
              ...item.raw,
              'extra': <String, dynamic>{...item.extra.raw},
            },
        ],
        scriptOverride: script,
      ),
    );
    if (result.error != null) {
      lastActionError.value = result.error!;
      showHikerToast(result.error!);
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
      await openUrl(target);
      refreshed = target.startsWith('hiker-refresh://');
    }
    if (result.refreshRequested && !refreshed) {
      await refreshPage();
    }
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
    final result = await runtime.execute(context);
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
      final candidate = value.trim();
      if (candidate.startsWith('(') ||
          candidate.startsWith('function') ||
          candidate.startsWith('async ')) {
        // 部分规则把第二段网页桥代码作为字符串返回。该代码依赖
        // WebView 内部的 fy_bridge_app 生命周期，不能安全地放到宿主
        // QJS isolate 再执行。放行原始导航比等待 90 秒或把 JS 当 URL
        // 打开更稳健。
        return null;
      }
      return candidate;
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

  Future<void> executeLongAction(
    HikerItem item,
    Map<String, dynamic> action,
  ) {
    return _enqueueInteraction(() async {
      await _executeLongAction(item, action);
    });
  }

  Future<void> _executeLongAction(
    HikerItem item,
    Map<String, dynamic> action,
  ) async {
    final code = action['js']?.toString().trim() ?? '';
    if (code.isEmpty) return;
    final result = await runtime.execute(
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
      showHikerToast(result.error!);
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

  Future<void> loadNextPage() async {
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
      await _execute(
        type:
            _activeType ??
            (pageRule == null
                ? HikerExecutionType.home
                : HikerExecutionType.detail),
        url: currentUrl,
        page: pageRule,
        append: true,
      );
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
    HikerUrlFlags? flags,
    Map<String, dynamic> params = const {},
  }) {
    return _executeWithRule(
      rule,
      type: type,
      url: url,
      page: page,
      append: append,
      flagsOverride: flags,
      params: params,
    );
  }

  Future<void> _executeWithRule(
    HikerRule executionRule, {
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    String input = '',
    bool append = false,
    HikerUrlFlags? flagsOverride,
    Map<String, dynamic> params = const {},
  }) async {
    final generation = ++runGeneration;
    final flags = flagsOverride ?? HikerUrlFlags.parse(url);
    if (!append) _pendingPageFlags = flags;
    if (!append) _activeParams = Map<String, dynamic>.unmodifiable(params);
    loadingOverlayEnabled.value = !flags.noLoading;
    _activeRule = executionRule;
    _activeType = type;
    loading.value = true;
    loadingMessage.value = '加载中...';
    error.value = '';
    try {
      if (_shouldRunPreRule(executionRule, type, page)) {
        final preResult = await runtime.execute(
          _buildExecutionContext(
            executionRule,
            type: HikerExecutionType.preHome,
            url: url,
            page: null,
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
      var result = await runtime.execute(
        _buildExecutionContext(
          executionRule,
          type: type,
          url: url,
          page: page,
          input: input,
          params: params,
        ),
      );
      if (generation != runGeneration) return;
      if (_shouldRetryWithInlinePreRule(executionRule, type, page, result)) {
        debugPrint('[Hiker] preRule 独立执行成功，但主规则引用其声明；启用兼容合并回退');
        result = await runtime.execute(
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
      _pendingPageFlags = null;
      error.value = caught.toString();
    } finally {
      if (generation == runGeneration) loading.value = false;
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
    HikerPageRule? page,
  ) {
    return pageNumber.value == 1 &&
        type == HikerExecutionType.home &&
        page == null &&
        executionRule.preRule.trim().isNotEmpty &&
        !executionRule.url.contains('#noPre#');
  }

  static bool _shouldRetryWithInlinePreRule(
    HikerRule executionRule,
    HikerExecutionType type,
    HikerPageRule? page,
    HikerExecutionResult result,
  ) {
    if (type != HikerExecutionType.home ||
        page != null ||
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
    warnings.assignAll(result.warnings);
    pageRule = page;
    currentUrl = url;
    ruleTitleFallback(executionRule);
    if (result.pageTitle.isNotEmpty) title.value = result.pageTitle;
    if (result.pagePic.isNotEmpty) pagePic.value = result.pagePic;
    if (page != null &&
        result.pageTitle.isEmpty &&
        result.items.isNotEmpty &&
        title.value == rule.displayTitle) {
      final first = result.items.first;
      if (first.title.isNotEmpty &&
          (first.pic.isNotEmpty || first.colType.startsWith('pic_'))) {
        title.value = first.title;
      }
    }
    if (result.error != null) {
      _pendingPageFlags = null;
      error.value = result.error!;
      return;
    }
    if (!append && _pendingPageFlags != null) {
      pageFlags.value = _pendingPageFlags;
      _pendingPageFlags = null;
    }
    final pageColType = page?.colType.trim() ?? '';
    final fallbackColType = pageColType.isNotEmpty && pageColType != '*'
        ? pageColType
        : executionRule.colType.trim().isNotEmpty
        ? executionRule.colType.trim()
        : 'movie_3';
    final normalizedItems = [
      for (final item in result.items)
        _resolveItemUrls(
          item.withDefaultColType(fallbackColType),
          url,
        ),
    ];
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
        for (final item in normalizedItems)
          if (existing.add(_itemFingerprint(item))) item,
      ];
      if (normalizedItems.isNotEmpty && additions.isEmpty) {
        hasNextPage.value = false;
        noMore.value = true;
        return;
      }
      items.addAll(additions);
    } else {
      items.assignAll(normalizedItems);
    }
    if (append) {
      if (normalizedItems.isEmpty) {
        hasNextPage.value = false;
        noMore.value = true;
      }
    } else {
      hasNextPage.value = _supportsPagination;
      noMore.value = false;
      pageRevision.value++;
    }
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
        type: pageRule == null
            ? HikerExecutionType.home
            : HikerExecutionType.detail,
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

  String? get _playbackUserAgent {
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
    if (pageRule != null || _activeType == HikerExecutionType.detail) {
      final detailCandidates = <String>[
        currentUrl,
        pageRule?.params['url']?.toString() ?? '',
      ];
      // 883 ArticleListFragment only enables load-more when the concrete
      // detail URL contains fypage. A page script may mention MY_PAGE without
      // being paginated, so script contents must not affect this decision.
      return detailCandidates.any(_hasConcreteDetailPagination);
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
    if (candidates.any((value) => value.contains('fypage'))) return true;
    final script = switch (_activeType) {
      HikerExecutionType.search => _activeRule?.searchFind ?? rule.searchFind,
      _ => _activeRule?.findRule ?? rule.findRule,
    };
    return script.contains('MY_PAGE') || script.contains('fypage');
  }

  static bool _hasConcreteDetailPagination(String value) {
    final cleanUrl = HikerUrlFlags.parse(value).cleanUrl.trim();
    if (cleanUrl.isEmpty ||
        cleanUrl.startsWith('hiker://empty') ||
        cleanUrl.startsWith('hiker://page/')) {
      return false;
    }
    return cleanUrl.contains('fypage');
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
    final uri = Uri.tryParse(raw);
    final searchable = uri != null && uri.hasScheme
        ? '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}'
              '${uri.hasFragment ? '#${uri.fragment}' : ''}'
        : raw;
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
