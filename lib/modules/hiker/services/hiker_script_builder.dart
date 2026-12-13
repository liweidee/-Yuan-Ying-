import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_esm_adapter.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';

class HikerScriptProgram {
  const HikerScriptProgram({
    required this.script,
    required this.userLine,
    required this.usesResponseBody,
    required this.resolvedUrl,
  });

  final String script;
  final int userLine;
  final bool usesResponseBody;
  final String resolvedUrl;
}

abstract final class HikerScriptBuilder {
  static const mobileUa =
      'Mozilla/5.0 (Linux; Android 11; Pixel 5) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/90.0.4430.91 Mobile Safari/537.36';
  static const pcUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/120.0.0.0 Safari/537.36';

  static HikerScriptProgram build(HikerExecutionContext context) {
    final page = context.page;
    final runtimeRule = <String, dynamic>{
      ...context.rule.raw,
      if (page != null) ...{
        'find_rule': page.rule,
        'col_type': page.colType.isEmpty ? context.rule.colType : page.colType,
      },
    };
    _transformPages(runtimeRule);
    final params = <String, dynamic>{
      ...context.params,
      ...?page?.params,
    };
    final ticket = _stableTicket(context.rule.title);
    final directory =
        context.params['dir']?.toString() ??
        page?.params['dir']?.toString() ??
        '';
    final index = context.params['index'] ?? page?.params['index'] ?? -1;
    final url = _resolveUrl(context, page);
    final rawBody = _sourceFor(context, page).trim();
    final preRule = context.includePreRule ? _preRuleFor(context) : '';
    final combinedBody =
        preRule.isEmpty || context.type == HikerExecutionType.preHome
        ? rawBody
        : '${_stripJsPrefix(preRule)}\n${_stripJsPrefix(rawBody)}';
    final isJavaScript =
        context.scriptOverride?.trim().isNotEmpty == true ||
        preRule.isNotEmpty ||
        _hasJavaScriptPrefix(combinedBody) ||
        context.type == HikerExecutionType.preHome ||
        context.type == HikerExecutionType.eval ||
        context.type == HikerExecutionType.string ||
        context.type == HikerExecutionType.preEngine;
    final body = isJavaScript
        ? HikerEsmAdapter.transformEvalCalls(
            HikerEsmAdapter.transform(_stripJsPrefix(combinedBody)),
          )
        : _selectorScript(context.type, combinedBody);
    final usesResponseBody = isJavaScript
        ? RegExp(
            r'\b(?:getResCode|getCode)\s*\(',
          ).hasMatch(combinedBody)
        : combinedBody.isNotEmpty;
    final prelude = <String>[
      'globalThis.window = globalThis;',
      'globalThis.global = globalThis;',
      'globalThis.windows = globalThis;',
      'let my_rule = ${_json(jsonEncode(runtimeRule))};',
      'const MY_RULE = JSON.parse(my_rule); my_rule = null;',
      'const MY_TICKET = ${_json(ticket)};',
      'var MY_TYPE = ${_json(context.typeName)};',
      'var CALLBACK_KEY = ${_json(context.callbackKey)};',
      'var MY_PAGE = ${context.pageNumber};',
      'var MY_PARAMS = ${_json(params)};',
      'var MY_URL = ${_json(url)};',
      'var MY_HOME = ${_json(homeOf(url))};',
      'var MY_KEYWORD = ${_json(context.keyword)};',
      'var MY_CLASS_NAME = ${_json(context.className)};',
      'var MY_CLASS_URL = ${_json(context.classUrl)};',
      'var MY_AREA_NAME = ${_json(context.areaName)};',
      'var MY_AREA_URL = ${_json(context.areaUrl)};',
      'var MY_YEAR_NAME = ${_json(context.yearName)};',
      'var MY_YEAR_URL = ${_json(context.yearUrl)};',
      'var MY_SORT_NAME = ${_json(context.sortName)};',
      'var MY_SORT_URL = ${_json(context.sortUrl)};',
      'var MY_UA = ${_json({'mobileUa': mobileUa, 'pcUa': pcUa})};',
      'var MOBILE_UA = ${_json(mobileUa)};',
      'var PC_UA = ${_json(pcUa)};',
      'var MY_DIR = ${_json(directory)};',
      'const MY_NAME = ${_json('海阔视界')};',
      'var MY_INDEX = ${_json(index)};',
      'var FROM_HISTORY = ${context.fromHistory};',
      'var input = ${_json(context.input)};',
      'var _displayName = ${_json(context.rule.displayName)};',
      if (context.type == HikerExecutionType.eval)
        'var __HIKER_CURRENT_ITEMS = ${_json(context.currentItems)};',
      if (context.type == HikerExecutionType.eval)
        '__hikerOutput.result = {data: __HIKER_CURRENT_ITEMS};',
      'globalThis.MY_RULE = MY_RULE;',
      'globalThis.MY_TICKET = MY_TICKET;',
      'globalThis.MY_TYPE = MY_TYPE;',
      'globalThis.CALLBACK_KEY = CALLBACK_KEY;',
      'globalThis.MY_PAGE = MY_PAGE;',
      'globalThis.MY_PARAMS = MY_PARAMS;',
      'globalThis.MY_URL = MY_URL;',
      'globalThis.MY_HOME = MY_HOME;',
      'globalThis.MY_UA = MY_UA;',
      'globalThis.MOBILE_UA = MOBILE_UA;',
      'globalThis.PC_UA = PC_UA;',
      'globalThis.MY_DIR = MY_DIR;',
      'globalThis.MY_NAME = MY_NAME;',
      'globalThis.MY_INDEX = MY_INDEX;',
      'globalThis.FROM_HISTORY = FROM_HISTORY;',
      'globalThis.input = input;',
      'const MY_PRE_LINE = ${0};',
    ];
    final userLine = prelude.length + 1;
    prelude[prelude.length - 1] = 'const MY_PRE_LINE = ${prelude.length};';
    return HikerScriptProgram(
      script: '${prelude.join('\n')}\n$body',
      userLine: userLine,
      usesResponseBody: usesResponseBody,
      resolvedUrl: url,
    );
  }

  static String homeOf(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) return '';
    final segments = uri.host.split('.');
    final host = segments.length <= 2
        ? uri.host
        : segments.sublist(segments.length - 2).join('.');
    return '${uri.scheme}://$host';
  }

  static String _sourceFor(
    HikerExecutionContext context,
    HikerPageRule? page,
  ) {
    final override = context.scriptOverride?.trim() ?? '';
    if (override.isNotEmpty) return _stripJsPrefix(override);
    final value = switch (context.type) {
      HikerExecutionType.home => page?.rule ?? context.rule.findRule,
      HikerExecutionType.search => context.rule.searchFind,
      HikerExecutionType.preHome => context.rule.preRule,
      HikerExecutionType.detail =>
        page?.rule ??
            (context.fromHistory
                ? context.rule.searchDetailFindRule
                : context.rule.detailFindRule),
      HikerExecutionType.lastChapter => context.rule.lastChapterRule,
      HikerExecutionType.eval ||
      HikerExecutionType.string ||
      HikerExecutionType.preEngine => context.input,
    };
    return value.trim();
  }

  static String _preRuleFor(HikerExecutionContext context) {
    if (context.rule.url.contains('#noPre#') ||
        context.type == HikerExecutionType.preEngine) {
      return '';
    }
    return context.rule.preRule.trim();
  }

  static bool _hasJavaScriptPrefix(String value) {
    final lower = value.trimLeft().toLowerCase();
    return lower.startsWith('js:') ||
        lower.startsWith('@js:') ||
        RegExp(
          r'^(?:import|export|var|let|const|function|class|return|if|for|while|switch|try|throw)\b',
        ).hasMatch(lower);
  }

  static String _stripJsPrefix(String value) {
    final trim = value.trim();
    final lower = trim.toLowerCase();
    if (lower.startsWith('@js:')) return trim.substring(4);
    return lower.startsWith('js:') ? trim.substring(3) : trim;
  }

  static String _selectorScript(
    HikerExecutionType type,
    String rule,
  ) {
    final encodedRule = jsonEncode(rule);
    if (type == HikerExecutionType.lastChapter) {
      return '''
try {
  var html = String(getResCode() || '');
  setStrResult(__hikerCommonTextForItem(html, $encodedRule));
} catch (e) {
  setError(String(e));
}
''';
    }
    if (type == HikerExecutionType.search) {
      return '''
try {
  var html = String(getResCode() || '');
  var fields = ${jsonEncode(rule)}.split(';');
  if (fields.length < 3) throw new Error('搜索解析规则不足 3 段');
  var data = pdfa(html, fields[0]) || [];
  var result = [];
  for (var index = 0; index < data.length; index++) {
    var itemHtml = String(data[index] || '');
    var title = __hikerCommonTextForItem(itemHtml, fields[1] || '');
    var url = pd(itemHtml, fields[2] || '', MY_URL);
    var desc = __hikerCommonTextForItem(itemHtml, fields[3] || '');
    var content = __hikerCommonTextForItem(itemHtml, fields[4] || '');
    var pic = fields[5] && fields[5] !== '*'
      ? pd(itemHtml, fields[5], MY_URL)
      : '';
    result.push({
      title: title,
      url: url,
      desc: desc,
      content: content,
      pic_url: pic,
      img: pic,
      col_type: MY_RULE.col_type || 'text_1'
    });
  }
  setResult(result);
} catch (e) {
  setError(String(e));
}
''';
    }
    return '''
try {
  var html = String(getResCode() || '');
  var ruleParts = $encodedRule.split('==>');
  var fields = ruleParts[0].split(';');
  if (fields.length < 5) throw new Error('解析规则不足 5 段');
  var data = pdfa(html, fields[0]) || [];
  var fallback = ruleParts.length > 1 ? ruleParts.slice(1).join('==>') : '';
  var result = [];
  for (var index = 0; index < data.length; index++) {
    try {
      var itemHtml = String(data[index] || '');
      var title = __hikerCommonTextForItem(itemHtml, fields[1] || '');
      var pic = fields[2] === '*'
        ? '*'
        : pd(itemHtml, fields[2] || '', MY_URL);
      var desc = __hikerCommonTextForItem(itemHtml, fields[3] || '');
      var url = pd(itemHtml, fields[4] || '', MY_URL);
      if (fallback) {
        url += '@rule=' + fallback.replace(/fyIndex/g, String(index));
      }
      result.push({
        title: title,
        pic_url: pic,
        img: pic,
        desc: desc,
        url: url,
        col_type: fields[5] || MY_RULE.col_type || 'movie_3'
      });
    } catch (itemError) {}
  }
  setResult(result);
} catch (e) {
  setError(String(e));
}
''';
  }

  static String _resolveUrl(
    HikerExecutionContext context,
    HikerPageRule? page,
  ) {
    final selected = switch (true) {
      _ when context.url.isNotEmpty => context.url,
      _
          when page?.params['url'] != null &&
              page!.params['url'].toString().isNotEmpty =>
        page.params['url'].toString(),
      _
          when context.params['url'] != null &&
              context.params['url'].toString().isNotEmpty =>
        context.params['url'].toString(),
      _ => context.rule.url,
    };
    return HikerUrlCodec.resolveTemplate(
      selected,
      page: context.pageNumber,
      className: context.className,
      classUrl: _selectedOrFirst(
        context.classUrl,
        context.rule.classUrl,
      ),
      areaUrl: _selectedOrFirst(context.areaUrl, context.rule.areaUrl),
      yearUrl: _selectedOrFirst(context.yearUrl, context.rule.yearUrl),
      sortUrl: _selectedOrFirst(context.sortUrl, context.rule.sortUrl),
      firstHeader: context.rule.firstHeader,
    );
  }

  static String _selectedOrFirst(String selected, String values) {
    if (selected.trim().isNotEmpty) return selected.trim();
    return values
        .replaceAll('&amp;', '&')
        .split('&')
        .map((entry) => entry.trim())
        .firstWhere((entry) => entry.isNotEmpty, orElse: () => '');
  }

  static String _json(Object? value) => jsonEncode(value);

  /// 海阔的 MY_TICKET 是规则身份 UUID，不是规则标题本身。
  /// 使用稳定的双哈希值，保证同一规则跨执行复用同一命名空间。
  static String _stableTicket(String title) {
    var first = 0xcbf29ce484222325;
    var second = 0x84222325cbf29ce4;
    for (final byte in utf8.encode(title)) {
      first = (first ^ byte) * 0x100000001b3;
      second = (second ^ (byte + 0x9d)) * 0x100000001b3;
    }
    final left = first.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    final right = second.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    return '${left.substring(0, 8)}-${left.substring(8, 12)}-'
        '${right.substring(12, 16)}-${right.substring(0, 4)}-'
        '${right.substring(4, 16)}';
  }

  static void _transformPages(Map<String, dynamic> rule) {
    final pages = rule['pages'];
    if (pages is List) {
      rule['pages'] = [
        for (final page in pages)
          if (page is Map)
            {
              ...page,
              if (page['rule'] is String)
                'rule': HikerEsmAdapter.transformEvalCalls(
                  HikerEsmAdapter.transform(page['rule'] as String),
                ),
            }
          else
            page,
      ];
      return;
    }
    if (pages is! String || pages.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(pages);
      if (decoded is! List) return;
      final transformed = [
        for (final page in decoded)
          if (page is Map)
            {
              ...page.map((key, value) => MapEntry(key.toString(), value)),
              if (page['rule'] is String)
                'rule': HikerEsmAdapter.transformEvalCalls(
                  HikerEsmAdapter.transform(page['rule'] as String),
                ),
            }
          else
            page,
      ];
      rule['pages'] = jsonEncode(transformed);
    } on FormatException {
      // Keep malformed pages unchanged so diagnostics can show the original.
    }
  }
}
