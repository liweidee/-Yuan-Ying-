/// Hiker 883 专用 HTML 解析宿主垫片。
///
/// 不可与 CatVod 共用：`pdfh/pdfa/pd/pdfl` 使用 CommonParser，
/// 而带下划线的 `_pdfh/_pdfa/_pd/_pdfl` 使用 HtmlParser。
const qjsHikerHtmlParserJs = r'''
(function() {
  var cheerio = globalThis.cheerio || globalThis.__full_cheerio__;
  if (!cheerio || typeof cheerio.load !== 'function') {
    console.error('[QjsCatVod] cheerio 不可用，无法注入 DOM 解析器');
    return;
  }

  function contains(text, match) {
    return String(text).indexOf(match) !== -1;
  }

  function test(text, value) {
    try { return new RegExp(text, 'mi').test(String(value)); }
    catch (e) { return false; }
  }

  function parseText(value) {
    if (value == null) return '';
    return String(value)
      .replace(/[\s]+/gm, '\n')
      .replace(/\n+/g, '\n')
      .replace(/^\s+/, '')
      .replace(/\n/g, ' ');
  }

  function javaSplit(value, delimiter) {
    var parts = String(value).split(delimiter);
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

  function urljoin(from, to) {
    from = String(from || '');
    to = String(to || '');
    if (!from) return to;
    try {
      var absolute = from.match(
        /^([a-z][a-z0-9+.-]*:)(?:\/\/([^\/?#]*))?([^?#]*)(\?[^#]*)?(#.*)?$/i
      );
      if (!absolute) return from;
      var scheme = absolute[1];
      var authority = absolute[2] || '';
      var basePath = absolute[3] || '';
      var baseQuery = absolute[4] || '';
      var toAbsolute = to.match(
        /^([a-z][a-z0-9+.-]*:)(?:\/\/([^\/?#]*))?([^?#]*)(\?[^#]*)?(#.*)?$/i
      );
      if (toAbsolute) {
        return scheme + authorityPart(toAbsolute[1], toAbsolute[2]) +
          removeDotSegments(toAbsolute[3] || '') +
          (toAbsolute[4] || '') + (toAbsolute[5] || '');
      }
      if (to.indexOf('//') === 0) {
        return scheme + to;
      }
      var origin = scheme + (authority ? '//' + authority : '');
      var target = to.match(/^([^?#]*)(\?[^#]*)?(#.*)?$/);
      var targetPath = target[1] || '';
      var targetQuery = target[2] || '';
      var targetHash = target[3] || '';
      if (targetPath.indexOf('/') === 0) {
        return origin + removeDotSegments(targetPath) +
          targetQuery + targetHash;
      }
      if (!targetPath) {
        return origin + basePath +
          (targetQuery || baseQuery) + targetHash;
      }
      var slash = basePath.lastIndexOf('/');
      var directory = slash >= 0 ? basePath.substring(0, slash + 1) : '/';
      return origin + removeDotSegments(directory + targetPath) +
        targetQuery + targetHash;
    } catch (e) {
      return from;
    }
  }

  function authorityPart(scheme, authority) {
    return authority == null ? '' : '//' + authority;
  }

  function removeDotSegments(path) {
    var input = String(path || '');
    var output = [];
    var absolute = input.indexOf('/') === 0;
    var trailing = /\/\.{0,2}$/.test(input);
    var parts = input.split('/');
    for (var i = 0; i < parts.length; i++) {
      var part = parts[i];
      if (!part || part === '.') continue;
      if (part === '..') {
        if (output.length > 0) output.pop();
        continue;
      }
      output.push(part);
    }
    var result = (absolute ? '/' : '') + output.join('/');
    if (trailing && result.charAt(result.length - 1) !== '/') {
      result += '/';
    }
    return result || (absolute ? '/' : '');
  }

  function rootOf(doc) {
    try {
      var root = doc.root();
      if (root && root.length) return root;
    } catch (e) {}
    return doc('html');
  }

  function firstSelection(selection) {
    if (!selection) return null;
    try {
      if (!selection.length) return null;
      return selection.first ? selection.first() : selection.eq(0);
    } catch (e) {
      return null;
    }
  }

  function selectionArray(selection) {
    if (!selection) return [];
    try {
      return selection.toArray ? selection.toArray() : [];
    } catch (e) {
      return [];
    }
  }

  function outerHtml(doc, element) {
    try {
      var owner = ownerDocumentOf(element, doc);
      return (owner || doc)(firstNode(element) || element).toString();
    } catch (e) {
      return '';
    }
  }

  var ownerDocuments =
    typeof WeakMap === 'function' ? new WeakMap() : null;

  function firstNode(selection) {
    if (!selection) return null;
    try {
      if (selection.get) return selection.get(0);
      if (typeof selection.length === 'number' && selection.length > 0) {
        return selection[0];
      }
    } catch (e) {}
    return selection;
  }

  function markOwner(selection, document) {
    var node = firstNode(selection);
    if (node && ownerDocuments && document) {
      try {
        ownerDocuments.set(node, document);
      } catch (e) {}
    }
    return selection;
  }

  function ownerDocumentOf(selection, fallback) {
    var node = firstNode(selection);
    if (node && ownerDocuments) {
      try {
        var document = ownerDocuments.get(node);
        if (document) return document;
      } catch (e) {}
    }
    return fallback;
  }

  function firstPageUrl(value) {
    if (value == null || value === '') return value == null ? '' : value;
    var text = String(value);
    try {
      if (text.indexOf('x5://') === 0) return text.split('x5://').join('');
      if (text.indexOf('webview://') === 0) {
        return text.split('webview://').join('');
      }
      if (text.indexOf('x5Rule://') === 0) {
        return text.split('@')[0].split('x5Rule://').join('');
      }
      if (text.indexOf('webRule://') === 0) {
        return text.split('@')[0].split('webRule://').join('');
      }
      if (text.indexOf('hiker://empty##https%3A%2F%2F') === 0 ||
          text.indexOf('hiker://empty##http%3A%2F%2F') === 0) {
        text = decodeURIComponent(
          text.replace('hiker://empty##', '')
        );
      } else if (text.indexOf('hiker://empty#http') === 0) {
        text = text.replace('hiker://empty#', '');
      } else if (text.indexOf('hiker://empty##http') === 0) {
        text = text.replace('hiker://empty##', '');
      } else if (text.indexOf('hiker://empty$http') === 0) {
        text = text.replace('hiker://empty$', '');
      } else if (text.indexOf('hiker://empty$$http') === 0) {
        text = text.replace('hiker://empty$$', '');
      } else if (text.indexOf('hiker://empty$$$http') === 0) {
        text = text.replace('hiker://empty$$$', '');
      } else if (text.indexOf('download://') === 0) {
        return text.split('download://').join('');
      } else if (text.indexOf('video://') === 0) {
        return text.split('video://').join('');
      }
      var withoutParams = text.split(';')[0];
      var firstPage = withoutParams.split('[firstPage=');
      if (firstPage.length > 1) {
        return firstPage[1].split(']')[0];
      }
      if (firstPage[0].indexOf('fypage@') >= 0) {
        var chunks = firstPage[0].split('fypage@');
        var operations = chunks[1].split('@');
        var page = 1;
        for (var i = 0; i < operations.length - 1; i++) {
          if (operations[i].indexOf('-') === 0) {
            page -= parseInt(operations[i].replace('-', ''), 10);
          } else if (operations[i].indexOf('+') === 0) {
            page += parseInt(operations[i].replace('+', ''), 10);
          } else if (operations[i].indexOf('*') === 0) {
            page *= parseInt(operations[i].replace('*', ''), 10);
          } else if (operations[i].indexOf('/') === 0) {
            page = Math.trunc(
              page / parseInt(operations[i].replace('/', ''), 10)
            );
          }
        }
        return chunks[0] + page + operations[operations.length - 1];
      }
      return firstPage[0].split('fypage').join('1');
    } catch (e) {
      return text;
    }
  }

  function originUrl(value) {
    if (value == null || value === '') return value == null ? '' : value;
    var text = String(value);
    var host = text.replace('http://', '').replace('https://', '').split('/')[0];
    return text.indexOf('https') === 0 ? 'https://' + host : 'http://' + host;
  }

  // ---------------------------------------------------------------------
  // CommonParser: pdfh / pdfa / pd / pdfl
  // ---------------------------------------------------------------------

  var normalAttrs = ['href', 'src', 'class', 'title', 'alt'];
  var URLJOIN_ATTR = '(url|src|href|-original|-src|-play|-url|style)$|^(data-|url-|src-)';
  var SPECIAL_URL = '^(ftp|magnet|thunder|ws):';

  function commonGetTrueElement(rule, element, ownerDoc) {
    if (rule == null || !element) return null;
    var value = String(rule);
    if (!value) return null;
    if (value.indexOf('Text') === 0 || value.indexOf('Attr') === 0) {
      return element;
    }
    for (var ni = 0; ni < normalAttrs.length; ni++) {
      if (normalAttrs[ni] === value) return element;
    }

    var excluded = javaSplit(value, '--');
    if (excluded.length > 1) {
      var target = commonGetTrueElement(excluded[0], element, ownerDoc);
      if (!target) return null;
      var targetDoc = ownerDoc ||
        ownerDocumentOf(target, ownerDocumentOf(element));
      var excludedHtml = outerHtml(targetDoc, target);
      for (var ei = 1; ei < excluded.length; ei++) {
        var remove = commonGetTrueElement(
          excluded[ei],
          target,
          targetDoc
        );
        if (remove) {
          excludedHtml = excludedHtml.split(
            outerHtml(ownerDocumentOf(remove, targetDoc), remove)
          ).join('');
          var parsed = cheerio.load(excludedHtml);
          target = markOwner(parsed.root(), parsed);
          targetDoc = parsed;
        }
      }
      return target;
    }

    var alternatives = javaSplit(value, '||');
    if (alternatives.length > 1) {
      for (var oi = 0; oi < alternatives.length; oi++) {
        try {
          var alternative = commonGetTrueElement(
            alternatives[oi],
            element,
            ownerDoc
          );
          if (alternative) return alternative;
        } catch (e) {}
      }
      return null;
    }

    var indexed = javaSplit(value, ',');
    if (indexed.length > 1) {
      var index = parseInt(indexed[1], 10);
      if (isNaN(index)) throw new Error('index is not a number');
      var matches = element.find(decodeConflictStr(indexed[0]));
      if (index < 0) index = matches.length + index;
      if (index < 0 || index >= matches.length) {
        throw new Error('index out of bounds');
      }
      return markOwner(
        matches.eq(index),
        ownerDoc || ownerDocumentOf(element)
      );
    }
    var selected = firstSelection(element.find(decodeConflictStr(value)));
    return selected
      ? markOwner(selected, ownerDoc || ownerDocumentOf(element))
      : null;
  }

  function commonSelectElementsWithoutOr(element, rule) {
    var value = String(rule == null ? '' : rule);
    var indexed = javaSplit(value, ',');
    if (indexed.length > 1) {
      var range = indexed[1].split(':');
      if (range.length < 2) {
        throw new Error('range end is missing');
      }
      var start = parseInt(range[0], 10);
      var end = range[1] === '' ? 0 : parseInt(range[1], 10);
      if (isNaN(start)) start = 0;
      if (isNaN(end)) end = 0;
      var matches = element.find(decodeConflictStr(indexed[0]));
      if (end > matches.length) end = matches.length;
      if (end <= 0) end += matches.length;
      var result = [];
      for (var i = start; i < end && i < matches.length; i++) {
        if (i < 0) throw new Error('range start out of bounds');
        result.push(
          markOwner(matches.eq(i), ownerDocumentOf(element))
        );
      }
      return result;
    }
    return selectionArray(element.find(decodeConflictStr(value))).map(
      function(node) {
        return markOwner(node, ownerDocumentOf(element));
      }
    );
  }

  function commonSelectElements(element, rule) {
    var result = [];
    var alternatives = javaSplit(String(rule == null ? '' : rule), '||');
    for (var i = 0; i < alternatives.length; i++) {
      try {
        result = result.concat(
          commonSelectElementsWithoutOr(element, alternatives[i])
        );
      } catch (e) {}
    }
    return result;
  }

  function evalJsRule(code, value) {
    if (!code) return value;
    function normalize(result) {
      if (result === undefined) return 'undefined';
      if (result === null) return 'null';
      if (typeof result === 'object') {
        try { return JSON.stringify(result); } catch (e) {}
      }
      return String(result);
    }
    try {
      return normalize(
        new Function('input', 'return (' + code + '\n);')(value)
      );
    } catch (expressionError) {
      try {
        return normalize(
          new Function('input', 'code', 'return eval(code);')(value, code)
        );
      } catch (completionError) {
        try {
          return normalize(new Function('input', code)(value));
        } catch (statementError) {
          return value;
        }
      }
    }
  }

  function commonGetTextWithoutOr(element, rule) {
    if (!element) return '';
    var value = String(rule == null ? '' : rule);
    var jsCode = '';
    var jsParts = javaSplit(value, '.js:');
    if (jsParts.length > 1) {
      jsCode = jsParts.slice(1).join('.js:');
      value = jsParts[0];
    }
    var removals = javaSplit(value, '!');
    value = removals[0];
    var text = '';
    if (value === 'Text') {
      // 883 CommonParser 走 Jsoup Element.text()：连续空白折叠为单个空格并
      // 去掉首尾空白。Cheerio 的 text() 会保留制表符和换行，直接用于富文本
      // 会把“标签：\t\tmyMusic”这类结构撑出巨大的假间距和空行。
      text = normalizeCommonText(element.text ? element.text() : '');
    } else if (value === 'Html') {
      text = element.html ? element.html() : '';
    } else if (value.indexOf('Attr') >= 0) {
      text = element.attr(value.split('Attr').join('')) || '';
    } else {
      text = element.attr(decodeConflictStr(value)) || '';
    }
    if (value !== 'Html') text = String(text).replace(/\n/g, ' ');
    for (var ri = 1; ri < removals.length; ri++) {
      text = text.replace(removals[ri], '');
    }
    return evalJsRule(jsCode, text);
  }

  function normalizeCommonText(value) {
    var source = String(value == null ? '' : value);
    var output = '';
    var pendingSpace = false;
    for (var i = 0; i < source.length; i++) {
      var code = source.charCodeAt(i);
      var whitespace =
        (code >= 9 && code <= 13) ||
        code === 32 ||
        (code >= 0x1c && code <= 0x1f) ||
        code === 0x1680 ||
        (code >= 0x2000 && code <= 0x2006) ||
        (code >= 0x2008 && code <= 0x200a) ||
        code === 0x2028 ||
        code === 0x2029 ||
        code === 0x205f ||
        code === 0x3000;
      if (whitespace) {
        if (output.length > 0) pendingSpace = true;
      } else {
        if (pendingSpace) {
          output += ' ';
          pendingSpace = false;
        }
        output += source.charAt(i);
      }
    }
    return output;
  }

  function commonGetText(element, rule) {
    var value = String(rule == null ? '' : rule);
    if (value === '*') return 'null';
    var alternatives = javaSplit(value, '||');
    if (alternatives.length > 1) {
      for (var i = 0; i < alternatives.length; i++) {
        var alternative = '';
        try {
          alternative = commonGetTextWithoutOr(element, alternatives[i]);
        } catch (e) {}
        if (alternative) return alternative;
      }
    }
    return commonGetTextWithoutOr(element, value);
  }

  function commonGetContentWithoutAnd(root, rule, doc) {
    var parts = javaSplit(String(rule == null ? '' : rule), '&&');
    var element = root;
    if (parts.length !== 1) {
      element = commonGetTrueElement(parts[0], element, doc);
    }
    for (var i = 1; i < parts.length - 1; i++) {
      element = commonGetTrueElement(parts[i], element, doc);
      if (!element) return '';
    }
    return commonGetText(element, parts[parts.length - 1]);
  }

  function commonGetAndTextByRule(element, rule, delimiter, doc) {
    var parts = javaSplit(String(rule), delimiter);
    var output = [];
    for (var i = 0; i < parts.length; i++) {
      var part = parts[i].trim();
      if ((part.charAt(0) === "'" && part.charAt(part.length - 1) === "'") ||
          (part.charAt(0) === '"' && part.charAt(part.length - 1) === '"')) {
        output.push(part.substring(1, part.length - 1).replace(/\\n/g, '\n'));
      } else {
        output.push(commonGetContentWithoutAnd(element, part, doc));
      }
    }
    return output.join('');
  }

  function commonGetTextByRule(element, rule, doc) {
    var value = String(rule == null ? '' : rule);
    if (!value || value === '*') return '';
    if (contains(value, '.js:') || contains(value, '＋')) {
      return commonGetAndTextByRule(element, value, '＋', doc);
    }
    return commonGetAndTextByRule(element, value, '+', doc);
  }

  function trimBlanks(value) {
    return String(value == null ? '' : value).replace(
      /^[\n\r\f\t]+|[\n\r\f\t]+$/g,
      ''
    );
  }

  function commonGetUrlWithoutOr(
    element,
    rule,
    pageUrl,
    origin
  ) {
    if (!element) return '';
    var value = String(rule == null ? '' : rule);
    var jsCode = '';
    var jsParts = javaSplit(value, '.js:');
    if (jsParts.length > 1) {
      jsCode = jsParts.slice(1).join('.js:');
      value = jsParts[0];
    }
    var text = '';
    if (value.indexOf('Text') === 0) {
      // 883 pdfh=CommonParser.parseDomForUrl，最终仍走 getUrl 的 Text
      // 分支；Jsoup 的 Element.text() 会折叠连续空白并裁剪首尾空白。
      return evalJsRule(
        jsCode,
        normalizeCommonText(element.text ? element.text() : '')
      );
    } else if (value === 'Html') {
      // Text/Html 是终端提取，不是待猜测的链接。网页 HTML 常含 CSS
      // `url(...)`；若继续走下面的 URL 启发式，会把整段 innerHTML 错当成
      // 第一张背景图的地址（下厨房详情因此只剩一张图片 URL）。
      return evalJsRule(
        jsCode,
        trimBlanks(element.html ? element.html() : '')
      );
    } else if (value.indexOf('AttrNo') === 0) {
      return String(origin || '') +
        (element.attr(value.replace('AttrNo', '')) || '');
    } else if (value.indexOf('AttrYes') === 0) {
      text = element.attr(value.replace('AttrYes', '')) || '';
    } else if (value.indexOf('Attr') === 0) {
      text = element.attr(value.replace('Attr', '')) || '';
    } else {
      text = element.attr(decodeConflictStr(value)) || '';
    }
    if (!jsCode) {
      text = value === 'Html' ? String(text) : trimBlanks(text);
    }
    text = evalJsRule(jsCode, text);
    if (!text) return '';
    if (text.trim().indexOf('http') === 0 ||
        text.trim().indexOf('hiker://') === 0 ||
        text.trim().indexOf('x5://') === 0) {
      return text.trim();
    }
    if (text.indexOf('//') === 0) return urljoin(pageUrl, text);
    if (text.indexOf('magnet') === 0 ||
        text.indexOf('thunder') === 0 ||
        text.indexOf('ftp') === 0 ||
        text.indexOf('ed2k') === 0) {
      return text;
    }
    if (text.indexOf('/') === 0 ||
        text.indexOf('./') === 0 ||
        text.indexOf('../') === 0 ||
        text.indexOf('?') === 0) {
      return urljoin(pageUrl, text);
    }
    var dollar = javaSplit(text, '$');
    if (dollar.length > 1 && dollar[1].indexOf('http') === 0) {
      return dollar[1];
    }
    if (contains(text, 'url(')) {
      var styles = text.split('url(');
      if (styles.length > 1 && styles[1].indexOf('http') === 0) {
        return styles[1].split(')')[0];
      }
    }
    return urljoin(pageUrl, text);
  }

  function commonGetUrl(element, rule, pageUrl, origin) {
    var value = String(rule == null ? '' : rule);
    if (value === '*') return 'null';
    var alternatives = javaSplit(value, '||');
    if (alternatives.length > 1) {
      for (var i = 0; i < alternatives.length; i++) {
        var alternative = '';
        try {
          alternative = commonGetUrlWithoutOr(
            element,
            alternatives[i],
            pageUrl,
            origin
          );
        } catch (e) {}
        if (alternative) return alternative;
      }
    }
    return commonGetUrlWithoutOr(element, value, pageUrl, origin);
  }

  function commonParseDomForUrl(html, parse, sourceUrl) {
    var firstPage = firstPageUrl(sourceUrl || '');
    var origin = originUrl(firstPage);
    var doc = cheerio.load(html);
    var root = markOwner(rootOf(doc), doc);
    var rule = String(parse);
    var parts = javaSplit(rule, '&&');
    var option = parts[parts.length - 1];
    var element = root;
    if (parts.length !== 1) {
      element = commonGetTrueElement(parts[0], element);
    }
    for (var i = 1; i < parts.length - 1; i++) {
      element = commonGetTrueElement(parts[i], element);
      if (!element) return '';
    }
    if (!element) return '';
    return commonGetUrl(element, option, firstPage, origin);
  }

  function commonPdfh(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    return commonParseDomForUrl(html, parse, '');
  }

  function commonTextForItem(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var doc = cheerio.load(html);
    var root = markOwner(rootOf(doc), doc);
    return commonGetTextByRule(root, parse, doc);
  }

  function commonPdfa(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var doc = cheerio.load(html);
    var root = markOwner(rootOf(doc), doc);
    var parts = javaSplit(String(parse), '&&');
    var element = markOwner(
      commonGetTrueElement(parts[0], root, doc),
      doc
    );
    for (var i = 1; i < parts.length - 1; i++) {
      element = commonGetTrueElement(parts[i], element, doc);
      if (!element) return [];
    }
    if (!element) return [];
    var nodes = commonSelectElements(element, parts[parts.length - 1]);
    var result = [];
    for (var j = 0; j < nodes.length; j++) {
      var htmlValue = outerHtml(doc, nodes[j]);
      if (htmlValue) result.push(htmlValue);
    }
    return result;
  }

  function commonPd(html, parse, baseUrl) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    if (baseUrl != null && typeof baseUrl !== 'string') return '';
    return commonParseDomForUrl(html, parse, baseUrl || '');
  }

  function commonPdfl(html, parse, listText, listUrl, myUrl) {
    var items = commonPdfa(html, parse);
    var result = [];
    for (var i = 0; i < items.length; i++) {
      result.push(
        commonPdfh(items[i], listText, '') + '$' +
        commonPd(items[i], listUrl, myUrl)
      );
    }
    return result;
  }

  // ---------------------------------------------------------------------
  // HtmlParser: _pdfh / _pdfa / _pd / _pdfl
  // ---------------------------------------------------------------------

  var NOADD_INDEX = ':eq|:lt|:gt|:first|:last|:not|:even|:odd|:has|:contains|:matches|:empty|^body$|^#';

  function legacyParseHikerToJq(parse, first) {
    if (contains(parse, '&&')) {
      var parses = javaSplit(parse, '&&');
      var output = [];
      for (var i = 0; i < parses.length; i++) {
        var words = parses[i].split(' ');
        var last = words[words.length - 1];
        if (!test(NOADD_INDEX, last)) {
          output.push(
            !first && i >= parses.length - 1
              ? parses[i]
              : parses[i] + ':eq(0)'
          );
        } else {
          output.push(parses[i]);
        }
      }
      return output.join(' ');
    }
    var list = javaSplit(parse, ' ');
    var finalWord = list[list.length - 1];
    return !test(NOADD_INDEX, finalWord) && first
      ? parse + ':eq(0)'
      : parse;
  }

  function legacyParseInfo(parse) {
    var excludes = [];
    var index = 0;
    var rule = parse;
    if (contains(parse, ':eq')) {
      var colon = javaSplit(parse, ':');
      rule = colon[0];
      var position = colon[1] || '';
      if (contains(rule, '--')) {
        var ruleParts = javaSplit(rule, '--');
        excludes = ruleParts.slice(1);
        rule = ruleParts[0];
      } else if (contains(position, '--')) {
        var positionParts = javaSplit(position, '--');
        excludes = positionParts.slice(1);
        position = positionParts[0];
      }
      try { index = parseInt(position.split('(')[1].split(')')[0], 10); }
      catch (e) {}
    } else if (contains(parse, '--')) {
      var excludedParts = javaSplit(parse, '--');
      rule = excludedParts[0];
      excludes = excludedParts.slice(1);
    }
    return {rule: rule, index: index, excludes: excludes};
  }

  function legacyParseOneRule(doc, parse, ret) {
    var info = legacyParseInfo(parse);
    ret = ret ? ret.find(info.rule) : doc(info.rule);
    if (contains(parse, ':eq')) ret = ret.eq(info.index);
    if (info.excludes.length > 0 && ret) {
      try {
        ret = ret.clone();
        for (var i = 0; i < info.excludes.length; i++) {
          ret.find(info.excludes[i]).remove();
        }
      } catch (e) {}
    }
    return ret;
  }

  function legacyPdfa(html, parse) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var normalized = legacyParseHikerToJq(String(parse), false);
    var doc = cheerio.load(html);
    var parts = normalized.split(' ');
    var ret = null;
    for (var i = 0; i < parts.length; i++) {
      ret = legacyParseOneRule(doc, parts[i], ret);
      if (!ret || !ret.length) return [];
    }
    var result = [];
    var nodes = selectionArray(ret);
    for (var j = 0; j < nodes.length; j++) {
      var value = outerHtml(doc, nodes[j]);
      if (value) result.push(value);
    }
    return result;
  }

  function legacyPdfh(html, parse, baseUrl) {
    if (typeof html !== 'string' || typeof parse !== 'string') return '';
    var doc = cheerio.load(html);
    if (parse === 'body&&Text' || parse === 'Text') {
      return parseText(doc.text());
    }
    if (parse === 'body&&Html' || parse === 'Html') return doc.html();
    var parts = javaSplit(String(parse), '&&');
    var option = parts.pop();
    var normalized = legacyParseHikerToJq(parts.join('&&'), true);
    var selectors = normalized.split(' ');
    var ret = null;
    for (var i = 0; i < selectors.length; i++) {
      ret = legacyParseOneRule(doc, selectors[i], ret);
      if (!ret || !ret.length) return '';
    }
    if (!option) return String(ret);
    if (option === 'Text') return parseText(ret.text());
    if (option === 'Html') return ret.html();
    var original = ret.clone();
    var options = option.split('||');
    for (var k = 0; k < options.length; k++) {
      var attr = options[k];
      var value = original.attr(attr) || '';
      if (contains(attr.toLowerCase(), 'style') && contains(value, 'url(')) {
        try {
          value = value.match(/url\((.*?)\)/)[1].replace(/^['"]|['"]$/g, '');
        } catch (e) {}
      }
      if (value && baseUrl &&
          test(URLJOIN_ATTR, attr) && !test(SPECIAL_URL, value)) {
        value = value.indexOf('http') >= 0
          ? value.slice(value.indexOf('http'))
          : urljoin(baseUrl, value);
      }
      if (value) return value;
    }
    return '';
  }

  function legacyPd(html, parse, baseUrl) {
    if (typeof html !== 'string' || typeof parse !== 'string' ||
        typeof baseUrl !== 'string') {
      return '';
    }
    return legacyPdfh(html, parse, baseUrl || '');
  }

  function legacyPdfl(html, parse, listText, listUrl, myUrl) {
    var source = String(html || '');
    var normalized = legacyParseHikerToJq(String(parse || ''), false);
    var doc = cheerio.load(source);
    var parts = normalized.split(' ');
    var ret = null;
    for (var i = 0; i < parts.length; i++) {
      ret = legacyParseOneRule(doc, parts[i], ret);
      if (!ret || !ret.length) return [];
    }
    var result = [];
    var nodes = selectionArray(ret);
    for (var j = 0; j < nodes.length; j++) {
      var item = outerHtml(doc, nodes[j]);
      result.push(
        legacyPdfh(item, listText, '') + '$' +
        legacyPd(item, listUrl, myUrl)
      );
    }
    return result;
  }

  globalThis.parseDomForHtml = commonPdfh;
  globalThis.parseDomForArray = commonPdfa;
  globalThis.parseDom = commonPd;
  globalThis.pdfh = commonPdfh;
  globalThis.pdfa = commonPdfa;
  globalThis.pd = commonPd;
  globalThis.pdfl = commonPdfl;
  globalThis._pdfh = legacyPdfh;
  globalThis._pdfa = legacyPdfa;
  globalThis._pd = legacyPd;
  globalThis._pdfl = legacyPdfl;
  globalThis.__hikerCommonTextForItem = commonTextForItem;
  globalThis.__hikerCommonUrlForItem = commonParseDomForUrl;
  globalThis.jsp = {
    pdfh: commonPdfh,
    pdfa: commonPdfa,
    pd: commonPd,
    pdfl: commonPdfl
  };
  globalThis.jq = globalThis.jsp;
  globalThis.pq = function(html) { return cheerio.load(html); };
})();
''';
