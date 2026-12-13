import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Hiker 开发助手使用的 DOM 规则解析器。
///
/// 与海阔视界 `CommonParser` 保持同一套核心语义：
/// - `&&` 逐级向下选择；
/// - `||` 是回退分支；
/// - `selector,index` / `selector,start:end` 是索引和范围；
/// - 列表规则返回最终节点的 outerHTML；
/// - 节点规则从当前源码继续向下截取，并解析 `Text`、`Html`、属性名。
class HikerDevDomParser {
  const HikerDevDomParser._();

  static List<String> parseList(String source, String rule) {
    final normalized = rule.trim();
    if (source.trim().isEmpty || normalized.isEmpty) return const [];
    final branches = normalized.split('||');
    if (branches.length > 1) {
      final output = <String>[];
      for (final branch in branches) {
        output.addAll(parseList(source, branch));
      }
      return output;
    }
    return _parseListSingle(source, normalized);
  }

  static List<String> _parseListSingle(String source, String rule) {
    final document = html_parser.parse(source);
    final parts = rule.split('&&');
    var container = _first(document, parts.first);
    if (container == null) return const [];
    for (var index = 1; index < parts.length - 1; index++) {
      container = _first(container!, parts[index]);
      if (container == null) return const [];
    }
    final root = container;
    if (root == null) return const [];
    return [
      for (final element in _all(root, parts.last)) element.outerHtml,
    ];
  }

  static String parseNode(
    String source,
    String rule, {
    String baseUrl = '',
  }) {
    final normalized = rule.trim();
    if (source.trim().isEmpty || normalized.isEmpty) return '';
    for (final branch in normalized.split('||')) {
      final value = _parseNodeSingle(source, branch.trim(), baseUrl);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String _parseNodeSingle(
    String source,
    String rule,
    String baseUrl,
  ) {
    final document = html_parser.parse(source);
    final parts = rule.split('&&');
    var container = _first(document, parts.first);
    if (container == null) return '';
    for (var index = 1; index < parts.length - 1; index++) {
      container = _first(container!, parts[index]);
      if (container == null) return '';
    }
    return _extract(container!, parts.last, baseUrl);
  }

  static dom.Element? _first(Object root, String expression) {
    for (final branch in expression.split('||')) {
      final parsed = _parseIndexedSelector(branch.trim());
      if (parsed.selector.isEmpty) continue;
      final matches = _safeSelect(root, parsed.selector);
      final selected = _selectIndex(matches, parsed);
      if (selected != null) return selected;
    }
    return null;
  }

  static List<dom.Element> _all(
    dom.Element root,
    String expression,
  ) {
    final output = <dom.Element>[];
    for (final branch in expression.split('||')) {
      final parsed = _parseIndexedSelector(branch.trim());
      if (parsed.selector.isEmpty) continue;
      final matches = _safeSelect(root, parsed.selector);
      output.addAll(_selectRange(matches, parsed));
    }
    return output;
  }

  static String _extract(
    dom.Element element,
    String expression,
    String baseUrl,
  ) {
    for (final branch in expression.split('||')) {
      var rule = branch.trim();
      final jsMarker = rule.indexOf('.js:');
      if (jsMarker >= 0) rule = rule.substring(0, jsMarker);
      final removals = rule.split('丨');
      final operation = removals.first;
      String value;
      if (operation == 'Text') {
        value = element.text;
      } else if (operation == 'Html') {
        value = element.innerHtml;
      } else if (operation.startsWith('Attr')) {
        value = element.attributes[operation.substring(4)] ?? '';
      } else {
        value = element.attributes[operation] ?? '';
      }
      for (final removal in removals.skip(1)) {
        if (removal.isNotEmpty) value = value.replaceAll(removal, '');
      }
      if (operation != 'Html') {
        value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      }
      if (value.isEmpty) continue;
      if (operation == 'Text' || operation == 'Html') return value;
      return _resolveUrl(value, baseUrl);
    }
    return '';
  }

  static String _resolveUrl(String value, String baseUrl) {
    final trimmed = value.trim();
    if (trimmed.isEmpty ||
        RegExp(
          r'^(?:https?|magnet|thunder|ftp|ed2k|hiker|x5|video):',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return trimmed;
    }
    final base = Uri.tryParse(baseUrl.trim());
    if (base == null || !base.hasScheme) return trimmed;
    return base.resolve(trimmed).toString();
  }

  static List<dom.Element> _safeSelect(
    Object root,
    String selector,
  ) {
    try {
      return (root as dynamic).querySelectorAll(selector) as List<dom.Element>;
    } on Object {
      return const [];
    }
  }

  static dom.Element? _selectIndex(
    List<dom.Element> matches,
    _IndexedSelector parsed,
  ) {
    if (matches.isEmpty) return null;
    final start = parsed.start ?? 0;
    final index = start < 0 ? matches.length + start : start;
    if (index < 0 || index >= matches.length) return null;
    return matches[index];
  }

  static List<dom.Element> _selectRange(
    List<dom.Element> matches,
    _IndexedSelector parsed,
  ) {
    if (matches.isEmpty || parsed.start == null) return matches;
    var start = parsed.start!;
    var end = parsed.end ?? (start + 1);
    if (start < 0) start = matches.length + start;
    if (end <= 0 && parsed.end != null) end = matches.length + end;
    start = start.clamp(0, matches.length);
    end = end.clamp(0, matches.length);
    if (end <= start) return const [];
    return matches.sublist(start, end);
  }

  static _IndexedSelector _parseIndexedSelector(String raw) {
    final comma = raw.lastIndexOf(',');
    if (comma < 0) return _IndexedSelector(raw);
    final suffix = raw.substring(comma + 1).trim();
    if (suffix.isEmpty) return _IndexedSelector(raw);
    final range = RegExp(r'^(-?\d+)(?::(-?\d+))?$').firstMatch(suffix);
    if (range == null) return _IndexedSelector(raw);
    final start = int.tryParse(range.group(1) ?? '');
    final end = int.tryParse(range.group(2) ?? '');
    return _IndexedSelector(
      raw.substring(0, comma).trim(),
      start: start,
      end: end,
    );
  }
}

class _IndexedSelector {
  const _IndexedSelector(this.selector, {this.start, this.end});

  final String selector;
  final int? start;
  final int? end;
}
