import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';
import 'package:yuanying/t4/models/video_detail.dart';

class HikerContentController extends GetxController {
  HikerContentController(
    this.rule,
    this.store, {
    HikerRuntimeService? runtime,
  }) : runtime = runtime ?? HikerRuntimeService(store);

  final HikerRule rule;
  final HikerRuleStore store;
  final HikerRuntimeService runtime;

  final loading = false.obs;
  final title = ''.obs;
  final pagePic = ''.obs;
  final error = ''.obs;
  final warnings = <String>[].obs;
  final items = <HikerItem>[].obs;
  final pageNumber = 1.obs;
  final history = <_HikerPageFrame>[];

  HikerPageRule? pageRule;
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

  String get displayTitle =>
      title.value.isEmpty ? rule.displayTitle : title.value;

  @override
  void onInit() {
    super.onInit();
    title.value = rule.displayTitle;
    _openInitial();
  }

  Future<void> _openInitial() async {
    if (rule.preRule.trim().isNotEmpty && !rule.url.contains('#noPre#')) {
      await _execute(
        type: HikerExecutionType.preHome,
        url: rule.url,
        page: null,
      );
    }
    await _execute(
      type: HikerExecutionType.home,
      url: rule.url,
      page: null,
    );
  }

  Future<void> refreshPage() {
    return _execute(
      type: HikerExecutionType.home,
      url: currentUrl.isEmpty ? rule.url : currentUrl,
      page: pageRule,
    );
  }

  Future<void> search(String value) async {
    final normalized = value.trim();
    if (normalized.isEmpty) return;
    if (rule.searchFind.trim().isEmpty) {
      SmartDialog.showToast('当前小程序不支持搜索');
      return;
    }
    keyword = normalized;
    final url = _replaceKeyword(rule.searchUrl, normalized);
    await _execute(
      type: HikerExecutionType.search,
      url: url.isEmpty ? rule.url : url,
      page: null,
    );
  }

  Future<void> openItem(HikerItem item) async {
    final target = item.url.trim();
    if (_isPictureItem(item) && item.pic.isNotEmpty) {
      await _openPictures([item.pic], item.title);
      return;
    }
    if (target.isEmpty || target == 'hiker://empty') return;
    await openUrl(target, itemTitle: item.title);
  }

  Future<void> openUrl(String rawUrl, {String itemTitle = ''}) async {
    final url = rawUrl.trim();
    if (url.isEmpty || url == 'hiker://empty') return;
    if (url.startsWith('toast://')) {
      SmartDialog.showToast(url.substring('toast://'.length));
      return;
    }
    if (url.startsWith('back://')) {
      await goBack();
      return;
    }
    if (url.startsWith('pics://')) {
      final values = url
          .substring('pics://'.length)
          .split(RegExp(r'[,\n]'))
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      await _openPictures(values, itemTitle);
      return;
    }

    final media = _parseMediaTarget(url);
    if (media != null && _looksLikeDirectMedia(media.url)) {
      await _openMedia(media, itemTitle);
      return;
    }
    if (_looksLikeDirectImage(Uri.tryParse(url)?.path ?? url)) {
      await _openPictures([url], itemTitle);
      return;
    }

    final ruleParts = _splitRuleModifiers(url);
    if (ruleParts.ruleCode != null) {
      final codeRule = HikerRule(
        raw: {
          ...rule.raw,
          'title': itemTitle.isEmpty ? rule.title : itemTitle,
          'detail_find_rule': ruleParts.ruleCode,
          'detail_col_type': rule.detailColType,
          'preRule': '',
        },
      );
      await _executeWithRule(
        codeRule,
        type: HikerExecutionType.detail,
        url: ruleParts.baseUrl,
        input: ruleParts.baseUrl,
        page: null,
      );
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
        SmartDialog.showToast('找不到小程序页面：$pagePath');
        return;
      }
      final queryUrl = uri?.queryParameters['url'] ?? url;
      _rememberCurrent();
      await _execute(
        type: HikerExecutionType.home,
        url: queryUrl,
        page: page,
      );
      return;
    }

    if (rule.detailFindRule.trim().isNotEmpty &&
        !url.startsWith('video://') &&
        (url.startsWith('http://') || url.startsWith('https://'))) {
      _rememberCurrent();
      await _execute(
        type: HikerExecutionType.detail,
        url: url,
        page: null,
      );
      return;
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      await Get.toNamed(
        AppPages.webview,
        arguments: {'url': url, 'title': itemTitle},
      );
      return;
    }

    SmartDialog.showToast('暂不支持该链接类型：${Uri.tryParse(url)?.scheme ?? ''}');
  }

  Future<void> _openMedia(
    _HikerMediaTarget target,
    String itemTitle,
  ) async {
    final title = itemTitle.isEmpty ? target.url : itemTitle;
    final backend = MediaProxyBackend.instance;
    final playUrl = target.headers.isEmpty
        ? target.url
        : ProxyContract.buildMediaProxyUrl(
            port: backend.port,
            targetUrl: target.url,
            headers: target.headers,
          );
    final detail = VideoDetail(
      vodId: target.url,
      vodName: title,
      vodPic: '',
      vodContent: '',
      vodYear: '',
      vodActor: '',
      vodDirector: '',
      vodRemarks: '',
      typeName: '小程序',
      playSources: [
        PlaySource(
          name: '小程序',
          episodes: [Episode(name: title, url: playUrl)],
        ),
      ],
    );
    await Get.toNamed(
      AppPages.detail,
      arguments: {
        'isPush': true,
        'directUrl': playUrl,
        'directTitle': title,
        'videoDetail': detail,
        'sourceName': '小程序',
        'isDirectPushMode': true,
      },
    );
  }

  Future<void> _openPictures(List<String> urls, String title) async {
    final sources = [
      for (final url in urls)
        if (url.isNotEmpty) SourceModel(url: url),
    ];
    if (sources.isEmpty) return;
    await Get.to(
      () => GalleryViewer(
        quality: 90,
        sources: sources,
        initIndex: 0,
      ),
    );
  }

  Future<void> executeInput(HikerItem item, String value) async {
    final code = item.url.trim();
    if (code.isEmpty) return;
    final codeRule = HikerRule(
      raw: {
        ...rule.raw,
        'detail_find_rule': code,
        'preRule': '',
      },
    );
    await _executeWithRule(
      codeRule,
      type: HikerExecutionType.detail,
      url: currentUrl,
      input: value,
      page: null,
    );
  }

  Future<void> goBack() async {
    if (history.isEmpty) return;
    final frame = history.removeLast();
    pageRule = frame.page;
    currentUrl = frame.url;
    title.value = frame.title;
    pageNumber.value = frame.pageNumber;
    await _execute(
      type: frame.type,
      url: frame.url,
      page: frame.page,
    );
  }

  void selectClass(String name, String url) {
    className = name;
    classUrl = url;
    refreshPage();
  }

  void selectArea(String name, String url) {
    areaName = name;
    areaUrl = url;
    refreshPage();
  }

  void selectYear(String name, String url) {
    yearName = name;
    yearUrl = url;
    refreshPage();
  }

  void selectSort(String name, String url) {
    sortName = name;
    sortUrl = url;
    refreshPage();
  }

  Future<void> loadNextPage() async {
    pageNumber.value++;
    await _execute(
      type: pageRule == null
          ? HikerExecutionType.home
          : HikerExecutionType.detail,
      url: currentUrl,
      page: pageRule,
      append: true,
    );
  }

  Future<void> _execute({
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    bool append = false,
  }) {
    return _executeWithRule(
      rule,
      type: type,
      url: url,
      page: page,
      append: append,
    );
  }

  Future<void> _executeWithRule(
    HikerRule executionRule, {
    required HikerExecutionType type,
    required String url,
    required HikerPageRule? page,
    String input = '',
    bool append = false,
  }) async {
    final generation = ++runGeneration;
    loading.value = true;
    error.value = '';
    try {
      final result = await runtime.execute(
        HikerExecutionContext(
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
          params: page?.params ?? const {},
          input: input,
          callbackKey: '${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      if (generation != runGeneration) return;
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
      error.value = caught.toString();
    } finally {
      if (generation == runGeneration) loading.value = false;
    }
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
    if (result.error != null) {
      error.value = result.error!;
      return;
    }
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
      items.addAll(result.items);
    } else {
      items.assignAll(result.items);
    }
  }

  void ruleTitleFallback(HikerRule executionRule) {
    if (title.value.isEmpty || title.value == rule.displayTitle) {
      title.value = executionRule.displayTitle;
    }
  }

  void _rememberCurrent() {
    history.add(
      _HikerPageFrame(
        type: pageRule == null
            ? HikerExecutionType.home
            : HikerExecutionType.detail,
        url: currentUrl,
        page: pageRule,
        title: title.value,
        pageNumber: pageNumber.value,
      ),
    );
  }

  static String _replaceKeyword(String value, String keyword) {
    final encoded = Uri.encodeQueryComponent(keyword);
    return value.replaceAll('**', encoded).replaceAll('%%', encoded);
  }

  static bool _isPictureItem(HikerItem item) {
    final type = item.colType;
    return type.startsWith('pic_') || type.startsWith('card_pic_');
  }

  static bool _looksLikeDirectMedia(String value) {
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
    }.contains(extension);
  }

  static bool _looksLikeDirectImage(String value) {
    return const {
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.bmp',
      '.avif',
    }.contains(_extension(value));
  }

  static String _extension(String value) {
    final path = Uri.tryParse(value)?.path ?? value;
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    if (dot <= slash) return '';
    return path.substring(dot).toLowerCase();
  }

  static _HikerMediaTarget? _parseMediaTarget(String raw) {
    var value = raw.trim();
    if (value.startsWith('video://')) {
      value = value.substring('video://'.length);
    }
    final headers = <String, String>{};
    final marker = value.lastIndexOf(';{');
    if (marker >= 0 && value.endsWith('}')) {
      try {
        final decoded = jsonDecode(value.substring(marker + 1));
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final headerValue = entry.value;
            if (headerValue != null) {
              headers[entry.key.toString()] = headerValue.toString();
            }
          }
          value = value.substring(0, marker);
        }
      } catch (_) {}
    }
    final headerMarker = value.indexOf('@headers=');
    if (headerMarker >= 0) {
      final jsonStart = value.indexOf('{', headerMarker);
      final jsonEnd = value.indexOf('}', jsonStart);
      if (jsonStart >= 0 && jsonEnd > jsonStart) {
        try {
          final decoded = jsonDecode(value.substring(jsonStart, jsonEnd + 1));
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              headers[entry.key.toString()] = entry.value?.toString() ?? '';
            }
          }
        } catch (_) {}
      }
      value = value.substring(0, headerMarker);
    }
    return _HikerMediaTarget(url: value, headers: headers);
  }

  static ({String baseUrl, String? ruleCode}) _splitRuleModifiers(String url) {
    final ruleIndex = url.indexOf('@rule=');
    final lazyIndex = url.indexOf('@lazyRule=');
    if (ruleIndex < 0 && lazyIndex < 0) {
      return (baseUrl: url, ruleCode: null);
    }
    final index = ruleIndex >= 0 ? ruleIndex : lazyIndex;
    final markerLength = ruleIndex >= 0 ? '@rule='.length : '@lazyRule='.length;
    final code = url.substring(index + markerLength);
    return (
      baseUrl: url.substring(0, index),
      ruleCode: code.startsWith('.js:') ? code.substring(1) : code,
    );
  }
}

class _HikerMediaTarget {
  const _HikerMediaTarget({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;
}

class _HikerPageFrame {
  const _HikerPageFrame({
    required this.type,
    required this.url,
    required this.page,
    required this.title,
    required this.pageNumber,
  });

  final HikerExecutionType type;
  final String url;
  final HikerPageRule? page;
  final String title;
  final int pageNumber;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
