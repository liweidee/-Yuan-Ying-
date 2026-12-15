import 'package:flutter/material.dart';

/// 海阔视界 883 小程序内容层的固定设计令牌。
///
/// 源影应用外壳继续使用 Material 主题；这里只约束规则产物，避免同一规则
/// 在不同全局主题下出现与 883 明显不同的字号、选中态和分割线。
abstract final class HikerStyleTokens {
  static const text = Color(0xFF222222);
  static const textSecondary = Color(0xFF757575);
  static const selectedText = Color(0xFF109D58);
  static const selectedFill = Color(0xF0E6F3E6);
  static const compactFill = Color(0xFFF5F5F5);
  static const divider = Color(0xFFF2F4F9);
  static const lineBlank = Color(0xFFF2F2F2);
  static const darkLineBlank = Color(0xFF2D2D2D);
  static const imagePlaceholder = Color(0xFFF5F5F5);
  static const imageFailurePlaceholders = <Color>[
    Color(0xFFCFC8FB),
    Color(0xFFF5ECE7),
    Color(0xFFCEE3FE),
    Color(0xFFFFD1D4),
    Color(0xFFFFDFB0),
    Color(0xFFAAE2B1),
  ];

  static Color lineBlankFor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkLineBlank
        : lineBlank;
  }

  static Color imagePlaceholderFor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkLineBlank
        : imagePlaceholder;
  }

  static const double textOneFontSize = 16.5;
  static const double textCompactFontSize = 16;
}
