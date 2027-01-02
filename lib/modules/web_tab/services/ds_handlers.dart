// lib/modules/web_tab/services/ds_handlers.dart
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/browser_ua.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/pan_drive/pan_cloud_entry.dart';
import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/services/media/web_media_link_utils.dart';
import 'package:yuanying/modules/web_tab/services/web_tab_ds_store.dart';
import 'package:yuanying/services/search_filter_service.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/storage.dart';

class DsHandlers {
  final InAppWebViewController controller;
  final RxBool isFullscreen;
  final ManualSourceItem? webSource;
  final List<WebHomePreparedExtension> extensionStates;
  final void Function(String mode)? onChromeChanged;
  final bool restrictBackToOrigin;
  final bool legacyViewportMode;

  String _chromeMode;
  String _restoreChromeMode;

  final _inlineEpisodes = <String, Map<String, dynamic>>{};
  final _resolvedInlineUrls = <String, String>{};

  /// 嗅探到的视频回调（由 WebTabPage 注入）
  void Function(String url, String title, Map<String, String> headers)?
  _onSniffedVideoCb;

  /// 网盘链接列表回调（由 WebTabPage 注入）
  void Function(List<Map<String, dynamic>> links)? _onCloudLinksCb;

  DsHandlers(
    this.controller, {
    RxBool? isFullscreen,
    this.webSource,
    this.extensionStates = const [],
    this.onChromeChanged,
    this.restrictBackToOrigin = false,
    this.legacyViewportMode = false,
    String initialChromeMode = 'normal',
  }) : isFullscreen = isFullscreen ?? false.obs,
       _chromeMode = initialChromeMode,
       _restoreChromeMode = initialChromeMode;

  /// 由 WebTabPage 接线
  void setSniffedVideoCallback(
    void Function(String url, String title, Map<String, String> headers)? cb,
  ) => _onSniffedVideoCb = cb;

  void setCloudLinksCallback(
    void Function(List<Map<String, dynamic>> links)? cb,
  ) => _onCloudLinksCb = cb;

  Future<Map<String, dynamic>> dispatchRaw(List<dynamic> args) async {
    if (args.isEmpty || args[0] is! Map) {
      return {'ok': false, 'error': 'invalid payload'};
    }
    final payload = Map<String, dynamic>.from(args[0] as Map);
    final method = payload['method']?.toString() ?? '';
    final callArgs = payload['args'];
    try {
      final data = await _dispatch(method, callArgs);
      return {'ok': true, 'data': data};
    } catch (e) {
      debugPrint('[DsHandlers] $method 失败: $e');
      return {'ok': false, 'error': e.toString()};
    }
  }

  Future<dynamic> _dispatch(String method, dynamic args) async {
    final a = (args is List) ? args : <dynamic>[];
    switch (method) {
      case 'req':
        return _req(a);
      case 'toast':
        return _toast(a);
      case 'openVod':
        return _openVod(a);
      case 'openLive':
        return _openLive();
      case 'openKeep':
        return _openKeep();
      case 'openSetting':
        return _openSetting();
      case 'search':
        return _search(a);
      case 'vod':
        return _vod(a);
      case 'play':
        return _play(a);
      case 'vodInline':
        return _vodInline(a);
      case 'fullscreen':
        return _fullscreen(a);
      case 'tab':
        return _tab(a);
      case 'back':
        return _back();
      case 'reload':
        return _reload();
      case 'replay':
        return _reload();
      case 'store.get':
        return _storeGet(a);
      case 'store.set':
        return _storeSet(a);
      case 'store.del':
        return _storeDel(a);
      case 'device':
        return _device();
      case 'site':
        return _site();
      case 'config':
        return _config();
      case 'history':
        return _history();
      case 'viewport':
        return _viewport();
      case 'extInfo':
        return _extInfo();
      case 'extLog':
        return _extLog(a);
      case 'ui.setChrome':
        return _setChrome(a);
      case 'ui.restoreChrome':
        return _restoreChrome();
      case 'ui.setToolbar':
        return _setToolbar(a);
      case 'pan.check':
        return <Map<String, dynamic>>[];

      // ★ 嗅探 / 网盘推送
      case 'sniffedVideo':
        return _onSniffedVideo(a);
      case 'showSniffedVideo':
        return _onSniffedVideo(a);
      case 'reportCloudLinks':
        return _onReportCloudLinks(a);
      case 'showCloudPush':
        return _onShowCloudPush(a);
      case 'pan.play':
        return _onPanPlay(a);

      case '__resolveDone':
        return true;
      default:
        throw Exception('unsupported method: $method');
    }
  }

  // ============================================================
  // 嗅探 / 网盘
  // ============================================================
  Future<bool> _onSniffedVideo(List a) async {
    if (a.isEmpty || a[0] is! Map) return false;
    final data = Map<String, dynamic>.from(a[0] as Map);
    final url = data['url']?.toString() ?? '';
    final title = data['title']?.toString() ?? '';
    final headers = normalizeWebRequestHeaders(data['headers']);
    if (url.isEmpty) return false;
    _onSniffedVideoCb?.call(url, title, headers);
    return true;
  }

  Future<bool> _onReportCloudLinks(List a) async {
    if (a.isEmpty || a[0] is! List) return false;
    final links = (a[0] as List).whereType<Map>().map(_stringMap).toList();
    if (links.isEmpty) return false;
    _onCloudLinksCb?.call(links);
    return true;
  }

  Future<bool> _onShowCloudPush(List a) async {
    if (a.isEmpty || a[0] is! Map) return false;
    _onCloudLinksCb?.call([Map<String, dynamic>.from(a[0] as Map)]);
    return true;
  }

  /// 网盘点击推送播放：构造详情页走原生播放路径
  Future<bool> _onPanPlay(List a) async {
    if (a.isEmpty || a[0] is! Map) return false;
    final data = Map<String, dynamic>.from(a[0] as Map);
    final url = (data['url']?.toString() ?? '').replaceFirst(
      RegExp(r'^push://', caseSensitive: false),
      '',
    );
    final rawTitle = data['title']?.toString().trim() ?? '';
    final title = rawTitle.isEmpty ? '网盘播放' : rawTitle;
    final pic = data['pic']?.toString() ?? '';
    final wallPic = data['wallPic']?.toString() ?? '';
    if (url.isEmpty) return false;

    Future<bool> openOnline() async {
      try {
        if (Get.isRegistered<SourceManager>()) {
          final pushAgent = Get.find<SourceManager>().pushAgentSite;
          if (pushAgent != null) {
            final api = pushAgent['api']?.toString() ?? '';
            final password =
                data['password']?.toString() ??
                data['pwd']?.toString() ??
                Uri.tryParse(api)?.queryParameters['pwd'] ??
                'tinydust';
            Get.toNamed(
              AppPages.detail,
              arguments: {
                'vodId': url,
                'pwd': password,
                'site': pushAgent,
                if (title.isNotEmpty) 'directTitle': title,
                if (pic.isNotEmpty) 'vodPic': pic,
                if (wallPic.isNotEmpty) 'wallPic': wallPic,
              },
            );
            return true;
          }
        }
      } catch (_) {}

      final detail = VideoDetail(
        vodId: 'pan_${DateTime.now().millisecondsSinceEpoch}',
        vodName: title,
        vodPic: pic,
        typeName: '网盘',
        playSources: [
          PlaySource(
            name: '网盘',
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
          'vodPic': pic,
          if (wallPic.isNotEmpty) 'wallPic': wallPic,
          'sourceName': '网盘',
          'isDirectPushMode': true,
        },
      );
      return false;
    }

    final context = Get.context;
    if (context != null) {
      final handled = await openPanCloudEntry(
        context: context,
        content: url,
        openOnline: () async {
          await openOnline();
        },
      );
      if (handled) return true;
    }
    await openOnline();
    return true;
  }

  // ============================================================
  // 网络 / UI / 存储 / 播放（原逻辑）
  // ============================================================
  Future<Map<String, dynamic>> _req(List a) async {
    final url = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (url.isEmpty) throw Exception('url 不能为空');
    final opts = (a.length > 1 && a[1] is Map)
        ? Map<String, dynamic>.from(a[1] as Map)
        : <String, dynamic>{};

    final headers = <String, String>{};
    final rawHeaders = opts['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        headers[k.toString()] = v.toString();
      });
    }
    if (!headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] = BrowserUa.platform;
    }

    final method = (opts['method'] ?? 'GET').toString().toUpperCase();
    final timeoutSec = ((opts['timeout'] as num?)?.toInt() ?? 30).clamp(1, 120);
    final rt = (opts['responseType'] ?? 'text').toString();
    final credentials = opts['credentials']?.toString() ?? '';

    if (credentials == 'include' &&
        !headers.keys.any((k) => k.toLowerCase() == 'cookie')) {
      try {
        final cookies = await CookieManager.instance().getCookies(
          url: WebUri(url),
        );
        if (cookies.isNotEmpty) {
          headers['Cookie'] = cookies
              .map((e) => '${e.name}=${e.value}')
              .join('; ');
        }
      } catch (_) {}
    }

    Response<dynamic> resp;
    final requestBody = method == 'GET' || method == 'HEAD'
        ? null
        : opts['body'] ?? opts['data'];
    try {
      resp = await HttpClientFactory.dio.request(
        url,
        data: requestBody,
        options: Options(
          method: method,
          headers: headers,
          responseType: rt == 'json'
              ? ResponseType.json
              : rt == 'bytes' || rt == 'base64'
              ? ResponseType.bytes
              : ResponseType.plain,
          sendTimeout: Duration(seconds: timeoutSec),
          receiveTimeout: Duration(seconds: timeoutSec),
        ),
      );
    } on DioException catch (e) {
      resp =
          e.response ??
          Response(
            requestOptions: e.requestOptions,
            statusCode: 500,
            data: e.message,
          );
    }

    final responseBody = rt == 'base64' && resp.data is List<int>
        ? base64Encode(resp.data as List<int>)
        : resp.data;
    final status = resp.statusCode ?? 0;
    final ok = status >= 200 && status < 400;
    return {
      'status': status,
      'ok': ok,
      'url': resp.requestOptions.uri.toString(),
      'body': responseBody,
      'headers': resp.headers.map.map((k, v) => MapEntry(k, v.join(', '))),
      'cookies': <Map<String, dynamic>>[],
      if (!ok) 'error': resp.data?.toString() ?? 'request failed',
    };
  }

  Future<bool> _toast(List a) async {
    final msg = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (msg.isNotEmpty) SmartDialog.showToast(msg);
    return true;
  }

  Future<bool> _fullscreen(List a) async {
    final on = a.isNotEmpty && (a[0] == true || a[0] == 1);
    isFullscreen.value = on;
    return true;
  }

  Future<bool> _tab(List a) async {
    final name = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (name.isEmpty || !Get.isRegistered<MainController>()) return false;
    final mc = Get.find<MainController>();
    final idx = mc.navigationBars.indexWhere((t) => t.name == name);
    if (idx < 0) return false;
    mc.switchPage(idx);
    return true;
  }

  Future<bool> _back() => navigateBack(allowExit: true);

  Future<bool> navigateBack({bool allowExit = false}) async {
    if (!restrictBackToOrigin) {
      if (await controller.canGoBack()) {
        await controller.goBack();
        return true;
      }
      if (!allowExit) return false;
      Get.back();
      return true;
    }
    try {
      final history = await controller.getCopyBackForwardList();
      final currentIndex = history?.currentIndex;
      final items = history?.list;
      if (currentIndex != null &&
          items != null &&
          currentIndex > 0 &&
          currentIndex < items.length) {
        final currentUrl = items[currentIndex].url?.toString() ?? '';
        final previousUrl = items[currentIndex - 1].url?.toString() ?? '';
        if (_sameOrigin(currentUrl, previousUrl) &&
            !_isWebHomeRoot(currentUrl)) {
          await controller.goBack();
          return true;
        }
      }
    } catch (_) {}
    if (!allowExit) return false;
    Get.back();
    return true;
  }

  bool _sameOrigin(String left, String right) {
    final a = Uri.tryParse(left);
    final b = Uri.tryParse(right);
    if (a == null || b == null) return false;
    int effectivePort(Uri uri) {
      if (uri.hasPort) return uri.port;
      if (uri.scheme == 'https') return 443;
      if (uri.scheme == 'http') return 80;
      return 0;
    }

    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        effectivePort(a) == effectivePort(b);
  }

  bool _isWebHomeRoot(String currentUrl) {
    final source = webSource;
    if (source == null) return false;
    final runtime = source.runtimeSite;
    final home =
        [
              runtime?['homePage'],
              runtime?['home_page'],
              runtime?['webHome'],
              runtime?['web_home'],
              runtime?['api'],
              source.path,
            ]
            .map((e) => e?.toString().trim() ?? '')
            .firstWhere(
              (e) => e.isNotEmpty,
              orElse: () => '',
            );
    if (home.isEmpty) return false;
    var normalizedHome = home;
    while (normalizedHome.toLowerCase().startsWith('web://')) {
      normalizedHome = normalizedHome.substring('web://'.length).trim();
    }
    if (normalizedHome.isNotEmpty && !normalizedHome.contains('://')) {
      normalizedHome = 'https://$normalizedHome';
    }
    final current = Uri.tryParse(currentUrl);
    final expected = Uri.tryParse(normalizedHome);
    if (current == null || expected == null) return false;
    final normalizedCurrentQuery = Map<String, String>.from(
      current.queryParameters,
    )..removeWhere((key, _) => key == '_fm_reload' || key == '_fm_restore');
    final normalizedExpectedQuery = Map<String, String>.from(
      expected.queryParameters,
    )..removeWhere((key, _) => key == '_fm_reload' || key == '_fm_restore');
    final currentPath = current.path.isEmpty ? '/' : current.path;
    final expectedPath = expected.path.isEmpty ? '/' : expected.path;
    return _sameOrigin(currentUrl, normalizedHome) &&
        currentPath == expectedPath &&
        normalizedCurrentQuery.length == normalizedExpectedQuery.length &&
        normalizedCurrentQuery.entries.every(
          (entry) => normalizedExpectedQuery[entry.key] == entry.value,
        );
  }

  Future<bool> _reload() async {
    await controller.reload();
    return true;
  }

  bool _switchTabByName(String name) {
    if (!Get.isRegistered<MainController>()) return false;
    final mc = Get.find<MainController>();
    final idx = mc.navigationBars.indexWhere((t) => t.name == name);
    if (idx < 0) return false;
    mc.switchPage(idx);
    return true;
  }

  Future<bool> _openHome() async => _switchTabByName('home');

  Future<bool> _openLive() async => _switchTabByName('live');

  Future<bool> _openKeep() async {
    Get.toNamed(AppPages.history);
    return true;
  }

  Future<bool> _openSetting() async {
    Get.toNamed(AppPages.setting);
    return true;
  }

  Future<bool> _search(List a) async {
    final kw = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (kw.isEmpty) return false;

    final opts = (a.length > 1 && a[1] is Map)
        ? Map<String, dynamic>.from(a[1] as Map)
        : <String, dynamic>{};
    final direct = opts['direct'] == true;

    if (!direct) {
      Get.toNamed(AppPages.search, arguments: {'keyword': kw});
      return true;
    }

    List<String> sources = [];
    bool onlyDefault = false;
    if (Get.isRegistered<SearchFilterService>()) {
      final filter = Get.find<SearchFilterService>();
      sources = filter.enabledSourceKeyList;
      onlyDefault = filter.onlyDefaultSource.value;
    }

    if (sources.isEmpty) {
      Get.toNamed(AppPages.search, arguments: {'keyword': kw});
      return true;
    }

    Get.toNamed(
      AppPages.searchResult,
      arguments: {
        'keyword': kw,
        'sources': sources,
        'onlyDefault': onlyDefault,
      },
    );
    return true;
  }

  Future<bool> _vod(List a) async {
    final siteKey = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    final vodId = a.length > 1 ? a[1]?.toString() ?? '' : '';
    final title = a.length > 2 ? a[2]?.toString() ?? '' : '';
    final pic = a.length > 3 ? a[3]?.toString() ?? '' : '';
    final options = a.length > 4 && a[4] is Map
        ? Map<String, dynamic>.from(a[4] as Map)
        : <String, dynamic>{};
    if (siteKey.isEmpty) throw Exception('vod: siteKey 缺失');
    if (vodId.isEmpty) throw Exception('vod: vodId 缺失');

    final site = _findSite(siteKey);
    if (site == null) throw Exception('vod: 未找到源 $siteKey');

    String pwd = 'tinydust';
    final ext = site['ext'];
    if (ext is Map && ext['pwd'] != null) {
      pwd = ext['pwd'].toString();
    }

    Get.toNamed(
      AppPages.detail,
      arguments: {
        'vodId': vodId,
        'pwd': pwd,
        'site': site,
        if (title.isNotEmpty) 'directTitle': title,
        if (pic.isNotEmpty) 'vodPic': pic,
        if (options['wallPic'] != null) 'wallPic': options['wallPic'],
      },
    );
    return true;
  }

  Map<String, dynamic>? _findSite(String siteKey) {
    if (!Get.isRegistered<SourceManager>()) return null;
    final sm = Get.find<SourceManager>();
    for (final s in sm.sites) {
      if (s['key']?.toString() == siteKey) return s;
    }
    return null;
  }

  Future<dynamic> _storeGet(List a) async {
    final k = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    final ns = a.length > 1 ? a[1]?.toString() ?? '' : '';
    if (k.isEmpty) return null;
    return WebTabDsStore.get(ns, k);
  }

  Future<bool> _storeSet(List a) async {
    final k = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    final v = a.length > 1 ? a[1] : null;
    final ns = a.length > 2 ? a[2]?.toString() ?? '' : '';
    if (k.isEmpty) return false;
    await WebTabDsStore.set(ns, k, v);
    return true;
  }

  Future<bool> _storeDel(List a) async {
    final k = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    final ns = a.length > 1 ? a[1]?.toString() ?? '' : '';
    if (k.isEmpty) return false;
    await WebTabDsStore.delete(ns, k);
    return true;
  }

  Future<bool> _openVod(List a) async {
    if (a.isEmpty || a[0] == null || a[0] is! Map) {
      return _openHome();
    }
    final raw = Map<String, dynamic>.from(a[0] as Map);
    _inlineEpisodes.clear();
    _resolvedInlineUrls.clear();

    final playSources = <PlaySource>[];

    final topEpisodes = raw['episodes'];
    if (topEpisodes is List && topEpisodes.isNotEmpty) {
      final normalized = _expandInlineEpisodes(
        topEpisodes,
      ).where((e) => (e['url']?.toString() ?? '').isNotEmpty).toList();
      await _preResolveInlineEpisode(normalized, raw['mark']?.toString());
      final eps = <Episode>[];
      for (final ep in normalized) {
        eps.add(_toEpisode(ep, '内联'));
      }
      if (eps.isNotEmpty) {
        playSources.add(PlaySource(name: '内联', episodes: eps));
      }
    }

    final lines = raw['lines'];
    if (lines is List && lines.isNotEmpty) {
      for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
        final line = lines[lineIndex];
        if (line is! Map) continue;
        final rawLineName = line['name']?.toString().trim() ?? '';
        final lineName = rawLineName.isEmpty
            ? '线路${lineIndex + 1}'
            : rawLineName;
        final eps = <Episode>[];
        final episodes = line['episodes'];
        if (episodes is List) {
          final normalized = _expandInlineEpisodes(
            episodes,
          ).where((e) => (e['url']?.toString() ?? '').isNotEmpty).toList();
          if (eps.isEmpty && playSources.isEmpty) {
            await _preResolveInlineEpisode(
              normalized,
              raw['mark']?.toString(),
            );
          }
          for (final ep in normalized) {
            eps.add(_toEpisode(ep, lineName));
          }
        }
        if (eps.isNotEmpty) {
          playSources.add(PlaySource(name: lineName, episodes: eps));
        }
      }
    }

    if (playSources.isEmpty) {
      final fromList = (raw['vod_play_from']?.toString() ?? '').split(r'$$$');
      final urlList = (raw['vod_play_url']?.toString() ?? '').split(r'$$$');
      for (int i = 0; i < fromList.length && i < urlList.length; i++) {
        final ln = fromList[i].isEmpty ? '线路${i + 1}' : fromList[i];
        final eps = <Episode>[];
        for (final part in urlList[i].split('#')) {
          if (part.isEmpty) continue;
          final idx = part.indexOf(r'$');
          if (idx > 0) {
            eps.add(
              Episode(
                name: part.substring(0, idx),
                url: part.substring(idx + 1),
              ),
            );
          } else {
            eps.add(Episode(name: part, url: part));
          }
        }
        if (eps.isNotEmpty) {
          playSources.add(PlaySource(name: ln, episodes: eps));
        }
      }
    }

    if (playSources.isEmpty) throw Exception('openVod: 无剧集');

    final rawDetailTitle = raw['vod_name']?.toString().trim().isNotEmpty == true
        ? raw['vod_name'].toString().trim()
        : raw['title']?.toString().trim() ?? '';
    final detailTitle = rawDetailTitle.isEmpty ? 'Web 播放' : rawDetailTitle;
    final detail = VideoDetail(
      vodId:
          raw['vod_id']?.toString() ??
          raw['id']?.toString() ??
          'web_${DateTime.now().millisecondsSinceEpoch}',
      vodName: detailTitle,
      vodPic: raw['vod_pic']?.toString() ?? raw['pic']?.toString() ?? '',
      vodRemarks: raw['vod_remarks']?.toString(),
      vodActor: raw['vod_actor']?.toString(),
      vodContent: raw['vod_content']?.toString() ?? raw['desc']?.toString(),
      vodDirector: raw['vod_director']?.toString(),
      vodYear: raw['vod_year']?.toString(),
      vodArea: raw['vod_area']?.toString(),
      typeName: raw['type_name']?.toString() ?? 'Web 源',
      playSources: playSources,
    );

    final mark = raw['mark']?.toString() ?? '';
    final first = playSources.first;
    int startIdx = 0;
    if (mark.isNotEmpty) {
      final idx = first.episodes.indexWhere((e) => e.name == mark);
      if (idx >= 0) startIdx = idx;
    }

    Get.toNamed(
      AppPages.detail,
      arguments: {
        'isPush': true,
        'directUrl': first.episodes[startIdx].url,
        'directTitle': first.episodes[startIdx].name,
        'videoDetail': detail,
        'sourceName': detail.typeName,
        'isDirectPushMode': true,
        if (raw['headers'] is Map)
          'headers': Map<String, dynamic>.from(raw['headers'] as Map),
        'webResolver': _resolveInlineUrl,
      },
    );
    return true;
  }

  Future<bool> _vodInline(List a) {
    if (a.isEmpty || a[0] is! Map) {
      throw const FormatException('vodInline 缺少有效数据');
    }
    return _openVod(a);
  }

  Map<String, dynamic> _normalizeInlineEpisode(
    Map<String, dynamic> episode,
  ) {
    final name =
        episode['name']?.toString() ??
        episode['label']?.toString() ??
        episode['title']?.toString() ??
        '';
    final pageUrl =
        episode['pageUrl']?.toString() ?? episode['href']?.toString() ?? '';
    final url =
        episode['mediaUrl']?.toString() ??
        episode['url']?.toString() ??
        pageUrl;
    final normalized = <String, dynamic>{
      ...episode,
      'name': name.isEmpty ? '正片' : name,
      'url': url,
      if (pageUrl.isNotEmpty) 'pageUrl': pageUrl,
    };
    if (url.isNotEmpty) {
      _inlineEpisodes[url] = normalized;
    }
    if (pageUrl.isNotEmpty) {
      _inlineEpisodes[pageUrl] = normalized;
    }
    return normalized;
  }

  Iterable<Map<String, dynamic>> _expandInlineEpisodes(
    List<dynamic> raw,
  ) sync* {
    for (final item in raw) {
      if (item is Map) {
        yield _normalizeInlineEpisode(Map<String, dynamic>.from(item));
      } else if (item is String && item.trim().isNotEmpty) {
        final url = item.trim();
        yield _normalizeInlineEpisode({
          'name': '正片',
          'url': url,
        });
      }
    }
  }

  Episode _toEpisode(Map<String, dynamic> data, String line) {
    return Episode(
      name: data['name']?.toString() ?? '正片',
      url: data['url']?.toString() ?? '',
      flag: line,
    );
  }

  Future<void> _preResolveInlineEpisode(
    List<Map<String, dynamic>> episodes,
    String? mark,
  ) async {
    if (episodes.isEmpty) return;
    final markText = mark?.trim() ?? '';
    Map<String, dynamic> selected = episodes.first;
    for (final episode in episodes) {
      if (episode['active'] == true) {
        selected = episode;
        break;
      }
      if (markText.isNotEmpty &&
          (episode['name']?.toString() == markText ||
              episode['title']?.toString() == markText)) {
        selected = episode;
      }
    }
    final resolved = await _resolveInlineEpisode(selected);
    if (resolved == null) return;
    final url = resolved['url']?.toString() ?? '';
    if (url.isEmpty) return;
    _cacheInlineResolution(selected, url);
    selected['url'] = url;
    _inlineEpisodes[url] = selected;
  }

  Future<Map<String, dynamic>?> _resolveInlineEpisode(
    Map<String, dynamic> episode,
  ) async {
    final mediaUrl = episode['mediaUrl']?.toString() ?? '';
    if (mediaUrl.isNotEmpty) {
      return {...episode, 'url': mediaUrl};
    }
    try {
      final result = await controller.callAsyncJavaScript(
        functionBody: '''
const resolver = window.__fmWebHomeInlineResolver;
if (typeof resolver !== 'function') return null;
return await resolver(episode);
''',
        arguments: {'episode': Map<String, dynamic>.from(episode)},
      );
      if (result?.error != null) return null;
      final value = result?.value;
      if (value is Map) {
        return {
          ...episode,
          ...Map<String, dynamic>.from(value),
        };
      }
      if (value is String && value.isNotEmpty) {
        return {...episode, 'url': value};
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _resolveInlineUrl(String url) async {
    final cached = _resolvedInlineUrls[url];
    if (cached != null && cached.isNotEmpty) return cached;
    var episode = _inlineEpisodes[url];
    if (episode == null) {
      for (final candidate in _inlineEpisodes.values) {
        if (candidate['pageUrl']?.toString() == url ||
            candidate['href']?.toString() == url) {
          episode = candidate;
          break;
        }
      }
    }
    if (episode == null) return null;
    final resolved = await _resolveInlineEpisode(episode);
    if (resolved == null) return null;
    final mediaUrl = resolved['url']?.toString() ?? '';
    if (mediaUrl.isEmpty) return null;
    _cacheInlineResolution(episode, mediaUrl);
    episode['url'] = mediaUrl;
    _inlineEpisodes[mediaUrl] = episode;
    return mediaUrl;
  }

  void _cacheInlineResolution(Map<String, dynamic> episode, String mediaUrl) {
    for (final entry in _inlineEpisodes.entries) {
      if (identical(entry.value, episode)) {
        _resolvedInlineUrls[entry.key] = mediaUrl;
      }
    }
    final sourceUrl = episode['url']?.toString() ?? '';
    final pageUrl = episode['pageUrl']?.toString() ?? '';
    if (sourceUrl.isNotEmpty) _resolvedInlineUrls[sourceUrl] = mediaUrl;
    if (pageUrl.isNotEmpty) _resolvedInlineUrls[pageUrl] = mediaUrl;
  }

  Future<bool> _play(List a) async {
    final url = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (url.isEmpty) return false;
    final rawTitle = a.length > 1 ? a[1]?.toString().trim() ?? '' : '';
    final title = rawTitle.isEmpty ? '直链播放' : rawTitle;
    final opts = a.length > 2 && a[2] is Map
        ? Map<String, dynamic>.from(a[2] as Map)
        : <String, dynamic>{};
    final rawHeaders = opts['headers'];
    final headers = rawHeaders is Map
        ? rawHeaders.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          )
        : <String, String>{};
    if (opts['credentials'] == 'include' &&
        !headers.keys.any((key) => key.toLowerCase() == 'cookie')) {
      try {
        final cookies = await CookieManager.instance().getCookies(
          url: WebUri(url),
        );
        if (cookies.isNotEmpty) {
          headers['Cookie'] = cookies
              .map((e) => '${e.name}=${e.value}')
              .join('; ');
        }
      } catch (_) {}
    }
    final pic = opts['pic']?.toString() ?? '';
    final wallPic = opts['wallPic']?.toString() ?? '';
    final detail = VideoDetail(
      vodId: 'web_play_${DateTime.now().millisecondsSinceEpoch}',
      vodName: title,
      vodPic: pic,
      typeName: 'Web 源',
      playSources: [
        PlaySource(
          name: '直链',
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
        'vodPic': pic,
        if (wallPic.isNotEmpty) 'wallPic': wallPic,
        'sourceName': 'Web 源',
        'isDirectPushMode': true,
      },
    );
    return true;
  }

  // ===== 信息 =====
  String _stableUuid() {
    try {
      final box = Hive.box('app_settings');
      final cached = box.get(SettingBoxKey.webTabDsUuid) as String?;
      if (cached != null && cached.length == 32) return cached;
      final generated = List.generate(
        32,
        (_) => '0123456789abcdef'[DateTime.now().microsecondsSinceEpoch % 16],
      ).join();
      box.put(SettingBoxKey.webTabDsUuid, generated);
      return generated;
    } catch (_) {
      return '00000000000000000000000000000000';
    }
  }

  Future<Map<String, dynamic>> _device() async => {
    'uuid': _stableUuid(),
    'name': '源影客户端',
    'ip': '127.0.0.1',
    'type': 1,
    'serial': '',
    'eth': '',
    'wlan': '',
    'time': DateTime.now().millisecondsSinceEpoch,
  };

  Future<Map<String, dynamic>> _site() async {
    final currentWebSource = webSource;
    if (currentWebSource != null) {
      final runtime = currentWebSource.runtimeSite;
      final homePage =
          [
                runtime?['homePage'],
                runtime?['home_page'],
                runtime?['webHome'],
                runtime?['web_home'],
                runtime?['api'],
                currentWebSource.path,
              ]
              .map((e) => e?.toString().trim() ?? '')
              .firstWhere(
                (e) => e.isNotEmpty,
                orElse: () => '',
              );
      var normalized = homePage.trim();
      while (normalized.toLowerCase().startsWith('web://')) {
        normalized = normalized.substring('web://'.length).trim();
      }
      if (normalized.isNotEmpty && !normalized.contains('://')) {
        normalized = 'https://$normalized';
      }
      final headerRaw = runtime?['header'] ?? runtime?['headers'];
      return {
        'key': currentWebSource.webHomeKey,
        'name': currentWebSource.displayName,
        'homePage': normalized,
        'type': (runtime?['type'] as num?)?.toInt() ?? 3,
        'header': headerRaw is Map
            ? Map<String, dynamic>.from(headerRaw)
            : <String, dynamic>{},
      };
    }
    Map<String, dynamic>? site;
    try {
      if (Get.isRegistered<SourceManager>()) {
        site = Get.find<SourceManager>().currentSite.value;
      }
    } catch (_) {}
    return {
      'key': site?['key']?.toString() ?? '',
      'name': site?['name']?.toString() ?? '',
      'homePage': site?['api']?.toString() ?? '',
      'type': 3,
      'header': <String, dynamic>{},
    };
  }

  Future<Map<String, dynamic>> _config() async => {
    'id': 'yuanying',
    'url': '',
    'desc': '源影',
    'driveCheck': false,
  };

  Future<List<Map<String, dynamic>>> _history() async {
    try {
      final list = GStorage.getHistory();
      return list.map((e) {
        final m = Map<String, dynamic>.from(e);
        return <String, dynamic>{
          'key': m['vod_id']?.toString() ?? '',
          'vodName': m['vod_name']?.toString() ?? '',
          'vodPic': m['vod_pic']?.toString() ?? '',
          'vodRemarks': m['vod_remarks']?.toString() ?? '',
          'vodFlag': m['type_name']?.toString() ?? '',
          'createTime': (m['watchTime'] as num?)?.toInt() ?? 0,
          'opening': 0,
          'ending': 0,
          'position': 0,
          'duration': 0,
          'episodeUrl': '',
          'revSort': false,
          'revPlay': false,
          'speed': 1.0,
          'scale': 1.0,
          'cid': 0,
          'siteKey': m['site_key']?.toString() ?? '',
          'episodeIndex': 0,
          'lineIndex': 0,
        };
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> _viewport() async {
    final ctx = Get.context;
    if (ctx == null) {
      return {
        'width': 0,
        'height': 0,
        'safeTop': 0,
        'safeRight': 0,
        'safeBottom': 0,
        'safeLeft': 0,
        'safeBottomMax': 0,
        'keyboardBottom': 0,
        'chromeMode': _effectiveChromeMode,
        'safeInsets': {'top': 0, 'bottom': 0, 'left': 0, 'right': 0},
        'gestureLeft': 0,
        'gestureRight': 0,
        'gestureBottom': 0,
        'statusBarHeight': 0,
        'navigationBarHeight': 0,
        'systemBarsHidden': isFullscreen.value,
      };
    }
    final mq = MediaQuery.of(ctx);
    var width = mq.size.width;
    var height = mq.size.height;
    try {
      final viewport = await controller.evaluateJavascript(
        source:
            '[window.innerWidth || document.documentElement.clientWidth || 0, '
            'window.innerHeight || document.documentElement.clientHeight || 0]',
      );
      if (viewport is List && viewport.length >= 2) {
        final measuredWidth = (viewport[0] as num?)?.toDouble();
        final measuredHeight = (viewport[1] as num?)?.toDouble();
        if (measuredWidth != null && measuredWidth > 0) width = measuredWidth;
        if (measuredHeight != null && measuredHeight > 0) {
          height = measuredHeight;
        }
      }
    } catch (_) {}
    final effectiveChromeMode = _effectiveChromeMode;
    final usesWideChrome =
        effectiveChromeMode == 'edge' ||
        effectiveChromeMode == 'immersive' ||
        effectiveChromeMode == 'fullscreen';
    final safeTop = usesWideChrome ? mq.padding.top : 0.0;
    final safeLeft = usesWideChrome ? mq.padding.left : 0.0;
    final safeRight = usesWideChrome ? mq.padding.right : 0.0;
    return {
      'width': width,
      'height': height,
      'safeTop': safeTop,
      'safeRight': safeRight,
      'safeBottom': mq.padding.bottom,
      'safeLeft': safeLeft,
      'safeBottomMax': mq.viewPadding.bottom,
      'safeInsets': {
        'top': safeTop,
        'bottom': mq.padding.bottom,
        'left': safeLeft,
        'right': safeRight,
      },
      'gestureLeft': 0,
      'gestureRight': 0,
      'gestureBottom': mq.padding.bottom,
      'statusBarHeight': mq.padding.top,
      'navigationBarHeight': mq.padding.bottom,
      'keyboardBottom': mq.viewInsets.bottom,
      'chromeMode': effectiveChromeMode,
      'systemBarsHidden': isFullscreen.value,
    };
  }

  String get _effectiveChromeMode {
    if (isFullscreen.value && _chromeMode == 'normal') return 'fullscreen';
    if (legacyViewportMode && _chromeMode == 'normal') return 'edge';
    return _chromeMode;
  }

  Future<Map<String, dynamic>> _extInfo() async {
    final site = await _site();
    final matched = extensionStates
        .where(
          (e) =>
              e.state == WebHomeExtensionState.matched ||
              e.state == WebHomeExtensionState.ready ||
              e.state == WebHomeExtensionState.injected,
        )
        .length;
    final ready = extensionStates
        .where(
          (e) =>
              e.state == WebHomeExtensionState.ready ||
              e.state == WebHomeExtensionState.injected,
        )
        .length;
    return {
      'siteKey': site['key'] ?? '',
      'siteName': site['name'] ?? '',
      'homePage': site['homePage'] ?? '',
      'enabled': WebHomeStore.enabled,
      'matched': matched > 0,
      'ready': ready > 0,
      'matchedCount': matched,
      'readyCount': ready,
    };
  }

  Future<bool> _extLog(List a) async {
    final message = a.isNotEmpty ? a[0]?.toString() ?? '' : '';
    if (message.isEmpty) return false;
    final data = a.length > 1 && a[1] is Map
        ? Map<String, dynamic>.from(a[1] as Map)
        : <String, dynamic>{};
    await WebHomeStore.appendExtensionLog({
      'siteKey': webSource?.sourceKey ?? webSource?.id ?? '',
      'message': message,
      'data': data,
    });
    return true;
  }

  Future<bool> _setChrome(List a) async {
    // 旧 HTML/.web.json 只保留视口兼容，不允许页面脚本改变原生 chrome。
    // 新的在线 WebHome 源没有 legacyViewportMode，可以正常调用 setChrome。
    if (legacyViewportMode) return true;
    final raw = a.isNotEmpty && a[0] is Map
        ? Map<String, dynamic>.from(a[0] as Map)
        : <String, dynamic>{};
    final mode = raw['mode']?.toString() ?? '';
    if (mode.isNotEmpty) {
      _restoreChromeMode = _chromeMode == 'immersive'
          ? _restoreChromeMode
          : _chromeMode;
      _chromeMode = mode;
      onChromeChanged?.call(mode);
    }
    return true;
  }

  Future<bool> _restoreChrome() async {
    if (legacyViewportMode) return true;
    _chromeMode = _restoreChromeMode;
    onChromeChanged?.call(_chromeMode);
    return true;
  }

  Future<bool> _setToolbar(List a) {
    final visible = a.isNotEmpty && (a[0] == true || a[0] == 1);
    return _setChrome([
      {'mode': visible ? _restoreChromeMode : 'immersive'},
    ]);
  }

  static Map<String, dynamic> _stringMap(Map value) =>
      Map<String, dynamic>.from(value);
}
