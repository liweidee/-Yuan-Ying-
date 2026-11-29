import 'package:flutter/material.dart';

/// 设置页文字层级。
///
/// 普通设置项不使用粗体；标题与分组标题的字重由主题或各自语义决定。
abstract final class SettingTextStyles {
  static TextStyle? itemTitle(ThemeData theme) => theme.textTheme.titleMedium;

  static TextStyle? itemDescription(ThemeData theme) {
    return theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.outline,
    );
  }

  static TextStyle? dialogTitle(ThemeData theme) {
    return theme.dialogTheme.titleTextStyle;
  }
}
