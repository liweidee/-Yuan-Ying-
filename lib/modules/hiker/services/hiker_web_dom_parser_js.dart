/// WebView 内 `parseDomForHtml` / `parseDomForArray` 的 CommonParser 垫片。
///
/// 海阔 883 的网页桥方法同步转发到 JSEngine，并最终调用
/// `CommonParser.parseDomForUrl`。WebView 内没有 qjs/Cheerio，
/// 因此这里用浏览器 DOMParser 实现同一套句法，避免网页桥退化成
/// 只支持“两段 &&”的简化解析器。
const hikerWebBridgeCommonParserJs = r'''
(function() {
  var normalAttrs = ['href', 'src', 'class', 'title', 'alt'];

  function javaSplit(value, delimiter) {
    var parts = String(value == null ? '' : value).split(delimiter);
    while (parts.length > 1 && parts[parts.length - 1] === '') {
      parts.pop();
    }
    return parts;
  }

  function decodeConflictStr(value) {
    return String(value == null ? '' : value)
      .replace(/？？/g, '?')
      .replace(/＆＆/g, '&')
      .replace(/；；/g, ';')
      .replace(/，，/g, ',');
  }

  function parseText(value) {
    return String(value == null ? '' : value)
      .replace(/[\s]+/gm, ' ')
      .trim();
  }

  function documentFor(html) {
    return new DOMParser().parseFromString(String(html), 'text/html');
  }

  function outerHtml(node) {
    if (!node) return '';
    if (node.nodeType === 9) {
      return node.documentElement ? node.documentElement.outerHTML : '';
    }
    return node.outerHTML || '';
  }

  function selectAll(node, selector) {
    if (!node || typeof node.querySelectorAll !== 'function') return [];
    try {
      return Array.prototype.slice.call(
        node.querySelectorAll(decodeConflictStr(selector))
      );
    } catch (e) {
      throw e;
    }
  }

  function trueElement(rule, node) {
    if (!node) return null;
    var value = String(rule == null ? '' : rule);
    if (!value) return null;
    if (value.indexOf('Text') === 0 || value.indexOf('Attr') === 0) {
      return node;
    }
    for (var i = 0; i < normalAttrs.length; i++) {
      if (normalAttrs[i] === value) return node;
    }

    var excluded = javaSplit(value, '--');
    if (excluded.length > 1) {
      var target = trueElement(excluded[0], node);
      if (!target) return null;
      var html = outerHtml(target);
      for (var e = 1; e < excluded.length; e++) {
        var remove = trueElement(excluded[e], target);
        if (remove) html = html.split(outerHtml(remove)).join('');
        target = documentFor(html);
      }
      return target;
    }

    var alternatives = javaSplit(value, '||');
    if (alternatives.length > 1) {
      for (var o = 0; o < alternatives.length; o++) {
        try {
          var alternative = trueElement(alternatives[o], node);
          if (alternative) return alternative;
        } catch (e2) {}
      }
      return null;
    }

    var indexed = javaSplit(value, ',');
    if (indexed.length > 1) {
      var index = parseInt(indexed[1], 10);
      var matches = selectAll(node, indexed[0]);
      if (index < 0) index = matches.length + index;
      return matches[index] || null;
    }
    return selectAll(node, value)[0] || null;
  }

  function selectElements(node, rule) {
    var result = [];
    var alternatives = javaSplit(rule, '||');
    for (var o = 0; o < alternatives.length; o++) {
      try {
        var value = alternatives[o];
        var indexed = javaSplit(value, ',');
        if (indexed.length > 1) {
          var range = indexed[1].split(':');
          if (range.length < 2) throw new Error('range end is missing');
          var start = range[0] === '' ? 0 : parseInt(range[0], 10);
          var end = range[1] === '' ? 0 : parseInt(range[1], 10);
          if (isNaN(start)) start = 0;
          if (isNaN(end)) end = 0;
          var matches = selectAll(node, indexed[0]);
          if (end > matches.length) end = matches.length;
          if (end <= 0) end += matches.length;
          for (var i = start; i < end && i < matches.length; i++) {
            if (i < 0) throw new Error('range start out of bounds');
            result.push(matches[i]);
          }
        } else {
          result = result.concat(selectAll(node, value));
        }
      } catch (e3) {}
    }
    return result;
  }

  function evaluateJs(code, input) {
    if (!code) return input;
    function normalize(result) {
      if (result === undefined) return 'undefined';
      if (result === null) return 'null';
      if (typeof result === 'object') {
        try { return JSON.stringify(result); } catch (e) {}
      }
      return String(result);
    }
    try {
      return normalize(new Function('input', 'return (' + code + '\n);')(input));
    } catch (e4) {
      try {
        return normalize(
          new Function('input', 'code', 'return eval(code);')(input, code)
        );
      } catch (e5) {
        try {
          return normalize(new Function('input', code)(input));
        } catch (e6) {
          return input;
        }
      }
    }
  }

  function trimBlanks(value) {
    return String(value == null ? '' : value)
      .replace(/^[\n\r\f\t]+|[\n\r\f\t]+$/g, '');
  }

  function urlValue(node, rule) {
    var value = String(rule == null ? '' : rule);
    if (value === '*') return 'null';
    var alternatives = javaSplit(value, '||');
    if (alternatives.length > 1) {
      for (var o = 0; o < alternatives.length; o++) {
        var alternative = urlValue(node, alternatives[o]);
        if (alternative) return alternative;
      }
    }

    var jsCode = '';
    var jsParts = javaSplit(value, '.js:');
    if (jsParts.length > 1) {
      value = jsParts[0];
      jsCode = jsParts.slice(1).join('.js:');
    }
    var text = '';
    if (value.indexOf('Text') === 0) {
      text = parseText(node.textContent);
    } else if (value === 'Html') {
      text = node.nodeType === 9
        ? (node.documentElement ? node.documentElement.innerHTML : '')
        : node.innerHTML;
    } else if (value.indexOf('AttrNo') === 0) {
      text = node.getAttribute(value.replace('AttrNo', '')) || '';
      return text;
    } else if (value.indexOf('AttrYes') === 0) {
      text = node.getAttribute(value.replace('AttrYes', '')) || '';
    } else if (value.indexOf('Attr') === 0) {
      text = node.getAttribute(value.replace('Attr', '')) || '';
    } else {
      text = node.getAttribute(decodeConflictStr(value)) || '';
    }
    if (!jsCode && value !== 'Html') text = trimBlanks(text);
    text = evaluateJs(jsCode, text);
    if (!text) return '';
    if (text.trim().indexOf('http') === 0 ||
        text.trim().indexOf('hiker://') === 0 ||
        text.trim().indexOf('x5://') === 0) {
      return text.trim();
    }
    if (text.indexOf('//') === 0 ||
        text.indexOf('/') === 0 ||
        text.indexOf('./') === 0 ||
        text.indexOf('../') === 0 ||
        text.indexOf('?') === 0 ||
        text.indexOf('magnet') === 0 ||
        text.indexOf('thunder') === 0 ||
        text.indexOf('ftp') === 0 ||
        text.indexOf('ed2k') === 0) {
      return text;
    }
    var dollar = javaSplit(text, '$');
    if (dollar.length > 1 && dollar[1].indexOf('http') === 0) {
      return dollar[1];
    }
    if (text.indexOf('url(') >= 0) {
      var style = text.split('url(');
      if (style.length > 1 && style[1].indexOf('http') === 0) {
        return style[1].split(')')[0];
      }
    }
    return text;
  }

  function parseDomForHtml(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var doc = documentFor(html);
    var parts = javaSplit(parse, '&&');
    var node = parts.length === 1 ? doc : trueElement(parts[0], doc);
    for (var i = 1; i < parts.length - 1; i++) {
      node = trueElement(parts[i], node);
      if (!node) return '';
    }
    return node ? urlValue(node, parts[parts.length - 1]) : '';
  }

  function parseDomForArray(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var doc = documentFor(html);
    var parts = javaSplit(parse, '&&');
    var node = trueElement(parts[0], doc);
    for (var i = 1; i < parts.length - 1; i++) {
      node = trueElement(parts[i], node);
      if (!node) return [];
    }
    if (!node) return [];
    return selectElements(node, parts[parts.length - 1])
      .map(function(element) { return outerHtml(element); });
  }

  globalThis.__hikerCommonParseDomForHtml = parseDomForHtml;
  globalThis.__hikerCommonParseDomForArray = parseDomForArray;
})();
''';
