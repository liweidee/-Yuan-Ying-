import 'package:flutter/material.dart';
import 'package:yuanying/modules/action/widgets/simple_html_text.dart';

String hikerRichTextMarkup(String value) {
  var markup = _wrapDelimited(value, '““', '””', '#FF0000');
  markup = _wrapDelimited(markup, '‘‘', '’’', '#F0983C');
  return markup;
}

String _wrapDelimited(
  String value,
  String start,
  String end,
  String color,
) {
  if (!value.contains(start)) return value;
  final parts = value.split(start);
  final output = StringBuffer(parts.first);
  for (var index = 1; index < parts.length; index++) {
    final closing = parts[index].indexOf(end);
    if (closing < 0) {
      output.write('<font color="$color">${parts[index]}</font>');
      continue;
    }
    output
      ..write(
        '<font color="$color">${parts[index].substring(0, closing)}</font>',
      )
      ..write(parts[index].substring(closing + end.length));
  }
  return output.toString();
}

class HikerStyledText extends StatelessWidget {
  const HikerStyledText(
    this.value, {
    super.key,
    this.style,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.allowCssStyles = false,
  });

  final String value;
  final TextStyle? style;
  final int? maxLines;
  final TextAlign textAlign;
  final bool allowCssStyles;

  @override
  Widget build(BuildContext context) {
    final markup = hikerRichTextMarkup(value);
    if (markup == value && !_containsHtmlMarkup(value)) {
      return Text(
        value,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        textAlign: textAlign,
        style: style,
      );
    }
    return SimpleHtmlText(
      data: markup,
      baseStyle: style,
      maxLines: maxLines,
      textAlign: textAlign,
      allowCssStyles: allowCssStyles,
    );
  }

  static bool _containsHtmlMarkup(String value) {
    // Hiker uses the Android HTML parser for list text. Besides font/b/span,
    // rules commonly emit anchors, small/big, u/s and div wrappers. Detecting
    // only the old subset caused the complete markup (including lazy-rule
    // URLs) to be rendered as literal JavaScript/HTML text.
    return RegExp(
      r'</?[a-zA-Z][^>]*>',
      caseSensitive: false,
    ).hasMatch(value);
  }
}
