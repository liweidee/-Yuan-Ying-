import 'package:flutter/material.dart';

/// 网盘自绘顶栏标题。
///
/// 网盘二级页面统一使用 [AppBar]，这里复用同一份标题样式，避免主页自绘顶栏
/// 单独维护字号和字重后与应用其他页面产生偏差。
class NetCloudTopBarTitle extends StatelessWidget {
  const NetCloudTopBarTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge;
    return Text(
      text,
      style: style?.copyWith(color: theme.colorScheme.onSurface),
    );
  }
}
