import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_esm_adapter.dart';

class HikerScriptProgram {
  const HikerScriptProgram({
    required this.script,
    required this.userLine,
  });

  final String script;
  final int userLine;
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
    final url = _resolveUrl(context, page);
    final body = HikerEsmAdapter.transform(_bodyFor(context, page).trim());
    final prelude = <String>[
      'globalThis.window = globalThis;',
      'globalThis.global = globalThis;',
      'globalThis.windows = globalThis;',
      'let my_rule = ${_json(jsonEncode(runtimeRule))};',
      'const MY_RULE = JSON.parse(my_rule); my_rule = null;',
      'const MY_TICKET = ${_json(context.rule.title)};',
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
      'var MY_UA = ${_json(context.rule.ua.isEmpty ? mobileUa : context.rule.ua)};',
      'var MOBILE_UA = ${_json(mobileUa)};',
      'var PC_UA = ${_json(pcUa)};',
      'var input = ${_json(context.input)};',
      'var _displayName = ${_json(context.rule.displayName)};',
      'globalThis.MY_RULE = MY_RULE;',
      'globalThis.MY_TICKET = MY_TICKET;',
      'globalThis.MY_TYPE = MY_TYPE;',
      'globalThis.CALLBACK_KEY = CALLBACK_KEY;',
      'globalThis.MY_PAGE = MY_PAGE;',
      'globalThis.MY_PARAMS = MY_PARAMS;',
      'globalThis.MY_URL = MY_URL;',
      'globalThis.MY_HOME = MY_HOME;',
      'globalThis.MY_UA = MY_UA;',
      'globalThis.input = input;',
      'const MY_PRE_LINE = ${0};',
    ];
    final userLine = prelude.length + 1;
    prelude[prelude.length - 1] = 'const MY_PRE_LINE = ${prelude.length};';
    return HikerScriptProgram(
      script: '${prelude.join('\n')}\n$body',
      userLine: userLine,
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

  static String _bodyFor(
    HikerExecutionContext context,
    HikerPageRule? page,
  ) {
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
    final trim = value.trim();
    return trim.toLowerCase().startsWith('js:') ? trim.substring(3) : trim;
  }

  static String _resolveUrl(
    HikerExecutionContext context,
    HikerPageRule? page,
  ) {
    if (context.url.isNotEmpty) return context.url;
    final pageUrl = page?.params['url'];
    if (pageUrl != null && pageUrl.isNotEmpty) return pageUrl;
    final paramsUrl = context.params['url']?.toString();
    if (paramsUrl != null && paramsUrl.isNotEmpty) return paramsUrl;
    return context.rule.url;
  }

  static String _json(Object? value) => jsonEncode(value);

  static void _transformPages(Map<String, dynamic> rule) {
    final pages = rule['pages'];
    if (pages is List) {
      rule['pages'] = [
        for (final page in pages)
          if (page is Map)
            {
              ...page,
              if (page['rule'] is String)
                'rule': HikerEsmAdapter.transform(page['rule'] as String),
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
                'rule': HikerEsmAdapter.transform(page['rule'] as String),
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
