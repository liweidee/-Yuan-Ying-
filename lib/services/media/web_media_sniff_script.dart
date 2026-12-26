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
  const reported = new Map();
  const reportedWithHeaders = new Set();

  function isMedia(value) {
    if (!value || typeof value !== 'string') return false;
    if (value.startsWith('blob:') || value.startsWith('data:')) return false;
    if (/\.(js|css|png|jpg|jpeg|gif|webp|svg|woff|ttf)(\?|#|$)/i.test(value)) {
      return false;
    }
    return /\.(m3u8|mp4|flv|mpd|mkv|mov|m4v|ts|webm|mp3|m4a|aac|flac|wav|ogg|opus)(\?|#|$)/i.test(value)
      || /videoplayback|\/video\/|\/stream\/|\/audio\/|mime=audio(?:%2f|\/)/i.test(value);
  }

  function headersToObject(source) {
    const result = {};
    if (!source) return result;
    try {
      if (typeof Headers !== 'undefined' && source instanceof Headers) {
        source.forEach((value, key) => { result[key] = String(value); });
        return result;
      }
      if (Array.isArray(source)) {
        for (const item of source) {
          if (item && item.length >= 2) result[String(item[0])] = String(item[1]);
        }
        return result;
      }
      if (typeof source.forEach === 'function' && typeof source.get !== 'function') {
        source.forEach((value, key) => { result[String(key)] = String(value); });
        return result;
      }
      if (typeof source === 'object') {
        Object.keys(source).forEach((key) => {
          if (source[key] != null) result[String(key)] = String(source[key]);
        });
      }
    } catch (_) {}
    return result;
  }

  function report(url, headers, title) {
    try {
      let value = String(url || '');
      if (!isMedia(value)) return;
      if (value.startsWith('//')) value = location.protocol + value;
      if (!/^[a-z][a-z0-9+.-]*:/i.test(value)) {
        value = new URL(value, location.href).href;
      }
      const requestHeaders = headersToObject(headers);
      const keys = Object.keys(requestHeaders);
      const signature = keys.sort().map(
        (key) => key.toLowerCase() + ':' + requestHeaders[key]
      ).join('&');
      if (reported.has(value) && keys.length === 0) return;
      if (signature && reportedWithHeaders.has(value + '\n' + signature)) return;
      const previous = reported.get(value) || {};
      const merged = Object.assign({}, previous, requestHeaders);
      reported.set(value, merged);
      if (signature) reportedWithHeaders.add(value + '\n' + signature);
      window.flutter_inappwebview.callHandler(
        handler,
        'media',
        value,
        JSON.stringify(merged),
        title || document.title || ''
      );
    } catch (_) {}
  }

  function scanPerformance() {
    try {
      performance.getEntriesByType('resource').forEach((entry) => {
        if (entry && entry.name) report(entry.name, {});
      });
    } catch (_) {}
  }

  function scanDom() {
    try {
      document.querySelectorAll('video,audio,source').forEach((node) => {
        report(node.currentSrc || node.src || node.getAttribute('src'), {}, node.title || '');
      });
    } catch (_) {}
    try {
      document.querySelectorAll('link[rel="preload"],link[rel="prefetch"]').forEach((link) => {
        if (link.href) report(link.href, {});
      });
    } catch (_) {}
  }

  try {
    new PerformanceObserver((list) => {
      list.getEntries().forEach((entry) => {
        if (entry && entry.name) report(entry.name, {});
      });
    }).observe({entryTypes: ['resource'], buffered: true});
  } catch (_) {}

  try {
    const originalPlay = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function() {
      try {
        if (this.currentSrc) report(this.currentSrc, {}, this.title || '');
        if (this.src) report(this.src, {}, this.title || '');
      } catch (_) {}
      return originalPlay.apply(this, arguments);
    };
  } catch (_) {}
  try {
    const originalLoad = HTMLMediaElement.prototype.load;
    HTMLMediaElement.prototype.load = function() {
      try {
        if (this.src) report(this.src, {}, this.title || '');
      } catch (_) {}
      return originalLoad.apply(this, arguments);
    };
  } catch (_) {}

  try {
    const descriptor = Object.getOwnPropertyDescriptor(
      HTMLMediaElement.prototype,
      'src'
    );
    if (descriptor && descriptor.set && descriptor.get) {
      const originalSet = descriptor.set;
      Object.defineProperty(HTMLMediaElement.prototype, 'src', {
        configurable: descriptor.configurable,
        enumerable: descriptor.enumerable,
        get: descriptor.get,
        set: function(value) {
          try { report(value, {}, this.title || ''); } catch (_) {}
          return originalSet.call(this, value);
        }
      });
    }
  } catch (_) {}

  const nativeFetch = window.fetch;
  if (typeof nativeFetch === 'function') {
    window.fetch = function(input, init) {
      try {
        const url = typeof input === 'string' ? input : (input && input.url);
        const headers = {};
        if (typeof Request !== 'undefined' && input instanceof Request) {
          Object.assign(headers, headersToObject(input.headers));
          if (input.referrer) headers.Referer = input.referrer;
        }
        if (init) Object.assign(headers, headersToObject(init.headers));
        report(url, headers);
      } catch (_) {}
      return nativeFetch.apply(this, arguments);
    };
  }

  try {
    const xhrMeta = new WeakMap();
    const originalOpen = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(method, url) {
      try {
        xhrMeta.set(this, {url: url || '', headers: {}});
      } catch (_) {}
      return originalOpen.apply(this, arguments);
    };
    const originalSetHeader = XMLHttpRequest.prototype.setRequestHeader;
    XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
      try {
        const meta = xhrMeta.get(this);
        if (meta && name) meta.headers[String(name)] = String(value);
      } catch (_) {}
      return originalSetHeader.apply(this, arguments);
    };
    const originalSend = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.send = function() {
      try {
        const meta = xhrMeta.get(this);
        if (meta) report(meta.url, meta.headers);
      } catch (_) {}
      return originalSend.apply(this, arguments);
    };
  } catch (_) {}

  try {
    const root = document.documentElement || document.body;
    if (root) {
      new MutationObserver((mutations) => {
        for (const mutation of mutations) {
          const nodes = mutation.type === 'childList'
            ? Array.from(mutation.addedNodes)
            : [mutation.target];
          for (const node of nodes) {
            if (!node || node.nodeType !== 1) continue;
            if (node.matches && node.matches('video,audio,source')) {
              report(node.currentSrc || node.src || node.getAttribute('src'), {});
            }
            if (node.querySelectorAll) {
              node.querySelectorAll('video,audio,source').forEach((media) => {
                report(media.currentSrc || media.src || media.getAttribute('src'), {});
              });
            }
          }
        }
      }).observe(root, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['src']
      });
    }
  } catch (_) {}

  setInterval(() => {
    scanPerformance();
    scanDom();
  }, 2000);
  setTimeout(() => {
    scanPerformance();
    scanDom();
  }, 500);
  setTimeout(scanPerformance, 3000);
})();
'''
      .replaceFirst('__HIKER_SNIFF_HANDLER__', handler);
}

/// 扫描页面中的常见网盘链接及提取码，并交给 Flutter 通用资源工具弹窗。
String buildWebCloudLinkSniffScript(String handlerName) {
  final handler = jsonEncode(handlerName);
  return r'''
(function() {
  if (window.__yuanyingCloudSniffInstalled) return;
  window.__yuanyingCloudSniffInstalled = true;
  const handler = __YUANYING_CLOUD_HANDLER__;
  const cloudRegex = /(pan\.quark\.cn|pan\.baidu\.com|pan\.xunlei\.com|aliyundrive\.com|alipan\.com|115\.com|123pan\.com|cloud\.189\.cn|drive\.uc\.cn)/i;
  const codeRegex = /(?:提取码|密码|pwd)[\s:：=]*([a-zA-Z0-9]{4})/i;
  let lastSignature = '';

  function extractCloudLinks() {
    const links = [];
    const seen = new Set();
    function add(url, label) {
      if (!url || seen.has(url) || !cloudRegex.test(url)) return;
      seen.add(url);
      let code = '';
      try {
        const match = String(label || '').match(codeRegex);
        if (match) code = match[1];
      } catch (_) {}
      links.push({ url: url, label: label || '', extractCode: code });
    }
    try {
      document.querySelectorAll('a[href]').forEach((anchor) => {
        add(anchor.href || '', (anchor.textContent || '').trim().slice(0, 100));
      });
    } catch (_) {}
    try {
      const body = document.body ? (document.body.innerText || '') : '';
      const urlRegex = /(https?:\/\/(?:pan\.quark\.cn|pan\.baidu\.com|pan\.xunlei\.com|aliyundrive\.com|alipan\.com|115\.com|123pan\.com|cloud\.189\.cn|drive\.uc\.cn)[^\s"'<>]+)/gi;
      (body.match(urlRegex) || []).forEach((url) => add(url, ''));
    } catch (_) {}
    try {
      const walker = document.createTreeWalker(
        document.body || document.documentElement,
        NodeFilter.SHOW_TEXT,
        null,
        false
      );
      let node;
      while ((node = walker.nextNode())) {
        const text = (node.nodeValue || '').trim();
        if (!text || !cloudRegex.test(text)) continue;
        const match = text.match(/(https?:\/\/[^\s"'<>]+)/i);
        if (match) add(match[1], text.slice(0, 100));
      }
    } catch (_) {}
    return links;
  }

  function reportCloudLinks() {
    const links = extractCloudLinks();
    if (!links.length) return;
    const signature = JSON.stringify(links);
    if (signature === lastSignature) return;
    lastSignature = signature;
    try {
      window.flutter_inappwebview.callHandler(handler, signature);
    } catch (_) {}
  }
  setInterval(reportCloudLinks, 3000);
  setTimeout(reportCloudLinks, 1500);
  document.addEventListener('DOMContentLoaded', reportCloudLinks, {once: true});
  window.addEventListener('load', reportCloudLinks, {once: true});
})();
'''
      .replaceFirst('__YUANYING_CLOUD_HANDLER__', handler);
}
