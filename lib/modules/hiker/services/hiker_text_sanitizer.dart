import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// 将海阔富文本转成通用 Flutter 页面可安全展示的纯文本。
///
/// 视频详情页的标题、简介和剧集名称使用普通 [Text]，不能直接收到
/// `<font>`、`<small>`、`@lazyRule=` 等海阔脚本标记。这里一次性完成 DOM
/// 去标签、常见实体解码和 Hiker 富文本颜色边界清理。
String hikerPlainText(
  Object? value, {
  bool preserveLines = false,
}) {
  final raw = value?.toString() ?? '';
  if (raw.trim().isEmpty) return '';
  var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  try {
    final fragment = html_parser.parseFragment(text);
    for (final node in [
      ...fragment.querySelectorAll('script'),
      ...fragment.querySelectorAll('style'),
    ]) {
      node.remove();
    }
    text = _nodeText(fragment);
  } on Object {
    // 非标准 HTML 仍继续走下面的边界清理，避免一片空白。
  }

  // 海阔用成对的弯引号作为富文本颜色开关，不是正文内容。
  text = text
      .replaceAll(RegExp(r'[“”‘’]{2,}'), '')
      .replaceAll(RegExp(r'"{3,}'), '')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '');

  // 规则代码若混入普通文本，绝不能继续传给视频详情页。
  final lower = text.toLowerCase();
  var codeStart = -1;
  for (final marker in const [
    '@lazyrule=',
    '@rule=',
    'javascript:',
    'lazyrule(',
  ]) {
    final index = lower.indexOf(marker);
    if (index >= 0 && (codeStart < 0 || index < codeStart)) {
      codeStart = index;
    }
  }
  if (codeStart >= 0) text = text.substring(0, codeStart);

  if (preserveLines) {
    text = text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  } else {
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
  return text;
}

String _nodeText(dom.Node node) {
  final buffer = StringBuffer();
  void visit(dom.Node current) {
    if (current is dom.Text) {
      buffer.write(current.data);
      return;
    }
    if (current is dom.Element) {
      final tag = current.localName?.toLowerCase() ?? '';
      if (tag == 'br') {
        buffer.write('\n');
        return;
      }
      final block =
          tag == 'p' ||
          tag == 'div' ||
          tag == 'li' ||
          tag == 'h1' ||
          tag == 'h2' ||
          tag == 'h3' ||
          tag == 'h4' ||
          tag == 'blockquote';
      if (block && buffer.isNotEmpty && !buffer.toString().endsWith('\n')) {
        buffer.write('\n');
      }
      for (final child in current.nodes) {
        visit(child);
      }
      if (block && !buffer.toString().endsWith('\n')) {
        buffer.write('\n');
      }
      return;
    }
    for (final child in current.nodes) {
      visit(child);
    }
  }

  visit(node);
  return buffer.toString();
}
