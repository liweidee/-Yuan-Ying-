import 'dart:convert';

/// 将海阔 883 的 selector 型 `@lazyRule` 转换为运行时脚本。
///
/// 883 先在当前页面 HTML 上执行 CommonParser，再把提取出的地址按点击项前缀
/// 解析为绝对地址。脚本生成独立出来，便于 QJS 与 flutter_js 使用同一契约回归。
abstract final class HikerLazyRuleScript {
  static bool isJavaScript(String rule) {
    final normalized = rule.trim().toLowerCase();
    return normalized.startsWith('js:') || normalized.startsWith('.js:');
  }

  static String selector({
    required String selectorRule,
    required String documentUrl,
    required String parseBase,
    Map<String, String> headers = const {},
  }) {
    final options = headers.isEmpty
        ? ''
        : ',${jsonEncode({'headers': headers})}';
    return '(function(){'
        'var __hikerLazyHtml=fetch(${jsonEncode(documentUrl)}$options);'
        'var __hikerLazyRule=${jsonEncode(selectorRule)};'
        'return typeof pd==="function"'
        '?pd(__hikerLazyHtml,__hikerLazyRule,${jsonEncode(parseBase)})'
        ':parseDomForHtml(__hikerLazyHtml,__hikerLazyRule);'
        '})()';
  }
}
