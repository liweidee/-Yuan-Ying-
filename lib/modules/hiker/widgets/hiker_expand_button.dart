import 'package:flutter/material.dart';

/// 海阔视界 883 `view_article_list_header.xml` 中统一的展开入口。
///
/// 分类筛选、线路按钮组、剧集按钮组以及小程序分组栏都必须复用这个组件，
/// 避免同一个“展开全部”交互在不同页面出现圆形、方形两套样式。
class HikerExpandButton extends StatelessWidget {
  const HikerExpandButton({
    super.key,
    required this.onPressed,
    this.label = '展开全部',
  });

  static const double height = 30;
  static const double width = 34;
  static const Color backgroundColor = Colors.transparent;

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foregroundColor = colors.onSurface;
    final interactionColor = colors.onSurface.withValues(alpha: 0.08);
    final overlayColor = WidgetStateProperty.resolveWith<Color>((states) {
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.pressed) ||
          states.contains(WidgetState.focused)) {
        return interactionColor;
      }
      return Colors.transparent;
    });
    return Semantics(
      label: label,
      button: true,
      child: Material(
        key: ValueKey('hiker-expand-$label'),
        color: backgroundColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          splashFactory: NoSplash.splashFactory,
          mouseCursor: SystemMouseCursors.click,
          overlayColor: overlayColor,
          child: SizedBox(
            width: width,
            height: height,
            child: Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: foregroundColor,
            ),
          ),
        ),
      ),
    );
  }
}
