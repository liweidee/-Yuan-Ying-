import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:yuanying/services/media/web_media_sniff_script.dart';

class HikerSniffedMedia {
  const HikerSniffedMedia({
    required this.url,
    required this.headers,
    required this.sourceUrl,
  });

  final String url;
  final Map<String, String> headers;
  final String sourceUrl;
}

abstract final class HikerWebViewRunner {
  static Future<String> fetchCode(
    String url, {
    Map<String, String> headers = const {},
    String? userAgent,
    Duration timeout = const Duration(seconds: 30),
  }) {
    return _run(
      url,
      headers: headers,
      userAgent: userAgent,
      timeout: timeout,
      acceptValue: _isUsableFetchedHtml,
      evaluate:
          'document.documentElement ? document.documentElement.outerHTML : ""',
    );
  }

  static bool _isUsableFetchedHtml(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    return !lower.contains('<title>just a moment...</title>') &&
        !lower.contains('cf-mitigated') &&
        !lower.contains('/cdn-cgi/challenge-platform/');
  }

  static Future<String> executeRule(
    String url,
    String code, {
    Map<String, String> headers = const {},
    String? userAgent,
    Duration timeout = const Duration(seconds: 30),
    String initScript = '',
    bool injectAtDocumentStart = false,
    Duration pollInterval = const Duration(milliseconds: 250),
  }) {
    return _run(
      url,
      headers: headers,
      userAgent: userAgent,
      timeout: timeout,
      initScript: initScript,
      injectAtDocumentStart: injectAtDocumentStart,
      repeatUntilNonEmpty: true,
      pollInterval: pollInterval,
      evaluate:
          '''(() => {
        try {
          const value = eval(${jsonEncode(code)});
          if (value == null) return '';
          return typeof value === 'string' ? value : JSON.stringify(value);
        } catch (_) {
          return '';
        }
      })()''',
    );
  }

  static Future<HikerSniffedMedia?> sniffMedia(
    String url, {
    Map<String, String> headers = const {},
    String? userAgent,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final created = Completer<InAppWebViewController>();
    final result = Completer<HikerSniffedMedia?>();
    final handlerName =
        'hikerSniff${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    HeadlessInAppWebView? headless;
    Timer? settleTimer;
    Timer? timeoutTimer;
    HikerSniffedMedia? best;
    var currentPageUrl = url;

    int priority(String value) {
      final normalized = value.toLowerCase();
      if (normalized.contains('.m3u8')) return 100;
      if (normalized.contains('.mpd')) return 95;
      if (normalized.contains('.mp4') ||
          normalized.contains('video/mp4') ||
          normalized.contains('mime=video%2f') ||
          normalized.contains('videoplayback')) {
        return 80;
      }
      if (normalized.contains('.flv')) return 70;
      if (normalized.contains('.m4v')) return 65;
      if (normalized.contains('.mkv')) return 60;
      if (normalized.contains('.mov')) return 55;
      if (normalized.contains('.webm')) return 50;
      if (normalized.contains('.mp3') ||
          normalized.contains('.m4a') ||
          normalized.contains('.aac') ||
          normalized.contains('.flac') ||
          normalized.contains('.wav') ||
          normalized.contains('.ogg')) {
        return 45;
      }
      if (normalized.contains('.ts')) return 10;
      return 0;
    }

    String? directCandidate(String raw) {
      var value = raw.trim();
      if (value.isEmpty ||
          value.startsWith('blob:') ||
          value.startsWith('data:') ||
          value.startsWith('javascript:')) {
        return null;
      }
      try {
        final uri = Uri.tryParse(value);
        final wrapped = uri?.queryParameters['url'];
        if (wrapped != null && wrapped.startsWith('http')) {
          value = Uri.decodeComponent(wrapped);
        }
      } catch (_) {
        // Keep the original value; media detection below may still match it.
      }
      if (!value.startsWith('http://') &&
          !value.startsWith('https://') &&
          !value.startsWith('rtmp://') &&
          !value.startsWith('rtsp://')) {
        return null;
      }
      return priority(value) > 0 ? value : null;
    }

    Map<String, String> normalizedHeaders(Object? raw) {
      final values = <String, String>{};
      if (raw is Map) {
        for (final entry in raw.entries) {
          final name = entry.key.toString().trim();
          final value = entry.value
              .toString()
              .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
              .trim();
          if (name.isNotEmpty && value.isNotEmpty) values[name] = value;
        }
      }
      return values;
    }

    void completeBest() {
      if (result.isCompleted) return;
      result.complete(best);
    }

    void report(String rawUrl, Object? rawHeaders) {
      if (result.isCompleted) return;
      final target = directCandidate(rawUrl);
      if (target == null) return;
      final requestHeaders = normalizedHeaders(rawHeaders);
      if (!requestHeaders.keys.any(
        (name) => name.toLowerCase() == 'referer',
      )) {
        final referer = Uri.tryParse(currentPageUrl);
        if (referer != null &&
            (referer.scheme == 'http' || referer.scheme == 'https')) {
          requestHeaders['Referer'] = referer.toString();
        }
      }
      final candidate = HikerSniffedMedia(
        url: target,
        headers: requestHeaders,
        sourceUrl: currentPageUrl,
      );
      if (best == null || priority(target) > priority(best!.url)) {
        best = candidate;
      }
      settleTimer?.cancel();
      settleTimer = Timer(
        priority(target) >= 95
            ? const Duration(milliseconds: 700)
            : const Duration(milliseconds: 1200),
        completeBest,
      );
    }

    try {
      headless = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useHybridComposition: true,
          allowUniversalAccessFromFileURLs: true,
          allowFileAccessFromFileURLs: true,
          supportZoom: false,
          transparentBackground: true,
          userAgent: userAgent,
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          useOnLoadResource: true,
          useShouldOverrideUrlLoading: true,
          useShouldInterceptAjaxRequest: true,
          useShouldInterceptFetchRequest: true,
          interceptOnlyAsyncAjaxRequests: false,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
        ),
        initialUserScripts: UnmodifiableListView([
          UserScript(
            source: buildWebMediaSniffScript(handlerName),
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            forMainFrameOnly: false,
          ),
        ]),
        onWebViewCreated: (controller) {
          controller.addJavaScriptHandler(
            handlerName: handlerName,
            callback: (arguments) {
              if (arguments.length >= 3) {
                Object? decodedHeaders;
                try {
                  decodedHeaders = jsonDecode(arguments[2].toString());
                } catch (_) {
                  decodedHeaders = const <String, String>{};
                }
                report(arguments[1].toString(), decodedHeaders);
              }
              return true;
            },
          );
          if (!created.isCompleted) created.complete(controller);
        },
        onLoadStart: (_, value) {
          currentPageUrl = value?.toString() ?? currentPageUrl;
        },
        onLoadStop: (controller, value) async {
          currentPageUrl = value?.toString() ?? currentPageUrl;
          try {
            final values = await controller.evaluateJavascript(
              source: collectWebMediaSourcesScript,
            );
            if (values is List) {
              for (final item in values) {
                if (item != null) report(item.toString(), const {});
              }
            } else if (values != null) {
              report(values.toString(), const {});
            }
          } catch (_) {
            // Network callbacks may already have found the media URL.
          }
        },
        onLoadResource: (_, resource) {
          report(resource.url.toString(), const {});
        },
        shouldInterceptAjaxRequest: (_, request) async {
          report(request.url.toString(), request.headers?.getHeaders());
          return request;
        },
        shouldInterceptFetchRequest: (_, request) async {
          report(request.url.toString(), request.headers);
          return request;
        },
        shouldOverrideUrlLoading: (_, navigationAction) async {
          final target = navigationAction.request.url?.toString() ?? '';
          report(target, navigationAction.request.headers);
          return directCandidate(target) == null
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL;
        },
        onReceivedHttpError: (_, request, _) {
          report(request.url.toString(), request.headers);
        },
        onReceivedError: (_, request, _) {
          if (request.isForMainFrame == true && !result.isCompleted) {
            result.complete(null);
          }
        },
      );
      timeoutTimer = Timer(timeout, completeBest);
      await headless.run();
      final controller = await created.future.timeout(timeout);
      await controller.loadUrl(
        urlRequest: URLRequest(
          url: WebUri(url),
          headers: headers,
        ),
      );
      return await result.future.timeout(
        timeout,
        onTimeout: () => best,
      );
    } catch (_) {
      return best;
    } finally {
      settleTimer?.cancel();
      timeoutTimer?.cancel();
      await headless?.dispose();
    }
  }

  static Future<String> _run(
    String url, {
    required Map<String, String> headers,
    required String? userAgent,
    required Duration timeout,
    required String evaluate,
    String initScript = '',
    bool injectAtDocumentStart = false,
    bool repeatUntilNonEmpty = false,
    Duration pollInterval = const Duration(milliseconds: 250),
    bool Function(String value)? acceptValue,
  }) async {
    final created = Completer<InAppWebViewController>();
    final loaded = Completer<void>();
    final failed = Completer<String>();
    HeadlessInAppWebView? headless;
    try {
      headless = HeadlessInAppWebView(
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useHybridComposition: true,
          allowUniversalAccessFromFileURLs: true,
          allowFileAccessFromFileURLs: true,
          supportZoom: false,
          transparentBackground: true,
          userAgent: userAgent,
        ),
        initialUserScripts: initScript.isNotEmpty && injectAtDocumentStart
            ? UnmodifiableListView([
                UserScript(
                  source: initScript,
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                  forMainFrameOnly: true,
                ),
              ])
            : null,
        onWebViewCreated: (value) {
          if (!created.isCompleted) created.complete(value);
        },
        onLoadStop: (_, _) {
          if (!loaded.isCompleted) loaded.complete();
        },
        onReceivedError: (_, request, error) {
          if (request.isForMainFrame == true && !failed.isCompleted) {
            failed.complete(error.description);
          }
        },
      );
      await headless.run();
      final webController = await created.future.timeout(timeout);
      await webController.loadUrl(
        urlRequest: URLRequest(
          url: WebUri(url),
          headers: headers,
        ),
      );
      await Future.any([loaded.future, failed.future]).timeout(timeout);
      if (failed.isCompleted) {
        throw StateError(await failed.future);
      }
      if (initScript.isNotEmpty) {
        try {
          await webController.evaluateJavascript(source: initScript);
        } catch (_) {
          // 海阔注入失败仍会重试执行取链规则；这里保持同样容错。
        }
      }
      final deadline = DateTime.now().add(timeout);
      while (true) {
        final result = await webController.evaluateJavascript(
          source: evaluate,
        );
        final value = result == null
            ? ''
            : result is String
            ? result
            : () {
                try {
                  return jsonEncode(result);
                } catch (_) {
                  return result.toString();
                }
              }();
        if (acceptValue != null) {
          if (acceptValue(value)) return value;
          if (!DateTime.now().isBefore(deadline)) return value;
          await Future<void>.delayed(pollInterval);
          continue;
        }
        if (!repeatUntilNonEmpty || value.trim().isNotEmpty) {
          return value;
        }
        if (!DateTime.now().isBefore(deadline)) return '';
        await Future<void>.delayed(pollInterval);
      }
    } finally {
      await headless?.dispose();
    }
  }
}
