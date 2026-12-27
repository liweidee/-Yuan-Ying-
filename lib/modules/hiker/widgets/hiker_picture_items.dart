part of 'hiker_list_renderer.dart';

Alignment _hikerHomeOverlayAlignment(String value) {
  return switch (value.trim()) {
    'topCenter' => Alignment.topCenter,
    'topRight' => Alignment.topRight,
    'middleLeft' => Alignment.centerLeft,
    'center' => Alignment.center,
    'middleRight' => Alignment.centerRight,
    'bottomLeft' => Alignment.bottomLeft,
    'bottomCenter' => Alignment.bottomCenter,
    'bottomRight' => Alignment.bottomRight,
    _ => Alignment.topLeft,
  };
}

TextAlign _hikerHomeHorizontalAlign(String value) {
  return switch (value.trim()) {
    'topCenter' || 'center' || 'bottomCenter' => TextAlign.center,
    'topRight' || 'middleRight' || 'bottomRight' => TextAlign.end,
    _ => TextAlign.start,
  };
}

/// 判断图片项是否是规则提交的“加载中占位”，只负责视觉替换。
///
/// 返回值不会修改 [HikerItem]：规则仍可在后续脚本中用
/// `deleteItem(id)`、`addItemAfter` 等原地更新同一个占位项。
bool hikerIsRuleLoadingPlaceholder(HikerItem item, String type) {
  if (type != 'pic_1_full' && type != 'pic_1_center') return false;
  final classTokens = item.extra.cls
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty);
  if (classTokens.contains('loading_gif')) return true;

  final id = item.extra.id.trim().toLowerCase();
  if (id == 'zy_load_gif' ||
      id == 'zy_cate_gif' ||
      id.endsWith('_load_gif') ||
      id.endsWith('_loading_gif')) {
    return true;
  }

  // 该资源是多个海阔规则模板共用的透明 Loading1.gif。只认完整已知资源，
  // 不按“.gif”后缀泛化，避免误伤规则里真实的动图内容。
  final uri = Uri.tryParse(item.pic.trim());
  final path = uri?.path.toLowerCase() ?? '';
  return path.endsWith('/weisyr/img/loading1.gif');
}

/// 列表是否只包含空白锚点与规则加载占位。
///
/// 典型场景是详情页的首帧：`blank_block + pic_1_full(Loading.gif)`。
/// 此时没有其它内容需要保留位置，可以把圆圈居中到整个内容视口；带导航
/// 按钮、筛选栏或卡片的首页/分类页不满足该条件，继续使用原图片槽位置。
bool hikerHasOnlyRuleLoadingPlaceholders(Iterable<HikerItem> items) {
  var hasLoadingPlaceholder = false;
  for (final item in items) {
    final type = HikerColTypeRegistry.normalize(item);
    if (type == 'blank_block' ||
        type == 'big_blank_block' ||
        type == 'big_big_blank_block' ||
        type == 'line_blank') {
      continue;
    }
    if (!hikerIsRuleLoadingPlaceholder(item, type)) return false;
    hasLoadingPlaceholder = true;
  }
  return hasLoadingPlaceholder;
}

/// 规则加载占位的原生视觉：保留原 col_type 的方形占位区域，只把内部的
/// 远程 GIF 替换为项目通用的 Material 旋转圆圈，整个区域透明无底色。
class HikerRuleLoadingIndicator extends StatelessWidget {
  const HikerRuleLoadingIndicator({super.key, this.fillAvailableArea = false});

  /// 详情首帧没有其它内容时铺满当前 body 视口，由 [Center] 精确居中。
  /// 默认仍保持原图片项的方形占位槽，不改变首页/分类页的加载位置。
  final bool fillAvailableArea;

  @override
  Widget build(BuildContext context) {
    const spinner = Center(
      child: CircularProgressIndicator(
        key: ValueKey('hiker-rule-loading-indicator'),
        strokeWidth: 2,
      ),
    );
    if (fillAvailableArea) {
      return const SizedBox.expand(
        key: ValueKey('hiker-rule-loading-slot'),
        child: spinner,
      );
    }
    return const AspectRatio(
      key: ValueKey('hiker-rule-loading-slot'),
      aspectRatio: 1,
      child: spinner,
    );
  }
}

class _PictureItem extends StatelessWidget {
  const _PictureItem({
    required this.item,
    required this.type,
    required this.onTap,
    this.centerRuleLoadingInViewport = false,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;
  final bool centerRuleLoadingInViewport;

  @override
  Widget build(BuildContext context) {
    if (type == 'pic_1_center') {
      if (hikerIsRuleLoadingPlaceholder(item, type)) {
        if (centerRuleLoadingInViewport) return const SizedBox.shrink();
        return _TapSurface(
          onTap: onTap,
          child: const HikerRuleLoadingIndicator(),
        );
      }
      final transparentLoading = item.extra.cls
          .split(RegExp(r'\s+'))
          .contains('loading_gif');
      return _TapSurface(
        onTap: onTap,
        child: Center(
          child: _HikerImage(
            url: item.pic,
            fit: BoxFit.contain,
            placeholder: transparentLoading
                ? _HikerImagePlaceholder.transparent
                : _HikerImagePlaceholder.tile,
          ),
        ),
      );
    }
    if (type == 'pic_1_full') {
      // 海阔的 item_pic 是 wrap_content ImageView；空图片地址没有固有高度，
      // 不会占位。Flutter 的 InkWell 默认会套上 48dp 最小点击区，这里必须
      // 提前收缩，否则详情规则为每个文字段落额外生成的 pic_1_full 空项
      // 会累积出大块空白并破坏段间距。
      if (item.pic.trim().isEmpty) {
        return const SizedBox.shrink(
          key: ValueKey('hiker-pic-1-full-empty'),
        );
      }
      if (hikerIsRuleLoadingPlaceholder(item, type)) {
        if (centerRuleLoadingInViewport) return const SizedBox.shrink();
        return _TapSurface(
          onTap: onTap,
          child: const HikerRuleLoadingIndicator(),
        );
      }
      // 883 item_pic 的 layout_width=match_parent。封面缩略图原始像素可能
      // 只有百余像素，不能按固有宽度收缩，否则详情页封面无法占满 100%。
      final image = SizedBox(
        key: const ValueKey('hiker-pic-1-full-image'),
        width: double.infinity,
        child: _HikerImage(url: item.pic, width: double.infinity),
      );
      // 883 `item_pic.xml` / PicOneFullHolder 只绑定图片，不绘制标题。
      // 首页主题的一言全宽头图是源影主题预览的既有能力，单独由内部标记
      // 保留标题叠加；规则详情中的 pic_1_full 必须保持纯图片。
      if (item.title.isEmpty || item.raw['_hikerHomeThemeItem'] != true) {
        return _TapSurface(onTap: onTap, child: image);
      }
      final titleSize = item.extra.textSize > 0
          ? item.extra.textSize.clamp(10, 48).toDouble()
          : 14.0;
      final titleColor = item.extra.textColor == 0
          ? Colors.white
          : Color(item.extra.textColor);
      return _TapSurface(
        onTap: onTap,
        child: Stack(
          children: [
            image,
            Positioned.fill(
              child: Align(
                alignment: _hikerHomeOverlayAlignment(item.extra.textAlign),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: HikerStyledText(
                    item.title,
                    maxLines: 3,
                    textAlign: _hikerHomeHorizontalAlign(
                      item.extra.textAlign,
                    ),
                    style: TextStyle(
                      color: titleColor,
                      fontSize: titleSize,
                      fontWeight: item.extra.textBold
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (type == 'pic_2') {
      return _TapSurface(
        onTap: onTap,
        filled: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 5 / 3,
              key: const ValueKey('hiker-pic-2-image'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _HikerImage(url: item.pic),
                  if (item.desc.isNotEmpty &&
                      item.desc != '*' &&
                      item.desc != 'null')
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.55),
                            ],
                            stops: const [0, 1],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-pic-2-desc'),
                            maxLines: 1,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (item.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(4),
                child: HikerStyledText(
                  item.title,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
          ],
        ),
      );
    }
    if (type == 'pic_2_card') {
      return _TapSurface(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _HikerImage(url: item.pic),
                if (item.title.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(5, 10, 5, 5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.58),
                          ],
                          stops: const [0, 1],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                      child: HikerStyledText(
                        item.title,
                        maxLines: 2,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (type == 'pic_3' || type == 'pic_3_square') {
      return _TapSurface(
        onTap: onTap,
        filled: true,
        child: _HikerImage(
          url: item.pic,
          aspectRatio: type == 'pic_3_square' ? 1 : 3 / 4,
        ),
      );
    }
    if (type == 'pic_1') {
      return _TapSurface(
        onTap: onTap,
        child: _picOneContent(context),
      );
    }
    if (type == 'pic_1_card') {
      return _TapSurface(
        onTap: onTap,
        child: _picOneContent(context, roundedCover: true),
      );
    }
    final image = switch (type) {
      _ => _HikerImage(url: item.pic, aspectRatio: 3 / 4),
    };
    final showTitle = type == 'pic_2';
    final showDesc = type == 'pic_2';
    return _TapSurface(
      onTap: onTap,
      filled: type == 'pic_3' || type == 'pic_3_square',
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            image,
            if (showTitle && item.title.isNotEmpty) ...[
              const SizedBox(height: 8),
              HikerStyledText(
                item.title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (showDesc &&
                item.desc.isNotEmpty &&
                item.desc != '*' &&
                item.desc != 'null') ...[
              const SizedBox(height: 5),
              HikerStyledText(
                item.desc,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _picOneContent(
    BuildContext context, {
    bool roundedCover = false,
  }) {
    Widget cover = AspectRatio(
      key: const ValueKey('hiker-pic-one-cover'),
      aspectRatio: 2,
      child: _HikerImage(
        url: item.pic,
        fallbackReferer: _hikerImageReferer(item),
      ),
    );
    if (roundedCover) {
      cover = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: cover,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          key: const ValueKey('hiker-pic-one-result'),
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cover,
              if (item.title.isNotEmpty) ...[
                const SizedBox(height: 10),
                HikerStyledText(
                  item.title,
                  maxLines: 2,
                  textAlign: _hikerHomeHorizontalAlign(
                    item.extra.textAlign,
                  ),
                  style: TextStyle(
                    fontSize: item.extra.textSize > 0
                        ? item.extra.textSize.clamp(10, 48).toDouble()
                        : 14,
                    fontWeight: (item.extra.textBoldOverride ?? true)
                        ? FontWeight.bold
                        : FontWeight.normal,
                    height: 1.2,
                    color: item.extra.textColor == 0
                        ? Theme.of(context).colorScheme.onSurface
                        : Color(item.extra.textColor),
                  ),
                ),
              ],
              if (item.desc.isNotEmpty &&
                  item.desc != '*' &&
                  item.desc != 'null') ...[
                const SizedBox(height: 10),
                HikerStyledText(
                  item.desc,
                  maxLines: 3,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        ColoredBox(
          key: const ValueKey('hiker-pic-one-gap'),
          color: HikerStyleTokens.lineBlankFor(context),
          child: const SizedBox(height: 12, width: double.infinity),
        ),
      ],
    );
  }
}

class _CardPictureItem extends StatelessWidget {
  const _CardPictureItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final center = type == 'card_pic_3_center';
    if (type == 'card_pic_3' || type == 'card_pic_3_center') {
      final titleMinHeight = MediaQuery.textScalerOf(context).scale(40);
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _HikerImage(url: item.pic),
            ],
          ),
        ),
      );
      return _TapSurface(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            image,
            if (item.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: ConstrainedBox(
                  key: const ValueKey('hiker-card-pic-3-title'),
                  constraints: BoxConstraints(minHeight: titleMinHeight),
                  child: Align(
                    alignment: center ? Alignment.topCenter : Alignment.topLeft,
                    child: HikerStyledText(
                      item.title,
                      maxLines: 2,
                      textAlign: center ? TextAlign.center : TextAlign.start,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    final usesBlurCard = type == 'card_pic_2' || type == 'card_pic_1';
    final blur = usesBlurCard
        ? int.tryParse(item.desc.trim())?.clamp(0, 25) ?? 15
        : 0;
    final configuredTitleSize = item.extra.textSize;
    final titleSize = configuredTitleSize > 0
        ? configuredTitleSize.clamp(10, 48).toDouble()
        : 14.0;
    final configuredTitleColor = item.extra.textColor;
    final titleColor = configuredTitleColor == 0
        ? Colors.white
        : Color(configuredTitleColor);
    final titleAlignment = _hikerHomeOverlayAlignment(item.extra.textAlign);
    // 海阔 item_pic_square/item_pic_square2 的标题固定为 textStyle="bold"。
    // 一言或主题只有在 extra.textBold 中显式设置时才覆盖这个组件默认值。
    final titleBold = item.extra.textBoldOverride ?? true;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (blur > 0)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: blur.toDouble(),
                sigmaY: blur.toDouble(),
              ),
              child: _HikerImage(url: item.pic),
            )
          else
            _HikerImage(url: item.pic),
          if (blur > 0)
            const ColoredBox(
              key: ValueKey('hiker-card-pic-2-tint'),
              color: Color(0x80808080),
            ),
          if (item.title.isNotEmpty)
            Align(
              alignment: center ? Alignment.center : titleAlignment,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: HikerStyledText(
                  item.title,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: titleSize,
                    fontWeight: titleBold ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (type == 'card_pic_1') {
          // 883 CardPic2Holder: height = two-column card width
          // (screenWidth - 45dp) / 2；扣除栅格两侧 15dp 后等效为下方公式。
          // 横屏下 hiker://images/home_bg 是原版唯一使用自适应原图高度的
          // card_pic_1，其余卡片仍保持固定高度。
          final landscape =
              MediaQuery.sizeOf(context).width >
              MediaQuery.sizeOf(context).height;
          if (landscape && item.pic.trim() == 'hiker://images/home_bg') {
            return _TapSurface(
              onTap: onTap,
              child: AspectRatio(aspectRatio: 3 / 2, child: card),
            );
          }
          final oneColumnHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : ((constraints.maxWidth - 15) / 2).clamp(
                  70.0,
                  constraints.maxWidth,
                );
          return _TapSurface(
            onTap: onTap,
            child: SizedBox(
              key: const ValueKey('hiker-card-pic-1-height'),
              height: oneColumnHeight,
              child: card,
            ),
          );
        }
        return _TapSurface(
          onTap: onTap,
          child: constraints.hasBoundedHeight
              ? card
              : AspectRatio(aspectRatio: 1, child: card),
        );
      },
    );
  }
}
