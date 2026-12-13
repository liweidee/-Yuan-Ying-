import 'dart:convert';

const String collectWebMediaSourcesScript = '''
(() => Array.from(document.querySelectorAll('video,audio,source'))
  .flatMap((node) => [node.currentSrc, node.src, node.getAttribute('src')])
  .filter((value) => typeof value === 'string' && value.length > 0))();
''';

String buildWebMediaSniffScript(String handlerName) {
  final handler = jsonEncode(handlerName);
  return r'''
(function() {
  if (window.__hikerSniffInstalled) return;
  window.__hikerSniffInstalled = true;
  const handler = __HIKER_SNIFF_HANDLER__;
  const seen = new Set();
  const mediaPattern =
    /(?:https?:)?\/\/[^\s"'<>\\]+?\.(?:m3u8|mpd|mp4|m4v|flv|mkv|mov|webm|mp3|m4a|aac|flac|wav|ogg)(?:\?[^\s"'<>\\]*)?|\/[^\s"'<>\\]+?\.(?:m3u8|mpd|mp4|m4v|flv|mkv|mov|webm|mp3|m4a|aac|flac|wav|ogg)(?:\?[^\s"'<>\\]*)?/gi;
  function report(url, headers) {
    try {
      const value = String(url || '');
      if (!value || seen.has(value)) return;
      seen.add(value);
      window.flutter_inappwebview.callHandler(
        handler,
        'media',
        value,
        JSON.stringify(headers || {})
      );
    } catch (_) {}
  }
  function reportText(text) {
    if (text == null) return;
    let source = String(text).slice(0, 4 * 1024 * 1024);
    if (!source) return;
    source = source
      .replace(/\\\//g, '/')
      .replace(/&amp;/g, '&');
    const matches = source.match(mediaPattern) || [];
    for (const raw of matches) {
      let value = String(raw || '').trim();
      if (!value) continue;
      try {
        if (value.startsWith('//')) {
          value = window.location.protocol + value;
        } else if (!/^[a-z][a-z0-9+.-]*:/i.test(value)) {
          value = new URL(value, window.location.href).href;
        }
        report(value, {});
      } catch (_) {}
    }
  }
  const nativeFetch = window.fetch;
  if (typeof nativeFetch === 'function') {
    window.fetch = function(input, init) {
      const url = typeof input === 'string' ? input : (input && input.url);
      report(url, init && init.headers);
      const result = nativeFetch.apply(this, arguments);
      try {
        result.then((response) => {
          if (!response || typeof response.clone !== 'function') return;
          response.clone().text().then(reportText).catch(() => {});
        }).catch(() => {});
      } catch (_) {}
      return result;
    };
  }
  const nativeOpen = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method, url) {
    this.__hikerSniffUrl = url;
    report(url, {});
    return nativeOpen.apply(this, arguments);
  };
  const nativeSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function() {
    if (!this.__hikerSniffLoadInstalled) {
      this.__hikerSniffLoadInstalled = true;
      this.addEventListener('load', () => {
        try {
          report(this.responseURL || this.__hikerSniffUrl, {});
          const type = String(this.responseType || '');
          if (type === '' || type === 'text') {
            reportText(this.responseText);
          } else if (type === 'json' && this.response != null) {
            reportText(JSON.stringify(this.response));
          }
        } catch (_) {}
      });
    }
    return nativeSend.apply(this, arguments);
  };
  try {
    const descriptor = Object.getOwnPropertyDescriptor(
      HTMLMediaElement.prototype,
      'src'
    );
    if (descriptor && descriptor.set && descriptor.get) {
      Object.defineProperty(HTMLMediaElement.prototype, 'src', {
        configurable: descriptor.configurable,
        enumerable: descriptor.enumerable,
        get: descriptor.get,
        set: function(value) {
          report(value, {});
          return descriptor.set.call(this, value);
        }
      });
    }
  } catch (_) {}
  try {
    new PerformanceObserver((list) => {
      for (const entry of list.getEntries()) report(entry.name, {});
    }).observe({entryTypes: ['resource']});
  } catch (_) {}
  const scan = () => {
    for (const node of document.querySelectorAll('video,audio,source')) {
      report(node.currentSrc || node.src || node.getAttribute('src'), {});
    }
  };
  setInterval(scan, 700);
  document.addEventListener('DOMContentLoaded', scan, {once: true});
  window.addEventListener('load', scan, {once: true});
})();
'''
      .replaceFirst('__HIKER_SNIFF_HANDLER__', handler);
}
