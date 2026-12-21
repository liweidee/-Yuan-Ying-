import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';

enum HikerHomeThemePreviewVariant { card, wide, large }

/// 主题画廊里的轻量结构预览。
///
/// 只使用当前 [ColorScheme] 和启用模块，不执行脚本，也不依赖业务状态；
/// 真实首页仍由 [HikerHomeRenderer] 渲染。
class HikerHomeThemePreview extends StatelessWidget {
  const HikerHomeThemePreview({
    super.key,
    required this.theme,
    this.variant = HikerHomeThemePreviewVariant.card,
  });

  final HikerHomeTheme theme;
  final HikerHomeThemePreviewVariant variant;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = theme.modules
        .where((module) => module.status)
        .toList(growable: false);
    final banner = enabled.where(_isBannerModule).firstOrNull;
    final search = enabled.where(_isSearchModule).firstOrNull;
    final tiles = enabled
        .where(
          (module) => !_isSearchModule(module) && !_isBannerModule(module),
        )
        .take(4)
        .toList(growable: false);
    final large = variant == HikerHomeThemePreviewVariant.large;
    final palette = _previewPalette(colors, theme.id);
    final surface = Color.alphaBlend(
      palette.foreground.withValues(alpha: 0.035),
      colors.surfaceContainerLow,
    );

    return Semantics(
      container: true,
      label: '${theme.name} 主题预览，${enabled.length} 个启用元素',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final mini =
              variant == HikerHomeThemePreviewVariant.wide ||
              constraints.maxHeight < 100 ||
              constraints.maxWidth < 74;
          const radius = Style.mdRadius;
          final padding = large
              ? 15.0
              : mini
              ? 5.0
              : 8.0;
          final gap = large
              ? 10.0
              : mini
              ? 3.0
              : 5.0;
          final headerHeight = large
              ? 30.0
              : mini
              ? 10.0
              : 16.0;
          final headerDot = large
              ? 20.0
              : mini
              ? 7.0
              : 11.0;
          final searchHeight = large
              ? 32.0
              : mini
              ? 8.0
              : 16.0;

          return DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: radius,
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Padding(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: headerHeight,
                      child: Row(
                        children: [
                          Container(
                            width: headerDot,
                            height: headerDot,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: large
                                ? Icon(
                                    Icons.auto_awesome,
                                    size: 12,
                                    color: colors.onPrimary,
                                  )
                                : null,
                          ),
                          SizedBox(
                            width: large
                                ? 9
                                : mini
                                ? 3
                                : 5,
                          ),
                          Expanded(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: large ? 0.45 : 0.52,
                              child: Container(
                                height: large
                                    ? 8
                                    : mini
                                    ? 3
                                    : 5,
                                decoration: BoxDecoration(
                                  color: palette.foreground.withValues(
                                    alpha: 0.3,
                                  ),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ),
                          if (!mini) ...[
                            _PreviewDot(
                              color: palette.foreground,
                              large: large,
                            ),
                            SizedBox(width: large ? 5 : 3),
                            _PreviewDot(
                              color: palette.foreground,
                              large: large,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (banner != null) ...[
                      SizedBox(height: gap),
                      Expanded(
                        flex: 2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.background,
                            borderRadius: BorderRadius.circular(
                              large
                                  ? 14
                                  : mini
                                  ? 6
                                  : 9,
                            ),
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                right: large
                                    ? 12
                                    : mini
                                    ? 4
                                    : 7,
                                top: large
                                    ? 12
                                    : mini
                                    ? 4
                                    : 7,
                                child: Icon(
                                  hikerThemeModuleIcon(banner),
                                  size: large
                                      ? 30
                                      : mini
                                      ? 12
                                      : 19,
                                  color: palette.foreground.withValues(
                                    alpha: 0.72,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: large
                                    ? 14
                                    : mini
                                    ? 5
                                    : 8,
                                right: large
                                    ? 46
                                    : mini
                                    ? 18
                                    : 28,
                                bottom: large
                                    ? 17
                                    : mini
                                    ? 5
                                    : 8,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      height: large
                                          ? 8
                                          : mini
                                          ? 3
                                          : 5,
                                      decoration: BoxDecoration(
                                        color: palette.foreground.withValues(
                                          alpha: 0.78,
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                    if (!mini) ...[
                                      const SizedBox(height: 4),
                                      FractionallySizedBox(
                                        widthFactor: 0.62,
                                        child: Container(
                                          height: large ? 5 : 3,
                                          decoration: BoxDecoration(
                                            color: palette.foreground
                                                .withValues(
                                                  alpha: 0.36,
                                                ),
                                            borderRadius: BorderRadius.circular(
                                              99,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (search != null) ...[
                      SizedBox(height: gap),
                      Container(
                        height: searchHeight,
                        padding: EdgeInsets.symmetric(
                          horizontal: large
                              ? 11
                              : mini
                              ? 3
                              : 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: colors.outlineVariant.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (!mini)
                              Icon(
                                Icons.search_rounded,
                                size: large ? 16 : 11,
                                color: palette.foreground.withValues(
                                  alpha: 0.72,
                                ),
                              ),
                            if (!mini) SizedBox(width: large ? 6 : 4),
                            Expanded(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: mini ? 0.82 : 0.72,
                                child: Container(
                                  height: large
                                      ? 6
                                      : mini
                                      ? 3
                                      : 4,
                                  decoration: BoxDecoration(
                                    color: palette.foreground.withValues(
                                      alpha: 0.18,
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (tiles.isNotEmpty || enabled.isEmpty) ...[
                      SizedBox(height: gap),
                      Expanded(
                        flex: 2,
                        child: enabled.isEmpty
                            ? Center(
                                child: Icon(
                                  Icons.grid_view_rounded,
                                  size: large
                                      ? 42
                                      : mini
                                      ? 15
                                      : 21,
                                  color: palette.foreground.withValues(
                                    alpha: 0.38,
                                  ),
                                ),
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var index = 0;
                                    index < tiles.length;
                                    index++
                                  ) ...[
                                    if (index > 0)
                                      SizedBox(
                                        width: large
                                            ? 8
                                            : mini
                                            ? 2
                                            : 4,
                                      ),
                                    Expanded(
                                      child: _PreviewModuleTile(
                                        icon: hikerThemeModuleIcon(
                                          tiles[index],
                                        ),
                                        background: Color.alphaBlend(
                                          palette.background.withValues(
                                            alpha: index.isEven ? 0.68 : 0.44,
                                          ),
                                          colors.surface,
                                        ),
                                        foreground: palette.foreground,
                                        mini: mini,
                                        large: large,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static ({Color background, Color foreground}) _previewPalette(
    ColorScheme colors,
    String themeId,
  ) {
    final palettes = <({Color background, Color foreground})>[
      (
        background: colors.primaryContainer,
        foreground: colors.onPrimaryContainer,
      ),
      (
        background: colors.secondaryContainer,
        foreground: colors.onSecondaryContainer,
      ),
      (
        background: colors.tertiaryContainer,
        foreground: colors.onTertiaryContainer,
      ),
    ];
    var hash = 0;
    for (final code in themeId.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return palettes[hash % palettes.length];
  }

  static bool _isBannerModule(HikerHomeModule module) {
    final type = module.type.toLowerCase();
    return type.contains('card_pic') ||
        type.contains('pic_1') ||
        module.name.contains('海报');
  }

  static bool _isSearchModule(HikerHomeModule module) {
    final type = module.type.toLowerCase();
    return type.contains('search') ||
        module.url.trim() == 'hiker://search' ||
        module.title.contains('搜索');
  }
}

class _PreviewDot extends StatelessWidget {
  const _PreviewDot({required this.color, required this.large});

  final Color color;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final size = large ? 6.0 : 3.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.3),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _PreviewModuleTile extends StatelessWidget {
  const _PreviewModuleTile({
    required this.icon,
    required this.background,
    required this.foreground,
    required this.mini,
    required this.large,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final bool mini;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dense =
            mini || constraints.maxHeight < 24 || constraints.maxWidth < 24;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(
              large
                  ? 12
                  : dense
                  ? 4
                  : 6,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: large ? 7 : 2,
              vertical: large
                  ? 8
                  : dense
                  ? 1
                  : 3,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: large
                      ? 22
                      : dense
                      ? 8
                      : 15,
                  color: foreground.withValues(alpha: 0.82),
                ),
                if (!dense) ...[
                  SizedBox(height: large ? 6 : 3),
                  FractionallySizedBox(
                    widthFactor: 0.58,
                    child: Container(
                      height: large ? 5 : 3,
                      decoration: BoxDecoration(
                        color: foreground.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

IconData hikerThemeModuleIcon(HikerHomeModule module) {
  final type = module.type.toLowerCase();
  if (module.pattern == 3) return Icons.sell_outlined;
  if (module.pattern == 2) return Icons.code_rounded;
  if (module.pattern == 1) return Icons.touch_app_outlined;
  if (type.contains('search')) return Icons.search_rounded;
  if (type.contains('card_pic') ||
      type.contains('pic_') ||
      type.contains('img')) {
    return Icons.image_outlined;
  }
  if (type.contains('video') || type.contains('movie')) {
    return Icons.play_circle_outline_rounded;
  }
  if (type.contains('text')) return Icons.notes_rounded;
  return Icons.widgets_outlined;
}
