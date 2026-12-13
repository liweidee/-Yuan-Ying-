import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/modules/action/widgets/simple_html_text.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_dom_parser_js.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_bridge_host.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_resource_registry.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_col_type.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_staggered_layout.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_style_tokens.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';

abstract final class HikerColTypeRegistry {
  static List<String> get all => HikerColTypeTable.all;

  static bool contains(String value) => HikerColTypeTable.contains(value);

  static List<String> get exported => HikerColTypeTable.exported;

  static String normalize(HikerItem item) => HikerColTypeTable.normalize(item);

  static int span(String type, {required bool landscape}) =>
      HikerColTypeTable.span(type, landscape: landscape);

  static bool isPageFullBleed(String type) =>
      type == 'movie_1_vertical_pic_blur' ||
      type == 'pic_1' ||
      type == 'pic_1_full' ||
      type == 'x5_webview_single' ||
      type == 'video';
}

const _lineBoundaryTypes = <String>{
  'text_1',
  'text_center_1',
  'movie_1',
  'movie_1_left_pic',
  'movie_1_vertical_pic',
  'icon_1_left_pic',
};

bool _isEmptyEmbeddedWebViewUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null && uri.scheme == 'hiker' && uri.host == 'empty';
}

@visibleForTesting
Key hikerEmbeddedWebViewKey(HikerItem item) =>
    ValueKey('hiker-webview-${item.url}\u0000${jsonEncode(item.raw)}');

/// 海阔视界 883 `VideoInterface` 暴露给网页的
/// `fy_bridge_app` / `fba` 方法全集。
///
/// 显式实现的方法会覆盖这里的桩；其余方法仍会转发到宿主，
/// 避免网页脚本因为方法名缺失直接抛出 `not a function`。
const hikerWebBridgeApiNames = <String>[
  'allowSelect',
  'back',
  'base64Decode',
  'base64Encode',
  'blockCopy',
  'blockUrl',
  'clearM3u8Ad',
  'clearVar',
  'copy',
  'downloadBlob',
  'downloadBlobUpdate',
  'escapeJavaScriptString',
  'fetch',
  'fetchAsync',
  'findMagnetsNotify',
  'finishParse',
  'getCookie',
  'getHeaderUrl',
  'getInternalJs',
  'getItem',
  'getNetworkRecords',
  'getRemoteEngines',
  'getRequestHeaders0',
  'getResourceUrl',
  'getResultByKey',
  'getSearchEngines',
  'getUa',
  'getUrls',
  'getVar',
  'hideLoading',
  'importRule',
  'isPc',
  'isVideoOrMusic',
  'listItems',
  'log',
  'md5',
  'newPage',
  'open',
  'openThirdApp',
  'parseDomForArray',
  'parseDomForHtml',
  'parseLazyRule',
  'parseLazyRuleAsync',
  'parsePaste',
  'playVideo',
  'playVideos',
  'putVar',
  'refreshPage',
  'refreshX5Desc',
  'registerMenuCommand',
  'removeItem',
  'saveAdBlockRule',
  'saveFormInputItem',
  'saveImage',
  'searchBySelect',
  'setAdBlock',
  'setAppBarColor',
  'setImgHref',
  'setImgUrls',
  'setItem',
  'setWebTitle',
  'setWebUa',
  'showLoading',
  'showPic',
  'storeFaviconUrl',
  'storeRefererPolicy',
  'toDetailPage',
  'toast',
  'translate',
  'translateBolan',
  'unregisterMenuCommand',
  'writeFile',
];

String? _firstAnchorHref(String value) {
  final lower = value.toLowerCase();
  final anchorStart = lower.indexOf('<a');
  if (anchorStart < 0) return null;
  final anchorClose = lower.indexOf('</a', anchorStart + 2);
  final searchLimit = anchorClose >= 0 ? anchorClose : value.length;
  final hrefMatch = RegExp(
    r'''\bhref\s*=''',
    caseSensitive: false,
  ).firstMatch(value.substring(anchorStart, searchLimit));
  if (hrefMatch == null) return null;
  var start = anchorStart + hrefMatch.end;
  while (start < searchLimit && _isHtmlSpace(value.codeUnitAt(start))) {
    start++;
  }
  if (start >= searchLimit) return null;
  final quote = value[start];
  var end = start + 1;
  if (quote == '"' || quote == "'") {
    // Hiker rules may place the same quote inside a lazyRule body. The real
    // attribute terminator is the last matching quote before the tag's final
    // `>`, not the first quote encountered inside JavaScript.
    end = value.lastIndexOf(quote, searchLimit - 1);
    if (end <= start) return null;
    start++;
  } else {
    while (end < searchLimit &&
        !_isHtmlSpace(value.codeUnitAt(end)) &&
        value[end] != '>') {
      end++;
    }
  }
  final href = value.substring(start, end).trim();
  return href.isEmpty ? null : href;
}

bool _isHtmlSpace(int codeUnit) {
  return codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D;
}

class HikerListRenderer extends StatelessWidget {
  const HikerListRenderer({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onInput,
    this.onInputChange,
    required this.onLoadMore,
    required this.onLongAction,
    required this.onOpenUrl,
    required this.onWebPlayback,
    required this.onWebRule,
    this.onWebUrlInterceptor,
    this.pageHorizontalInset = 0,
    this.revision = 0,
    this.forceSyncRevision = 0,
  });

  final List<HikerItem> items;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final void Function(HikerItem item, String value)? onInputChange;
  final VoidCallback onLoadMore;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(String payload) onWebPlayback;
  final Future<void> Function(String payload) onWebRule;
  final Future<String?> Function(HikerItem item, String url)?
  onWebUrlInterceptor;
  final int pageHorizontalInset;
  final int revision;
  final int forceSyncRevision;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final children = <HikerStaggeredEntry>[];
        Widget buildItem(
          HikerItem item,
          String type, {
          bool dense = false,
        }) {
          return _HikerGridItem(
            item: item,
            type: type,
            dense: dense,
            onOpen: onOpen,
            onInput: onInput,
            onInputChange: onInputChange,
            onLoadMore: onLoadMore,
            onLongAction: onLongAction,
            onOpenUrl: onOpenUrl,
            onWebPlayback: onWebPlayback,
            onWebRule: onWebRule,
            onWebUrlInterceptor: onWebUrlInterceptor,
            pageHorizontalInset: pageHorizontalInset,
            revision: revision,
            forceSyncRevision: forceSyncRevision,
          );
        }

        Widget present(
          HikerItem item,
          String type, {
          bool dense = false,
        }) {
          final child = buildItem(item, type, dense: dense);
          if (!item.extra.lineVisible || !_lineBoundaryTypes.contains(type)) {
            return child;
          }
          return Stack(
            key: const ValueKey('hiker-line-boundary'),
            fit: StackFit.passthrough,
            children: [
              child,
              const Positioned(
                left: 15,
                right: 15,
                bottom: 0,
                child: IgnorePointer(
                  child: SizedBox(
                    key: ValueKey('hiker-line-boundary-divider'),
                    height: 1.2,
                    child: ColoredBox(color: HikerStyleTokens.divider),
                  ),
                ),
              ),
            ],
          );
        }

        double edgeInsetFor(HikerItem item, String type) {
          if (pageHorizontalInset <= 0) return 0;
          final fullBleed =
              HikerColTypeRegistry.isPageFullBleed(type) ||
              item.extra.nativeView?.kind == 'movieDetailHeader';
          if (fullBleed) return 0;
          return pageHorizontalInset.toDouble();
        }

        Widget withVerticalSpacing(Widget child, String type) {
          final padding = switch (type) {
            'pic_2_card' => const EdgeInsets.only(bottom: 12),
            'pic_3' || 'pic_3_square' => const EdgeInsets.only(top: 3),
            'pic_2' => const EdgeInsets.symmetric(vertical: 6),
            'card_pic_1' ||
            'card_pic_2' ||
            'card_pic_2_2' ||
            'card_pic_2_2_left' ||
            'card_pic_3' ||
            'card_pic_3_center' => const EdgeInsets.symmetric(vertical: 7),
            'icon_2' || 'icon_2_round' => const EdgeInsets.symmetric(
              vertical: 5,
            ),
            'icon_3_fill' ||
            'icon_3_round_fill' => const EdgeInsets.symmetric(vertical: 5),
            'icon_small_3' ||
            'icon_4' ||
            'icon_round_4' ||
            'icon_small_4' ||
            'icon_round_small_4' ||
            'icon_4_card' ||
            'icon_5' ||
            'icon_5_no_crop' => const EdgeInsets.only(top: 15, bottom: 10),
            'text_2' ||
            'text_3' ||
            'text_4' => const EdgeInsets.symmetric(vertical: 5),
            'text_5' => const EdgeInsets.symmetric(vertical: 3),
            'movie_2' ||
            'movie_3' ||
            'movie_3_marquee' => const EdgeInsets.symmetric(vertical: 6),
            _ => EdgeInsets.zero,
          };
          if (padding == EdgeInsets.zero) return child;
          return Padding(
            key: ValueKey('hiker-item-spacing-$type'),
            padding: padding,
            child: child,
          );
        }

        var x5Count = 0;
        for (var index = 0; index < items.length; index++) {
          final item = items[index];
          final type = HikerColTypeRegistry.normalize(item);
          if (type == 'x5_webview_single' && x5Count++ > 0) {
            continue;
          }
          if (type == 'flex_button' || type == 'scroll_button') {
            final group = <HikerItem>[item];
            while (index + 1 < items.length) {
              final next = HikerColTypeRegistry.normalize(items[index + 1]);
              if (next != type) break;
              group.add(items[++index]);
            }
            children.add(
              HikerStaggeredEntry(
                span: 60,
                horizontalInset: HikerColTypeTable.leftRight(type),
                edgeInset: edgeInsetFor(item, type),
                child: _ButtonGroup(
                  items: group,
                  scroll: type == 'scroll_button',
                  onOpen: onOpen,
                  onLongAction: onLongAction,
                ),
              ),
            );
            continue;
          }
          if (type == 'card_pic_2_2' || type == 'card_pic_2_2_left') {
            final adjacent = index + 1 < items.length ? items[index + 1] : null;
            if (adjacent != null &&
                HikerColTypeRegistry.normalize(adjacent) == type) {
              index++;
              children.add(
                HikerStaggeredEntry(
                  span: HikerColTypeTable.span(
                    type,
                    landscape: landscape,
                  ),
                  horizontalInset: HikerColTypeTable.leftRight(type),
                  edgeInset: edgeInsetFor(item, type),
                  child: _CardPairGroup(
                    key: const ValueKey('hiker-card-pair-group'),
                    first: present(item, type),
                    second: present(adjacent, type),
                  ),
                ),
              );
              continue;
            }
          }
          if (type == 'icon_small_3') {
            final group = <HikerItem>[item];
            while (index + 1 < items.length) {
              final next = items[index + 1];
              if (HikerColTypeRegistry.normalize(next) != type) break;
              group.add(items[++index]);
            }
            for (final entry in group) {
              children.add(
                HikerStaggeredEntry(
                  span: HikerColTypeTable.span(
                    type,
                    landscape: landscape,
                  ),
                  horizontalInset: HikerColTypeTable.leftRight(type),
                  edgeInset: edgeInsetFor(entry, type),
                  child: withVerticalSpacing(
                    present(
                      entry,
                      type,
                      dense: group.length >= 4,
                    ),
                    type,
                  ),
                ),
              );
            }
            continue;
          }
          final span = HikerColTypeTable.span(type, landscape: landscape);
          children.add(
            HikerStaggeredEntry(
              span: span,
              horizontalInset: HikerColTypeTable.leftRight(type),
              edgeInset: edgeInsetFor(item, type),
              child: withVerticalSpacing(present(item, type), type),
            ),
          );
        }
        return HikerStaggeredLayout(entries: children);
      },
    );
  }
}

class _HikerGridItem extends StatelessWidget {
  const _HikerGridItem({
    required this.item,
    required this.type,
    required this.onOpen,
    required this.onInput,
    this.onInputChange,
    required this.onLoadMore,
    required this.onLongAction,
    required this.onOpenUrl,
    required this.onWebPlayback,
    required this.onWebRule,
    this.onWebUrlInterceptor,
    required this.pageHorizontalInset,
    required this.revision,
    required this.forceSyncRevision,
    this.dense = false,
  });

  final HikerItem item;
  final String type;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final void Function(HikerItem item, String value)? onInputChange;
  final VoidCallback onLoadMore;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(String payload) onWebPlayback;
  final Future<void> Function(String payload) onWebRule;
  final Future<String?> Function(HikerItem item, String url)?
  onWebUrlInterceptor;
  final int pageHorizontalInset;
  final int revision;
  final int forceSyncRevision;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    Widget withMenu(Widget child) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () => _showItemMenu(context),
        child: child,
      );
    }

    final nativeCarousel = item.extra.nativeCarousel;
    if (nativeCarousel != null && nativeCarousel.items.isNotEmpty) {
      return withMenu(
        _NativeCarouselItem(
          item: item,
          carousel: nativeCarousel,
          onOpen: onOpen,
        ),
      );
    }
    final nativeView = item.extra.nativeView;
    if (nativeView?.kind == 'movieDetailHeader') {
      return withMenu(_NativeMovieDetailHeader(view: nativeView!));
    }
    if (nativeView?.kind == 'expandableIntro') {
      return withMenu(_NativeExpandableIntro(view: nativeView!));
    }
    if (nativeView?.kind == 'floatingCategories') {
      return withMenu(
        _NativeFloatingCategories(
          item: item,
          view: nativeView!,
          onOpen: onOpen,
        ),
      );
    }
    if (type == 'line') {
      if (!item.extra.lineVisible) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 15),
        child: SizedBox(
          key: ValueKey('hiker-line-spacing'),
          height: 1.2,
          child: Divider(
            height: 1.2,
            thickness: 1.2,
            color: HikerStyleTokens.divider,
          ),
        ),
      );
    }
    if (type == 'line_blank') {
      return const ColoredBox(
        color: HikerStyleTokens.lineBlank,
        child: SizedBox(height: 12, width: double.infinity),
      );
    }
    if (type == 'blank_block') return const SizedBox(height: 1);
    if (type == 'big_blank_block') return const SizedBox(height: 5);
    if (type == 'big_big_blank_block') return const SizedBox(height: 50);
    if (type == 'footer') {
      return SizedBox(
        height: 42,
        child: Center(
          child: SizedBox(
            height: 32,
            child: TextButton(
              onPressed: onLoadMore,
              child: HikerStyledText(
                item.title.isEmpty ? '下一页' : item.title,
              ),
            ),
          ),
        ),
      );
    }
    if (type == 'input') {
      return _HikerInput(
        item: item,
        revision: revision,
        forceSyncRevision: forceSyncRevision,
        onSubmit: (value) => onInput(item, value),
        onChange: onInputChange == null
            ? null
            : (value) => onInputChange!(item, value),
      );
    }
    if (type == 'x5_webview_single' || type == 'video') {
      return withMenu(
        _HikerEmbeddedWebView(
          item: item,
          onOpenUrl: onOpenUrl,
          onPlayback: onWebPlayback,
          onRule: onWebRule,
          onUrlInterceptor: onWebUrlInterceptor,
        ),
      );
    }
    if (type == 'long_text' || type == 'rich_text') {
      final source = item.title;
      final actionHref = _firstAnchorHref(source);
      final configuredSize = item.extra.textSize;
      final fontSize = configuredSize > 0
          ? configuredSize.toDouble()
          : type == 'rich_text'
          ? 16.0
          : 16.5;
      final spacing = type == 'rich_text' && item.extra.lineSpacing == 0
          ? 10
          : item.extra.lineSpacing;
      final lineHeight = spacing > 0 ? (fontSize + spacing) / fontSize : 1.6;
      final textColor = item.extra.textColor;
      final contentPadding = type == 'long_text'
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
          : const EdgeInsets.symmetric(horizontal: 9, vertical: 15);
      return withMenu(
        _TapSurface(
          onTap: () => onOpen(
            actionHref == null ? item : item.copyWith({'url': actionHref}),
          ),
          child: Padding(
            key: ValueKey('hiker-long-text-spacing-$type'),
            padding: contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: type == 'long_text'
                      ? const EdgeInsets.only(top: 12, bottom: 5)
                      : EdgeInsets.zero,
                  child: SimpleHtmlText(
                    data: source,
                    allowCssStyles: true,
                    baseStyle: TextStyle(
                      fontSize: fontSize,
                      height: lineHeight,
                      color: textColor == 0
                          ? type == 'rich_text'
                                ? const Color(0xFF222222)
                                : Theme.of(context).colorScheme.onSurface
                          : Color(textColor),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (type.startsWith('pic_')) {
      return withMenu(
        _PictureItem(
          item: item,
          type: type,
          contentInset: pageHorizontalInset,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type.startsWith('movie_')) {
      return withMenu(
        _MovieItem(item: item, type: type, onTap: () => onOpen(item)),
      );
    }
    if (type == 'text_icon') {
      return withMenu(_TextIconItem(item: item, onTap: () => onOpen(item)));
    }
    if (type.startsWith('icon_')) {
      return withMenu(
        _IconItem(
          item: item,
          type: type,
          dense: dense,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type.startsWith('card_pic_')) {
      return withMenu(
        _CardPictureItem(
          item: item,
          type: type,
          onTap: () => onOpen(item),
        ),
      );
    }
    if (type == 'avatar') {
      return withMenu(_AvatarItem(item: item, onTap: () => onOpen(item)));
    }
    return withMenu(
      _TextItem(item: item, type: type, onTap: () => onOpen(item)),
    );
  }

  Future<void> _showItemMenu(BuildContext context) async {
    final custom = item.extra.longClick;
    final textContent = type == 'rich_text' || type == 'long_text';
    final action = await showHikerAdaptiveBottomSheet<Object>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          if (!textContent &&
              item.url.isNotEmpty &&
              item.url != 'hiker://empty')
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('访问链接'),
              onTap: () => Navigator.pop(context, 'open'),
            ),
          if (!textContent)
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('网站首页'),
              onTap: () => Navigator.pop(context, 'home'),
            ),
          if (!textContent && item.url.startsWith('http'))
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('下载资源'),
              onTap: () => Navigator.pop(context, 'download'),
            ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: Text(textContent ? '自由复制' : '复制链接'),
            onTap: () => Navigator.pop(
              context,
              textContent ? 'copy_text' : 'copy_url',
            ),
          ),
          if (!textContent &&
              (item.title.isNotEmpty || item.content.isNotEmpty))
            ListTile(
              leading: const Icon(Icons.content_copy),
              title: const Text('复制文本'),
              onTap: () => Navigator.pop(context, 'copy_text'),
            ),
          ListTile(
            leading: const Icon(Icons.data_object),
            title: const Text('查看调试数据'),
            onTap: () => Navigator.pop(context, 'debug'),
          ),
          for (var index = 0; index < custom.length; index++)
            ListTile(
              leading: const Icon(Icons.bolt),
              title: Text(custom[index]['title']?.toString() ?? '自定义操作'),
              onTap: () => Navigator.pop(context, index),
            ),
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'open') {
      onOpen(item);
      return;
    }
    if (action == 'home') {
      await onOpenUrl('hiker://home');
      return;
    }
    if (action == 'download') {
      await onOpenUrl('download://${item.url}');
      return;
    }
    if (action == 'copy_url') {
      await Clipboard.setData(ClipboardData(text: item.url));
      SmartDialog.showToast(item.url.isEmpty ? '链接为空' : '链接已复制');
      return;
    }
    if (action == 'copy_text') {
      final text = item.content.isEmpty ? item.title : item.content;
      await Clipboard.setData(ClipboardData(text: text));
      SmartDialog.showToast('文本已复制');
      return;
    }
    if (action == 'debug') {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hiker Item'),
          content: SingleChildScrollView(
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert(item.raw),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }
    if (action is int) {
      onLongAction(item, custom[action]);
    }
  }
}

class _NativeMovieDetailHeader extends StatelessWidget {
  const _NativeMovieDetailHeader({required this.view});

  final HikerNativeView view;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final height = view.number('backdropHeight', 260).clamp(220, 420);
    final cover = view.itemString(
      'cover',
      view.itemString('coverUrl'),
    );
    final title = view.itemString('title');
    final original = view.itemString('original');
    final meta = view.itemString('meta');
    final director = view.itemString('director');
    final actors = view.itemString('actors');
    final actorLabel = view.itemString('actorLabel', '主演');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final backdropScrim = dark
        ? const Color(0x80000000)
        : const Color(0x80FFFFFF);
    final extra = [
      if (meta.isNotEmpty) meta,
      if (director.isNotEmpty) '导演：$director',
      if (actors.isNotEmpty) '$actorLabel：$actors',
    ].join(' · ');
    return SizedBox(
      key: const ValueKey('hiker-native-detail-header'),
      height: height.toDouble(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: dark
                ? const Color(0xFF1B1B1B)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          ClipRect(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: _HikerImage(url: cover, showErrorIcon: false),
            ),
          ),
          ColoredBox(
            key: const ValueKey('hiker-native-detail-scrim'),
            color: backdropScrim,
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  key: const ValueKey('hiker-native-detail-cover'),
                  width: 95,
                  height: 130,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _HikerImage(url: cover),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        HikerStyledText(
                          title,
                          maxLines: 2,
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: view.number('titleSize', 25),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (original.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: HikerStyledText(
                              original,
                              maxLines: 1,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        if (extra.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: HikerStyledText(
                              extra,
                              maxLines: 3,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NativeExpandableIntro extends StatefulWidget {
  const _NativeExpandableIntro({required this.view});

  final HikerNativeView view;

  @override
  State<_NativeExpandableIntro> createState() => _NativeExpandableIntroState();
}

class _NativeExpandableIntroState extends State<_NativeExpandableIntro> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final text = view.itemString('text');
    final title = view.string('title', '剧情简介');
    final previewLines = view.integer('previewLines', 3).clamp(1, 20);
    final textSize = view.number('textSize', 14);
    final titleSize = view.number('titleSize', 15);
    final inset = view.number('inset', 16);
    final spacing = view.number('lineSpacing', 3);
    final canExpand = text.runes.length > previewLines * 22;
    return Padding(
      key: const ValueKey('hiker-native-expandable-intro'),
      padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            HikerStyledText(
              title,
              maxLines: 1,
              style: TextStyle(
                color:
                    _hikerColor(view.string('titleColor')) ??
                    const Color(0xFF1E88E5),
                fontSize: titleSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (title.isNotEmpty) const SizedBox(height: 8),
          HikerStyledText(
            text,
            maxLines: expanded ? null : previewLines,
            style: TextStyle(
              color:
                  _hikerColor(view.string('textColor')) ??
                  Theme.of(context).colorScheme.onSurface,
              fontSize: textSize,
              height: (textSize + spacing) / textSize,
            ),
          ),
          if (canExpand)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => expanded = !expanded),
                child: Text(
                  expanded ? '收起' : '展开',
                  style: TextStyle(
                    color:
                        _hikerColor(view.string('moreColor')) ??
                        const Color(0xFF1E88E5),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NativeFloatingCategories extends StatelessWidget {
  const _NativeFloatingCategories({
    required this.item,
    required this.view,
    required this.onOpen,
  });

  final HikerItem item;
  final HikerNativeView view;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final groups = <Map<String, dynamic>>[
      for (final value in (view.raw['groups'] as List? ?? const []))
        if (value is Map)
          value.map((key, value) => MapEntry(key.toString(), value)),
    ];
    if (groups.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final rowHeight = view.number('rowHeight', 44).clamp(36, 64);
    final maxHeight = view.number('maxHeight', 360).clamp(120, 600).toDouble();
    return Container(
      key: const ValueKey('hiker-native-floating-categories'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final group in groups)
              _NativeFloatingCategoryRow(
                item: item,
                group: group,
                rowHeight: rowHeight.toDouble(),
                onOpen: onOpen,
              ),
          ],
        ),
      ),
    );
  }
}

class _NativeFloatingCategoryRow extends StatelessWidget {
  const _NativeFloatingCategoryRow({
    required this.item,
    required this.group,
    required this.rowHeight,
    required this.onOpen,
  });

  final HikerItem item;
  final Map<String, dynamic> group;
  final double rowHeight;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rawTitle = group['title']?.toString().trim() ?? '';
    final genericTitle = rawTitle.replaceFirst(RegExp(r'[：:]$'), '') == '分类';
    final title = genericTitle ? '' : rawTitle;
    final selected = group['selected']?.toString() ?? '';
    final entries = group['items'] is List
        ? (group['items'] as List)
              .whereType<Map>()
              .map(
                (value) => value.map(
                  (key, value) => MapEntry(key.toString(), value),
                ),
              )
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: [
          if (title.isNotEmpty)
            SizedBox(
              width: 64,
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in entries)
                    _NativeFloatingCategoryButton(
                      item: item,
                      entry: entry,
                      selected: entry['id']?.toString() == selected,
                      onOpen: onOpen,
                    ),
                ],
              ),
            ),
          ),
          if (entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: HikerExpandButton(
                key: ValueKey(
                  'hiker-native-category-expand-${title.isEmpty ? 'default' : title}',
                ),
                onPressed: () => _showExpanded(context, entries),
              ),
            ),
        ],
      ),
    );
  }

  HikerItem _entryItem(Map<String, dynamic> entry) {
    return item.copyWith({
      'title': entry['title']?.toString() ?? '',
      'url': entry['url']?.toString() ?? entry['actionUrl']?.toString() ?? '',
      'col_type': 'text_1',
    });
  }

  Future<void> _showExpanded(
    BuildContext context,
    List<Map<String, dynamic>> entries,
  ) async {
    final colors = Theme.of(context).colorScheme;
    final value = await showHikerChoiceGridDialog<Map<String, dynamic>>(
      context: context,
      entries: [
        for (final entry in entries)
          HikerChoiceEntry(
            value: entry,
            label: entry['title']?.toString() ?? '',
            selected: entry['id']?.toString() == group['selected']?.toString(),
            builder: (context) => HikerStyledText(
              entry['title']?.toString() ?? '',
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: entry['id']?.toString() == group['selected']?.toString()
                    ? colors.primary
                    : colors.onSurface,
                fontWeight:
                    entry['id']?.toString() == group['selected']?.toString()
                    ? FontWeight.w600
                    : null,
              ),
            ),
          ),
      ],
    );
    if (value == null || !context.mounted) return;
    onOpen(_entryItem(value));
  }
}

class _NativeFloatingCategoryButton extends StatelessWidget {
  const _NativeFloatingCategoryButton({
    required this.item,
    required this.entry,
    required this.selected,
    required this.onOpen,
  });

  final HikerItem item;
  final Map<String, dynamic> entry;
  final bool selected;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = entry['title']?.toString() ?? '';
    final url =
        entry['url']?.toString() ?? entry['actionUrl']?.toString() ?? '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: url.isEmpty
          ? null
          : () => onOpen(
              item.copyWith({
                'title': title,
                'url': url,
                'col_type': 'text_1',
              }),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          title,
          maxLines: 1,
          style: TextStyle(
            color: selected ? colors.primary : colors.onSurface,
            fontSize: 16,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

Color? _hikerColor(String value) {
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  return parsed == null ? null : Color(parsed);
}

class _NativeCarouselItem extends StatefulWidget {
  const _NativeCarouselItem({
    required this.item,
    required this.carousel,
    required this.onOpen,
  });

  final HikerItem item;
  final HikerNativeCarousel carousel;
  final ValueChanged<HikerItem> onOpen;

  @override
  State<_NativeCarouselItem> createState() => _NativeCarouselItemState();
}

class _NativeCarouselItemState extends State<_NativeCarouselItem> {
  late final PageController _pageController;
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    if (widget.carousel.autoplay && widget.carousel.items.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted || !_pageController.hasClients) return;
        final next = _index + 1;
        if (next >= widget.carousel.items.length) {
          if (widget.carousel.noLoop) {
            _timer?.cancel();
            return;
          }
          _pageController.animateToPage(
            0,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        } else {
          _pageController.animateToPage(
            next,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final carousel = widget.carousel;
    final height = carousel.fixedHeight > 0
        ? carousel.fixedHeight
        : carousel.height;
    final radius = BorderRadius.circular(carousel.cornerRadius);
    return Padding(
      key: const ValueKey('hiker-native-carousel'),
      padding: EdgeInsets.fromLTRB(carousel.inset, 6, carousel.inset, 6),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: carousel.items.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) {
                final entry = carousel.items[index];
                final headers = carousel.imageHeaders;
                final pic = headers.isEmpty
                    ? entry.pic
                    : '${entry.pic}@headers=${jsonEncode(headers)}';
                return GestureDetector(
                  onTap: () => widget.onOpen(
                    widget.item.copyWith({
                      'title': entry.title,
                      'url': entry.url,
                      'pic': entry.pic,
                    }),
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _HikerImage(url: pic),
                        if (carousel.style == 'overlay')
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Color(0xAA000000),
                                ],
                              ),
                            ),
                          ),
                        if (entry.title.isNotEmpty)
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                18,
                              ),
                              child: HikerStyledText(
                                entry.title,
                                maxLines: 2,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (carousel.items.length > 1)
              Positioned(
                right: 10,
                bottom: 8,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        var index = 0;
                        index < carousel.items.length;
                        index++
                      )
                        AnimatedContainer(
                          key: ValueKey('hiker-carousel-dot-$index'),
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: index == _index
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CardPairGroup extends StatelessWidget {
  const _CardPairGroup({
    super.key,
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          children: [
            Expanded(child: first),
            const SizedBox(height: 15),
            Expanded(child: second),
          ],
        ),
      ),
    );
  }
}

class _TextItem extends StatelessWidget {
  const _TextItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = const {
      'text_2',
      'text_3',
      'text_4',
      'text_5',
    }.contains(type);
    final alignLeft = item.extra.textAlign.toLowerCase() == 'left';
    final alignment = compact && !alignLeft
        ? TextAlign.center
        : type == 'text_center_1'
        ? TextAlign.center
        : TextAlign.start;
    final colors = Theme.of(context).colorScheme;
    final explicitColor = item.extra.textColor == 0
        ? null
        : Color(item.extra.textColor);
    final compactColor =
        explicitColor ??
        (item.selected
            ? colors.primary
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFAAAAAA)
            : HikerStyleTokens.textSecondary);
    final explicitBackground = _parseHikerColor(
      item.extra.backgroundColor,
    );
    final compactFill =
        explicitBackground ??
        (item.selected
            ? colors.primaryContainer.withValues(alpha: 0.68)
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF2D2D2D)
            : HikerStyleTokens.compactFill);
    if (compact) {
      return SizedBox(
        key: ValueKey('hiker-compact-$type'),
        height: 40,
        child: _TapSurface(
          onTap: onTap,
          filled: true,
          fillColor: compactFill,
          cornerRadius: 8,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: type == 'text_5' ? 5 : 10,
            ),
            child: Align(
              alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
              child: HikerStyledText(
                item.title,
                key: const ValueKey('hiker-compact-text-label'),
                maxLines: 1,
                textAlign: alignment,
                style: TextStyle(
                  fontSize: switch (type) {
                    'text_3' ||
                    'text_4' => HikerStyleTokens.textCompactFontSize,
                    'text_5' => 15,
                    _ => HikerStyleTokens.textCompactFontSize,
                  },
                  color: compactColor,
                  fontWeight: item.selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final hasDesc =
        item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null';
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        key: ValueKey('hiker-text-spacing-$type'),
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 1.2),
        child: Column(
          crossAxisAlignment: alignment == TextAlign.center
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: HikerStyledText(
                item.title,
                key: const ValueKey('hiker-text-title'),
                maxLines: 3,
                textAlign: alignment,
                style: TextStyle(
                  fontSize: HikerStyleTokens.textOneFontSize,
                  fontWeight: FontWeight.w500,
                  color: explicitColor,
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (hasDesc)
              Padding(
                padding: type == 'text_center_1'
                    ? const EdgeInsets.fromLTRB(4, 0, 4, 4)
                    : const EdgeInsets.all(4),
                child: HikerStyledText(
                  item.desc,
                  maxLines: 3,
                  textAlign: alignment,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (hasDesc && type != 'text_center_1') const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}

String _hikerImageReferer(HikerItem item) {
  final explicit = item.extra.referer.trim();
  final explicitUri = Uri.tryParse(explicit);
  if (explicitUri != null &&
      (explicitUri.scheme == 'http' || explicitUri.scheme == 'https') &&
      explicitUri.hasAuthority) {
    return explicit;
  }
  final targetUri = Uri.tryParse(item.url.trim());
  if (targetUri != null &&
      (targetUri.scheme == 'http' || targetUri.scheme == 'https') &&
      targetUri.hasAuthority) {
    return item.url.trim();
  }
  return '';
}

class _MovieItem extends StatelessWidget {
  const _MovieItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    if (type == 'movie_1_vertical_pic_blur') {
      return _TapSurface(
        onTap: onTap,
        child: _MovieBlurCard(item: item),
      );
    }
    if (type == 'movie_1' || type == 'movie_1_left_pic') {
      final picture = SizedBox(
        width: 130,
        height: 90,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: _HikerImage(url: item.pic, fallbackReferer: imageReferer),
        ),
      );
      final text = Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: _MovieText(
            item: item,
            titleFontSize: 16,
            descFontSize: 14,
            descMaxLines: 2,
            descGap: 10,
          ),
        ),
      );
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          key: ValueKey('hiker-movie-row-spacing-$type'),
          padding: type == 'movie_1'
              ? const EdgeInsets.only(top: 10, bottom: 11)
              : const EdgeInsets.only(top: 15, bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: type == 'movie_1'
                ? [text, picture, const SizedBox(width: 10)]
                : [const SizedBox(width: 10), picture, text],
          ),
        ),
      );
    }
    if (type == 'movie_1_vertical_pic') {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          key: const ValueKey('hiker-movie-vertical-spacing'),
          padding: const EdgeInsets.only(top: 12, bottom: 1.2),
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: 5, bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 95,
                  height: 130,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _HikerImage(
                      url: item.pic,
                      fallbackReferer: imageReferer,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MovieText(
                    item: item,
                    titleFontSize: 16.5,
                    descFontSize: 14,
                    descMaxLines: 3,
                    descGap: 15,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _MovieGridCard(
      key: const ValueKey('hiker-movie-grid-card'),
      item: item,
      type: type,
      imageHeight: type == 'movie_2' ? 120 : 150,
      descFontSize: type.startsWith('movie_3') ? 14 : 12,
      descAlignment: type == 'movie_2' ? TextAlign.end : TextAlign.center,
      marquee: type == 'movie_3_marquee',
      onTap: onTap,
    );
  }
}

class _MovieGridCard extends StatelessWidget {
  const _MovieGridCard({
    super.key,
    required this.item,
    required this.type,
    required this.imageHeight,
    required this.descFontSize,
    required this.descAlignment,
    required this.marquee,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final double imageHeight;
  final double descFontSize;
  final TextAlign descAlignment;
  final bool marquee;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    final showDesc =
        item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null';
    return _TapSurface(
      onTap: onTap,
      filled: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: imageHeight,
            child: ClipRRect(
              key: const ValueKey('hiker-movie-image-clip'),
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _HikerImage(url: item.pic, fallbackReferer: imageReferer),
                  if (showDesc)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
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
                        child: Padding(
                          padding: type.startsWith('movie_3')
                              ? const EdgeInsets.fromLTRB(4, 5, 4, 2)
                              : const EdgeInsets.all(5),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-movie-grid-desc'),
                            maxLines: 1,
                            textAlign: descAlignment,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: descFontSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            key: const ValueKey('hiker-movie-grid-title'),
            padding: const EdgeInsets.all(4),
            child: marquee
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Center(
                      child: HikerStyledText(
                        item.title,
                        maxLines: 1,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  )
                : HikerStyledText(
                    item.title,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MovieBlurCard extends StatelessWidget {
  const _MovieBlurCard({required this.item});

  final HikerItem item;

  @override
  Widget build(BuildContext context) {
    final imageReferer = _hikerImageReferer(item);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gradientColors = dark
        ? const [
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0x801B1B1B),
            Color(0xFF1B1B1B),
            Color(0xFF1B1B1B),
          ]
        : const [
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x80FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
          ];
    return Stack(
      key: const ValueKey('hiker-movie-blur-card'),
      children: [
        Positioned.fill(
          child: ColoredBox(
            color: dark
                ? const Color(0xFF1B1B1B)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
        Positioned.fill(
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 25, sigmaY: 25),
              child: _HikerImage(
                url: item.pic,
                fallbackReferer: imageReferer,
                showErrorIcon: false,
                cacheWidth: 320,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ColoredBox(
            color: dark ? const Color(0x80000000) : const Color(0x80FFFFFF),
          ),
        ),
        if (item.extra.gradient)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  stops: const [0, 0.2, 0.4, 0.6, 0.8, 1],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 85, 0, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 15),
              SizedBox(
                key: const ValueKey('hiker-movie-blur-cover'),
                width: 95,
                height: 130,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _HikerImage(
                    url: item.pic,
                    fallbackReferer: imageReferer,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 9, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HikerStyledText(
                        item.title,
                        key: const ValueKey('hiker-movie-blur-title'),
                        maxLines: 3,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 16.5,
                        ),
                      ),
                      if (item.desc.isNotEmpty &&
                          item.desc != '*' &&
                          item.desc != 'null')
                        Padding(
                          padding: const EdgeInsets.only(top: 15),
                          child: HikerStyledText(
                            item.desc,
                            key: const ValueKey('hiker-movie-blur-desc'),
                            maxLines: 3,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 15,
                              height: 1.45,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MovieText extends StatelessWidget {
  const _MovieText({
    required this.item,
    required this.titleFontSize,
    required this.descFontSize,
    this.descMaxLines = 1,
    this.descGap = 0,
  });

  final HikerItem item;
  final double titleFontSize;
  final double descFontSize;
  final int descMaxLines;
  final double descGap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        HikerStyledText(
          item.title,
          maxLines: 2,
          style: TextStyle(
            fontSize: titleFontSize,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (item.desc.isNotEmpty && item.desc != '*' && item.desc != 'null')
          Padding(
            padding: EdgeInsets.only(top: descGap),
            child: HikerStyledText(
              item.desc,
              maxLines: descMaxLines,
              style: TextStyle(
                fontSize: descFontSize,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _PictureItem extends StatelessWidget {
  const _PictureItem({
    required this.item,
    required this.type,
    required this.contentInset,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final int contentInset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (type == 'pic_1_center') {
      return _TapSurface(
        onTap: onTap,
        child: Center(
          child: _HikerImage(
            url: item.pic,
            fit: BoxFit.contain,
          ),
        ),
      );
    }
    if (type == 'pic_1_full') {
      return _TapSurface(
        onTap: onTap,
        child: _HikerImage(url: item.pic),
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
                          fontSize: 16,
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
      final imageReferer = _hikerImageReferer(item);
      final textInset = contentInset > 0 ? contentInset.toDouble() : 12.0;
      return _TapSurface(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              key: const ValueKey('hiker-pic-1-full-bleed'),
              aspectRatio: 2,
              child: _HikerImage(
                url: item.pic,
                fallbackReferer: imageReferer,
              ),
            ),
            if (item.title.isNotEmpty ||
                (item.desc.isNotEmpty &&
                    item.desc != '*' &&
                    item.desc != 'null'))
              Padding(
                padding: EdgeInsets.fromLTRB(textInset, 10, textInset, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.title.isNotEmpty)
                      HikerStyledText(
                        item.title,
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (item.desc.isNotEmpty &&
                        item.desc != '*' &&
                        item.desc != 'null') ...[
                      const SizedBox(height: 10),
                      HikerStyledText(
                        item.desc,
                        maxLines: 3,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const ColoredBox(
              color: HikerStyleTokens.lineBlank,
              child: SizedBox(height: 12, width: double.infinity),
            ),
          ],
        ),
      );
    }
    if (type == 'pic_1_card') {
      final image = AspectRatio(
        aspectRatio: 2,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: _HikerImage(url: item.pic),
        ),
      );
      return _TapSurface(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  image,
                  if (item.title.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    HikerStyledText(
                      item.title,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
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
            const ColoredBox(
              color: HikerStyleTokens.lineBlank,
              child: SizedBox(height: 12, width: double.infinity),
            ),
          ],
        ),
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
    final blur = int.tryParse(item.desc.trim())?.clamp(0, 25) ?? 15;
    final center = type == 'card_pic_3_center';
    if (type == 'card_pic_3' || type == 'card_pic_3_center') {
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: AspectRatio(
          aspectRatio: 1,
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
                child: HikerStyledText(
                  item.title,
                  maxLines: 2,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                ),
              ),
          ],
        ),
      );
    }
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
          if (item.title.isNotEmpty)
            Align(
              alignment: center ? Alignment.center : Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: HikerStyledText(
                  item.title,
                  maxLines: 2,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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
          final oneColumnHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : ((constraints.maxWidth - 45) / 3).clamp(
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

class _IconItem extends StatelessWidget {
  const _IconItem({
    required this.item,
    required this.type,
    required this.onTap,
    this.dense = false,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    if (type == 'icon_1_search') {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                const Icon(Icons.search, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: HikerStyledText(
                    item.title.isEmpty ? '搜索' : item.title,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (type == 'icon_1_left_pic') {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 11),
          child: Row(
            children: [
              const SizedBox(width: 10),
              SizedBox(
                width: 60,
                height: 60,
                child: _HikerImage(url: item.pic),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HikerStyledText(
                        item.title,
                        maxLines: 2,
                        style: const TextStyle(fontSize: 16),
                      ),
                      if (item.desc.isNotEmpty &&
                          item.desc != '*' &&
                          item.desc != 'null') ...[
                        const SizedBox(height: 10),
                        HikerStyledText(
                          item.desc,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final inline = const {
      'icon_2',
      'icon_2_round',
      'icon_small_3',
      'icon_3_fill',
      'icon_3_round_fill',
    }.contains(type);
    final round = type.contains('round');
    final circle = type == 'icon_5' || round;
    final imageSize = dense
        ? 20.0
        : type == 'icon_4_card'
        ? 44.0
        : type == 'icon_4' || type == 'icon_round_4'
        ? 42.0
        : type == 'icon_small_4' || type == 'icon_round_small_4'
        ? 32.0
        : type == 'icon_3_fill' || type == 'icon_3_round_fill'
        ? 24.0
        : type == 'icon_small_3'
        ? 28.0
        : type == 'icon_2_round'
        ? 32.0
        : type.startsWith('icon_2')
        ? 28.0
        : 32.0;
    final image = item.pic.isEmpty
        ? Icon(
            Icons.widgets_outlined,
            size: imageSize,
            color: Theme.of(context).colorScheme.primary,
          )
        : _HikerImage(
            url: item.pic,
            width: imageSize,
            height: imageSize,
            fit: type == 'icon_5_no_crop' ? BoxFit.contain : BoxFit.cover,
          );
    final roundedImage = ClipRRect(
      borderRadius: BorderRadius.circular(circle ? 100 : 6),
      child: image,
    );
    if (inline) {
      final iconTwo = type.startsWith('icon_2');
      final fill = type.contains('fill');
      final smallThree = type == 'icon_small_3';
      return _TapSurface(
        onTap: onTap,
        filled: const {
          'icon_2',
          'icon_2_round',
          'icon_3_fill',
          'icon_3_round_fill',
          'icon_4_card',
        }.contains(type),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: iconTwo
                ? 60
                : fill
                ? 44
                : 32,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: iconTwo ? 2 : 0,
            ),
            child: Row(
              children: [
                if (iconTwo) const SizedBox(width: 5),
                if (fill) const SizedBox(width: 8),
                SizedBox.square(
                  dimension: imageSize,
                  child: roundedImage,
                ),
                SizedBox(
                  width: smallThree
                      ? 6
                      : iconTwo
                      ? 10
                      : 5,
                ),
                Expanded(
                  child: HikerStyledText(
                    item.title,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      color: fill
                          ? Theme.of(context).colorScheme.onSurface
                          : null,
                    ),
                  ),
                ),
                if (iconTwo) const SizedBox(width: 5),
              ],
            ),
          ),
        ),
      );
    }
    return _TapSurface(
      onTap: onTap,
      filled: type == 'icon_4_card',
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(circle ? 100 : 8),
              child: image,
            ),
            const SizedBox(height: 10),
            HikerStyledText(
              item.title,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextIconItem extends StatelessWidget {
  const _TextIconItem({required this.item, required this.onTap});

  final HikerItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: HikerStyledText(
                item.title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 28,
              height: 28,
              child: item.pic.isEmpty
                  ? Icon(
                      Icons.chevron_right,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    )
                  : _HikerImage(url: item.pic),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvatarItem extends StatelessWidget {
  const _AvatarItem({required this.item, required this.onTap});

  final HikerItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            ClipOval(
              child: SizedBox(
                key: const ValueKey('hiker-avatar-image'),
                width: 28,
                height: 28,
                child: item.pic.isEmpty
                    ? const Icon(Icons.person_outline)
                    : _HikerImage(url: item.pic),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: HikerStyledText(
                item.title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (item.desc.isNotEmpty) ...[
              const SizedBox(width: 10),
              HikerStyledText(
                item.desc,
                maxLines: 1,
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HikerEmbeddedWebView extends StatefulWidget {
  const _HikerEmbeddedWebView({
    required this.item,
    required this.onOpenUrl,
    required this.onPlayback,
    required this.onRule,
    this.onUrlInterceptor,
  });

  final HikerItem item;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(String payload) onPlayback;
  final Future<void> Function(String payload) onRule;
  final Future<String?> Function(HikerItem item, String url)? onUrlInterceptor;

  @override
  State<_HikerEmbeddedWebView> createState() => _HikerEmbeddedWebViewState();
}

class _HikerEmbeddedWebViewState extends State<_HikerEmbeddedWebView> {
  static const _fitScript = r'''
(() => {
  const apply = () => {
    let viewport = document.querySelector('meta[name="viewport"]');
    if (!viewport) {
      viewport = document.createElement('meta');
      viewport.name = 'viewport';
      viewport.content =
        'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no';
      (document.head || document.documentElement).appendChild(viewport);
    }
    if (!document.getElementById('__yuan_ying_hiker_fit__')) {
      const style = document.createElement('style');
      style.id = '__yuan_ying_hiker_fit__';
      style.textContent = `
        html, body {
          width: 100% !important;
          max-width: 100% !important;
          overflow-x: hidden !important;
          overscroll-behavior-x: none !important;
        }
        html::-webkit-scrollbar,
        body::-webkit-scrollbar,
        *::-webkit-scrollbar {
          width: 0 !important;
          height: 0 !important;
          display: none !important;
        }
      `;
      (document.head || document.documentElement).appendChild(style);
    }
  };
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', apply, {once: true});
  } else {
    apply();
  }
})();
''';

  bool _loaded = false;
  bool _sniffOpened = false;
  String _error = '';
  String _pageUrl = '';
  String _userAgent = '';
  late InAppWebViewInitialData? _initialDocument;
  late InAppWebViewSettings _initialSettings;
  late UnmodifiableListView<UserScript> _initialUserScripts;
  late URLRequest? _initialRequest;
  late String _bridgeSource;
  final HikerWebResourceRegistry _resourceRegistry = HikerWebResourceRegistry();
  InAppWebViewController? _webViewController;
  late final String _handlerName =
      'hikerBridge${identityHashCode(this).toRadixString(16)}';

  @override
  void initState() {
    super.initState();
    _pageUrl = widget.item.url;
    _userAgent = widget.item.extra.ua;
    _prepareInitialWebView();
    _resourceRegistry.record(
      url: widget.item.url,
      headers: _initialHeaders(),
      pageUrl: widget.item.url,
      method: 'GET',
    );
  }

  @override
  void didUpdateWidget(covariant _HikerEmbeddedWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.url == widget.item.url &&
        oldWidget.item.raw == widget.item.raw) {
      return;
    }
    _resourceRegistry.clear();
    _pageUrl = widget.item.url;
    _userAgent = widget.item.extra.ua;
    _sniffOpened = false;
    _loaded = false;
    _error = '';
    _prepareInitialWebView();
    _resourceRegistry.record(
      url: widget.item.url,
      headers: _initialHeaders(),
      pageUrl: widget.item.url,
    );
  }

  void _prepareInitialWebView() {
    _initialDocument = _initialData(widget.item.url);
    _bridgeSource = _bridgeScript();
    final injectedScript = widget.item.extra.js.trim();
    final blockRules = widget.item.extra.blockRules;
    final windowsContentBlocking =
        defaultTargetPlatform == TargetPlatform.windows;
    final blockers = windowsContentBlocking
        ? const <ContentBlocker>[]
        : _contentBlockers(blockRules);
    _initialUserScripts = UnmodifiableListView([
      UserScript(
        source: _fitScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
      UserScript(
        source: _bridgeSource,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      ),
      if (injectedScript.isNotEmpty)
        UserScript(
          source: injectedScript,
          injectionTime: widget.item.extra.jsLoadingInject
              ? UserScriptInjectionTime.AT_DOCUMENT_START
              : UserScriptInjectionTime.AT_DOCUMENT_END,
        ),
    ]);
    _initialSettings = InAppWebViewSettings(
      javaScriptEnabled: true,
      useHybridComposition: defaultTargetPlatform == TargetPlatform.android,
      allowUniversalAccessFromFileURLs: true,
      allowFileAccessFromFileURLs: true,
      supportZoom: false,
      horizontalScrollBarEnabled: false,
      verticalScrollBarEnabled: false,
      disableHorizontalScroll: true,
      overScrollMode: OverScrollMode.NEVER,
      useWideViewPort: true,
      loadWithOverviewMode: true,
      userAgent: _userAgent.isEmpty ? null : _userAgent,
      contentBlockers: windowsContentBlocking ? null : blockers,
      mediaPlaybackRequiresUserGesture: !widget.item.extra.autoPlay,
      disableContextMenu: !widget.item.extra.imgLongClick,
      useShouldInterceptRequest: true,
      useShouldOverrideUrlLoading: true,
      useShouldInterceptAjaxRequest: true,
      useShouldInterceptFetchRequest: true,
      useOnLoadResource: true,
      interceptOnlyAsyncAjaxRequests: false,
    );
    _initialRequest = _initialDocument == null
        ? URLRequest(
            url: WebUri(widget.item.url),
            headers: _initialHeaders(),
          )
        : null;
  }

  @override
  void dispose() {
    _resourceRegistry.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isEmptyEmbeddedWebViewUrl(widget.item.url)) {
      return const SizedBox.shrink();
    }
    final uri = Uri.tryParse(widget.item.url);
    if (uri == null || !const {'http', 'https', 'data'}.contains(uri.scheme)) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: HikerStyledText(
          widget.item.title.isEmpty ? '内嵌网页地址无效' : widget.item.title,
        ),
      );
    }
    final compact = widget.item.title.isEmpty && _initialDocument != null;
    final blockRules = widget.item.extra.blockRules;
    final windowsContentBlocking =
        defaultTargetPlatform == TargetPlatform.windows;
    final colors = Theme.of(context).colorScheme;
    return KeyedSubtree(
      key: hikerEmbeddedWebViewKey(widget.item),
      child: SizedBox(
        key: const ValueKey('hiker-webview-fullscreen'),
        height: _height(widget.item, context),
        child: Stack(
          children: [
            Positioned.fill(
              child: InAppWebView(
                initialUrlRequest: _initialRequest,
                initialData: _initialDocument,
                initialUserScripts: _initialUserScripts,
                initialSettings: _initialSettings,
                shouldInterceptRequest: (_, request) async {
                  final target = request.url.toString();
                  unawaited(
                    _recordResource(
                      target,
                      headers: request.headers,
                      method: request.method ?? 'GET',
                    ),
                  );
                  if (windowsContentBlocking &&
                      _shouldBlockResource(target, blockRules)) {
                    return WebResourceResponse(
                      contentType: 'text/plain',
                      contentEncoding: 'utf-8',
                      data: Uint8List(0),
                      headers: const <String, String>{},
                      statusCode: 204,
                      reasonPhrase: 'No Content',
                    );
                  }
                  return null;
                },
                shouldInterceptAjaxRequest: (_, request) async {
                  final target = request.url?.toString() ?? '';
                  if (target.isNotEmpty) {
                    unawaited(
                      _recordResource(
                        target,
                        headers: request.headers?.getHeaders(),
                        method: request.method ?? 'GET',
                      ),
                    );
                  }
                  return request;
                },
                shouldInterceptFetchRequest: (_, request) async {
                  final target = request.url?.toString() ?? '';
                  if (target.isNotEmpty) {
                    unawaited(
                      _recordResource(
                        target,
                        headers: request.headers,
                        method: request.method ?? 'GET',
                      ),
                    );
                  }
                  return request;
                },
                onLoadResource: (_, resource) {
                  final target = resource.url?.toString() ?? '';
                  if (target.isNotEmpty) unawaited(_recordResource(target));
                },
                onUpdateVisitedHistory: (_, url, _) {
                  final target = url?.toString() ?? '';
                  if (target.isNotEmpty) {
                    _pageUrl = target;
                    unawaited(_syncPageUrlToBridge());
                  }
                },
                onReceivedHttpError: (_, request, errorResponse) {
                  final target = request.url.toString();
                  unawaited(
                    _recordResource(
                      target,
                      headers: request.headers,
                      method: request.method ?? 'GET',
                    ),
                  );
                  debugPrint(
                    '[Hiker][webview-http-error] '
                    '${errorResponse.statusCode} $target',
                  );
                  if (mounted &&
                      request.isForMainFrame != false &&
                      (errorResponse.statusCode ?? 0) >= 400) {
                    setState(() {
                      _loaded = false;
                      _error = '网页返回 HTTP ${errorResponse.statusCode}';
                    });
                  }
                },
                onWebViewCreated: (controller) {
                  _webViewController = controller;
                  controller.addJavaScriptHandler(
                    handlerName: _handlerName,
                    callback: _handleBridge,
                  );
                },
                onLoadStart: (_, url) {
                  final target = url?.toString() ?? '';
                  if (target.isEmpty) return;
                  _pageUrl = target;
                  if (mounted) {
                    setState(() {
                      _loaded = false;
                      _error = '';
                    });
                  }
                  _resourceRegistry
                    ..clear()
                    ..record(
                      url: target,
                      headers: _initialHeaders(),
                      pageUrl: target,
                    );
                },
                onLoadStop: (controller, _) async {
                  final current = (await controller.getUrl())?.toString() ?? '';
                  if (current.isNotEmpty) _pageUrl = current;
                  await controller.evaluateJavascript(
                    source: _bridgeSource,
                  );
                  await _collectPageResources(controller);
                  await _syncRegistryToBridge();
                  await _maybeOpenSniffedPlayback(controller);
                  if (!mounted) return;
                  setState(() {
                    _loaded = true;
                  });
                },
                onReceivedError: (_, request, error) {
                  if (!mounted || request.isForMainFrame != true) return;
                  setState(() {
                    _loaded = false;
                    _error = error.description;
                  });
                },
                onConsoleMessage: (_, message) {
                  debugPrint(
                    '[Hiker][webview-console] ${message.message}',
                  );
                },
                shouldOverrideUrlLoading: (_, action) async {
                  final value = action.request.url?.toString() ?? '';
                  if (value.isNotEmpty) {
                    unawaited(
                      _recordResource(
                        value,
                        headers: action.request.headers,
                        method: action.request.method ?? 'GET',
                      ),
                    );
                  }
                  if (widget.item.extra.urlInterceptor.trim().isNotEmpty &&
                      widget.onUrlInterceptor != null) {
                    final target = await widget.onUrlInterceptor!(
                      widget.item,
                      value,
                    );
                    if (target != null) {
                      if (target.isNotEmpty &&
                          target != 'false' &&
                          target != 'hiker://empty') {
                        await widget.onOpenUrl(target);
                      }
                      return NavigationActionPolicy.CANCEL;
                    }
                  }
                  final uri = Uri.tryParse(value);
                  final scheme = uri?.scheme.toLowerCase() ?? '';
                  if (scheme == 'web') {
                    final target = value.substring(
                      value.indexOf('://') + 3,
                    );
                    await widget.onOpenUrl(target);
                    return NavigationActionPolicy.CANCEL;
                  }
                  if (const {
                    'hiker',
                    'video',
                    'x5play',
                    'toast',
                    'x5webview',
                  }.contains(scheme)) {
                    await widget.onOpenUrl(value);
                    return NavigationActionPolicy.CANCEL;
                  }
                  return NavigationActionPolicy.ALLOW;
                },
              ),
            ),
            if (!compact &&
                widget.item.extra.showProgress &&
                !_loaded &&
                _error.isEmpty)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (!compact && _error.isNotEmpty)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ColoredBox(
                  color: colors.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      '网页加载失败：$_error',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Map<String, String> _initialHeaders() {
    final headers = _headers(widget.item.raw['headers'])
      ..addAll(widget.item.extra.headers);
    final extraHeaders = widget.item.raw['extra'];
    if (extraHeaders is Map) {
      headers.addAll(_headers(extraHeaders['headers']));
    }
    if (widget.item.extra.referer.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'referer')) {
      headers['Referer'] = widget.item.extra.referer;
    }
    return HikerWebResourceRegistry.normalizeHeaders(headers);
  }

  Future<void> _recordResource(
    String url, {
    Object? headers,
    String method = 'GET',
    String? pageUrl,
  }) {
    if (url.trim().isEmpty) return Future<void>.value();
    _resourceRegistry.record(
      url: url,
      headers: _headers(headers),
      method: method,
      pageUrl: pageUrl ?? _pageUrl,
    );
    return _syncResourceToBridge(url);
  }

  Future<void> _collectPageResources(
    InAppWebViewController controller,
  ) async {
    try {
      final raw = await controller.evaluateJavascript(
        source:
            'window.fba && window.fba.getUrls ? window.fba.getUrls() : "[]"',
      );
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! List) return;
      final fallbackHeaders = <String, String>{};
      for (final entry in _initialHeaders().entries) {
        if (const {
          'referer',
          'cookie',
          'user-agent',
        }.contains(entry.key.toLowerCase())) {
          fallbackHeaders[entry.key] = entry.value;
        }
      }
      fallbackHeaders['Referer'] = _pageUrl;
      if (_userAgent.trim().isNotEmpty) {
        fallbackHeaders['User-Agent'] = _userAgent.trim();
      }
      for (final value in decoded) {
        final url = value.toString().trim();
        if (url.isNotEmpty) {
          _resourceRegistry.record(
            url: url,
            headers: fallbackHeaders,
            pageUrl: _pageUrl,
          );
        }
      }
    } catch (_) {
      // Resource interception remains the authoritative source.
    }
  }

  Future<void> _syncRegistryToBridge() async {
    await Future.wait([
      for (final url in _resourceRegistry.urls) _syncResourceToBridge(url),
    ]);
    await _syncPageUrlToBridge();
  }

  Future<void> _syncResourceToBridge(String url) async {
    final record = _resourceRegistry.find(url);
    if (record == null) return;
    final controller = _webViewController;
    if (controller == null) return;
    final payload = jsonEncode(record.toJson());
    try {
      await controller.evaluateJavascript(
        source:
            'window.__hikerRegisterResource && '
            'window.__hikerRegisterResource($payload)',
      );
    } catch (_) {
      // The document may be navigating while a resource event arrives.
    }
  }

  Future<void> _syncPageUrlToBridge() async {
    final controller = _webViewController;
    if (controller == null || _pageUrl.isEmpty) return;
    final pageUrl = jsonEncode(_pageUrl);
    try {
      await controller.evaluateJavascript(
        source:
            'window.__hikerSetPageUrl && '
            'window.__hikerSetPageUrl($pageUrl)',
      );
    } catch (_) {
      // The document may be navigating while the URL changes.
    }
  }

  static Map<String, String> _headers(Object? value) {
    if (value is! Map) return {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  static List<ContentBlocker> _contentBlockers(List<dynamic> rules) {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return const <ContentBlocker>[];
    }
    return [
      for (final value in rules)
        if (value != null &&
            value.toString().trim().isNotEmpty &&
            !value.toString().trim().startsWith('!!'))
          ContentBlocker(
            trigger: ContentBlockerTrigger(
              urlFilter:
                  '.*${value.toString().split('*').map(RegExp.escape).join('.*')}.*',
              urlFilterIsCaseSensitive: false,
            ),
            action: ContentBlockerAction(
              type: ContentBlockerActionType.BLOCK,
            ),
          ),
    ];
  }

  static bool _shouldBlockResource(String url, List<dynamic> rules) {
    for (final value in rules) {
      final rule = value?.toString().trim() ?? '';
      if (rule.isEmpty || rule.startsWith('!!')) continue;
      if (_matchesWildcard(url, rule)) return true;
    }
    return false;
  }

  Future<void> _maybeOpenSniffedPlayback(
    InAppWebViewController controller,
  ) async {
    if (_sniffOpened || !widget.item.extra.floatVideo) return;
    final include = widget.item.extra.videoRules;
    final exclude = widget.item.extra.videoExcludeRules;
    const mediaPattern = r'\.(?:m3u8|mp4|flv|mkv|webm|mov)(?:$|[?#])';
    for (var attempt = 0; attempt < 12; attempt++) {
      if (_sniffOpened || !mounted) return;
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 500 : 300),
      );
      final raw = await controller.evaluateJavascript(
        source:
            'window.fba && window.fba.getUrls ? window.fba.getUrls() : "[]"',
      );
      final text = raw is String ? raw : jsonEncode(raw);
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        decoded = null;
      }
      final urls = <String>[];
      void consider(String rawUrl) {
        final url = rawUrl.trim();
        if (url.isEmpty) return;
        final isMedia =
            RegExp(mediaPattern, caseSensitive: false).hasMatch(url) ||
            include.any((rule) => _matchesWildcard(url, rule));
        if (!isMedia) return;
        if (exclude.any((rule) => _matchesWildcard(url, rule))) return;
        if (!urls.contains(url)) urls.add(url);
      }

      for (final url in _resourceRegistry.urls) {
        consider(url);
      }
      if (decoded is List) {
        for (final value in decoded) {
          consider(value.toString());
        }
      }
      if (urls.isEmpty) continue;
      _sniffOpened = true;
      final cookie = await _cookieForUrl(_pageUrl);
      await widget.onPlayback(
        jsonEncode([
          for (var index = 0; index < urls.length; index++)
            {
              'title': '嗅探线路 ${index + 1}',
              'url': urls[index],
              'headers': _resourceRegistry.headersForPlayback(
                urls[index],
                pageUrl: _pageUrl,
                cookie: cookie,
              ),
              'use': index == 0,
            },
        ]),
      );
      return;
    }
  }

  Future<String> _cookieForUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      return '';
    }
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(url),
        webViewController: _webViewController,
      );
      return cookies
          .where((cookie) => cookie.name.trim().isNotEmpty)
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
    } catch (_) {
      return '';
    }
  }

  Future<String> _bridgeCookie(String url) async {
    final target = Uri.tryParse(url);
    final current = Uri.tryParse(_pageUrl);
    if (target == null ||
        current == null ||
        target.host.isEmpty ||
        current.host.isEmpty ||
        _siteKey(target.host) != _siteKey(current.host)) {
      return 'error:cannot get cookie from another domain';
    }
    return _cookieForUrl(url);
  }

  static String _siteKey(String host) {
    final parts = host.toLowerCase().split('.');
    if (parts.length <= 2) return parts.join('.');
    return parts.sublist(parts.length - 2).join('.');
  }

  static bool _matchesWildcard(String value, String pattern) {
    final regex = pattern.split('*').map(RegExp.escape).join('.*');
    return regex.isNotEmpty &&
        RegExp(regex, caseSensitive: false).hasMatch(value);
  }

  Future<dynamic> _handleBridge(List<dynamic> args) async {
    final action = args.isNotEmpty ? args.first.toString() : '';
    final payload = args.length > 1 ? args[1]?.toString() ?? '' : '';
    final bridgeArgs = _bridgeArguments(args.length > 1 ? args[1] : null);
    final first = bridgeArgs.isNotEmpty ? bridgeArgs.first : null;
    switch (action) {
      case 'playVideos':
      case 'playVideo':
        await widget.onPlayback(payload);
        return true;
      case 'open':
      case 'newPage':
      case 'toDetailPage':
        await widget.onRule(payload);
        return true;
      case 'openUrl':
      case 'openThirdApp':
      case 'showPic':
        await widget.onOpenUrl(payload);
        return true;
      case 'setWebTitle':
        if (payload.isNotEmpty && mounted) {
          setState(() {});
        }
        return true;
      case 'refreshPage':
        await widget.onOpenUrl('hiker-refresh://');
        return true;
      case 'back':
        await widget.onOpenUrl('hiker-back://');
        return true;
      case 'importRule':
        await widget.onOpenUrl(payload);
        return true;
      case 'log':
        debugPrint('[Hiker][webview] $payload');
        return true;
      case 'writeFile':
        if (bridgeArgs.length >= 2) {
          return HikerWebBridgeHost.writeFile(
            first?.toString() ?? '',
            bridgeArgs[1]?.toString() ?? '',
          );
        }
        return false;
      case 'fetchAsync':
        return HikerWebBridgeHost.fetch(
          first?.toString() ?? '',
          bridgeArgs.length > 1 ? bridgeArgs[1]?.toString() ?? '' : '',
        );
      case 'getCookie':
        return _bridgeCookie(first?.toString() ?? '');
      case 'getNetworkRecords':
        return _resourceRegistry.networkRecordsJson();
      case 'getRequestHeaders0':
        return _resourceRegistry.requestHeadersJson();
      case 'saveImage':
      case 'setAppBarColor':
        return true;
      case 'setWebUa':
        final value = first?.toString() ?? '';
        _userAgent = value;
        await _webViewController?.setSettings(
          settings: InAppWebViewSettings(
            userAgent: value.trim().isEmpty ? null : value,
          ),
        );
        await _webViewController?.reload();
        return true;
      case 'showLoading':
        SmartDialog.showLoading(msg: payload);
        return true;
      case 'hideLoading':
        SmartDialog.dismiss(status: SmartStatus.loading);
        return true;
      case 'toast':
        SmartDialog.showToast(payload);
        return true;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: payload));
        return true;
      default:
        return false;
    }
  }

  static List<dynamic> _bridgeArguments(Object? value) {
    if (value is List) return value;
    if (value is String) {
      final text = value.trim();
      if (text.startsWith('[') && text.endsWith(']')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is List) return decoded;
        } on FormatException {
          // A normal string payload can legitimately look like an array.
        }
      }
    }
    return value == null ? const [] : [value];
  }

  String _bridgeScript() {
    final handler = jsonEncode(_handlerName);
    const tripleDollar = r'$$$';
    return '''
(function() {
  $hikerWebBridgeCommonParserJs
  var internalVars = {};
  var resourceRegistry = {};
  var resourceOrder = [];
  var asyncResults = {};
  var currentPageUrl = location.href;
  function normalizeHeaders(headers) {
    var result = {};
    if (!headers || typeof headers !== 'object') return result;
    Object.keys(headers).forEach(function(name) {
      var value = headers[name];
      if (value == null) return;
      var key = String(name).replace(/[\\r\\n]/g, '').trim();
      var text = String(value).replace(/[\\x00-\\x1F\\x7F]/g, '').trim();
      if (key && text) result[key] = text;
    });
    return result;
  }
  function registerResource(record) {
    if (!record || !record.url) return;
    var url = String(record.url);
    var previous = resourceRegistry[url] || {};
    resourceRegistry[url] = {
      url: url,
      headers: Object.assign({}, previous.headers || {}, normalizeHeaders(record.headers)),
      method: String(record.method || previous.method || 'GET').toUpperCase(),
      pageUrl: String(record.pageUrl || previous.pageUrl || currentPageUrl || ''),
      detectedAt: Number(record.detectedAt || Date.now())
    };
    if (resourceOrder.indexOf(url) < 0) resourceOrder.push(url);
  }
  function findRecord(url) {
    var target = String(url || '').trim();
    if (!target) return null;
    if (resourceRegistry[target]) return resourceRegistry[target];
    var hash = target.indexOf('#');
    if (hash > 0 && resourceRegistry[target.slice(0, hash)]) {
      return resourceRegistry[target.slice(0, hash)];
    }
    return null;
  }
  function hasHeader(headers, name) {
    var target = String(name || '').toLowerCase();
    return Object.keys(headers || {}).some(function(key) {
      return key.toLowerCase() === target;
    });
  }
  function playbackHeaders(url, cookie) {
    var record = findRecord(url);
    var headers = {};
    Object.keys((record && record.headers) || {}).forEach(function(name) {
      var lower = name.toLowerCase();
      if (lower === 'accept' || lower === 'range' ||
          lower === 'upgrade-insecure-requests') return;
      headers[name] = record.headers[name];
    });
    if (cookie && !hasHeader(headers, 'cookie')) headers.Cookie = String(cookie);
    if (!hasHeader(headers, 'referer')) {
      var referer = (record && record.pageUrl) || currentPageUrl || '';
      if (referer) headers.Referer = referer;
    }
    return headers;
  }
  function headersPayload(headers) {
    var entries = Object.keys(headers || {}).map(function(name) {
      return name + '@' + String(headers[name]).replace(/;/g, '；；');
    });
    return entries.length ? '{' + entries.join('&&') + '}' : '{}';
  }
  window.__hikerRegisterResource = registerResource;
  window.__hikerSetPageUrl = function(url) {
    if (url) currentPageUrl = String(url);
  };
  function normalize(payload) {
    if (payload == null) return '';
    return typeof payload === 'string' ? payload : JSON.stringify(payload);
  }
  function call(action) {
    if (!window.flutter_inappwebview) return Promise.resolve(false);
    var args = Array.prototype.slice.call(arguments, 1);
    return window.flutter_inappwebview.callHandler($handler, action, normalize(args.length > 1 ? args : args[0]));
  }
  function synchronousRequest(url, options) {
    options = options || {};
    var xhr = new XMLHttpRequest();
    var method = String(options.method || 'GET').toUpperCase();
    xhr.open(method, String(url), false);
    try { xhr.withCredentials = true; } catch (_) {}
    var headers = options.headers || {};
    for (var name in headers) {
      try { xhr.setRequestHeader(name, String(headers[name])); } catch (_) {}
    }
    var body = options.body != null ? options.body : options.data;
    if (body != null && typeof body === 'object') {
      body = JSON.stringify(body);
      try { xhr.setRequestHeader('Content-Type', 'application/json'); } catch (_) {}
    }
    xhr.send(body == null ? null : String(body));
    if (options.withHeaders === true || options.withStatusCode === true) {
      var responseHeaders = {};
      xhr.getAllResponseHeaders().trim().split(/[\\r\\n]+/).forEach(function(line) {
        var index = line.indexOf(':');
        if (index > 0) responseHeaders[line.slice(0, index).trim()] = line.slice(index + 1).trim();
      });
      return JSON.stringify({
        body: xhr.responseText || '',
        headers: responseHeaders,
        url: xhr.responseURL || String(url),
        statusCode: xhr.status || 0
      });
    }
    return xhr.responseText || '';
  }
  var bridge = window.fba || {};
  bridge.playVideos = function(payload) { return call('playVideos', payload); };
  bridge.playVideo = function(url, title) {
    return call(
      'playVideo',
      JSON.stringify(title ? [{title: title, url: url}] : [{url: url}])
    );
  };
  bridge.startPlayVideo = bridge.playVideo;
  bridge.open = function(payload) { return call('open', payload); };
  bridge.newPage = function(title, url) {
    return call('newPage', {title: title || '', url: url || ''});
  };
  bridge.toDetailPage = function() { return call('toDetailPage', Array.prototype.slice.call(arguments)); };
  bridge.openUrl = function(url) { return call('openUrl', url); };
  bridge.setWebTitle = function(title) {
    document.title = String(title || '');
    return call('setWebTitle', title || '');
  };
  bridge.setWebUa = function(ua) { return call('setWebUa', ua || ''); };
  bridge.setAppBarColor = function(color, color2) { return call('setAppBarColor', color || '', color2 || ''); };
  bridge.showPic = function(url) { return call('showPic', url || ''); };
  bridge.importRule = function(rule) { return call('importRule', rule || ''); };
  bridge.copy = function(value) { return call('copy', value == null ? '' : String(value)); };
  bridge.blockCopy = function(value) { return String(value == null ? '' : value); };
  bridge.base64Encode = function(value) {
    try { return btoa(unescape(encodeURIComponent(String(value == null ? '' : value)))); }
    catch (_) { return ''; }
  };
  bridge.base64Decode = function(value) {
    try { return decodeURIComponent(escape(atob(String(value || '')))); }
    catch (_) { return ''; }
  };
  bridge.escapeJavaScriptString = function(value) {
    return String(value == null ? '' : value)
      .replace(/\\\\/g, '\\\\\\\\')
      .replace(/'/g, "\\\\'")
      .replace(/\\r/g, '\\\\r')
      .replace(/\\n/g, '\\\\n')
      .replace(/</g, '\\\\x3c');
  };
  bridge.md5 = function(value) { return call('md5', String(value == null ? '' : value)); };
  bridge.blockUrl = function(url, rules) {
    var value = String(url || '');
    var list = Array.isArray(rules) ? rules : String(rules || '').split(/\\n+/);
    function containsWildcard(candidate, rule) {
      var parts = String(rule || '').split('*');
      var offset = 0;
      for (var index = 0; index < parts.length; index++) {
        var part = parts[index];
        if (!part) continue;
        var found = candidate.indexOf(part, offset);
        if (found < 0) return false;
        if (index === 0 && candidate.indexOf(part) !== 0) return false;
        offset = found + part.length;
      }
      return true;
    }
    for (var i = 0; i < list.length; i++) {
      var rule = String(list[i] || '').trim();
      if (!rule || rule.indexOf('!!') === 0) continue;
      if (containsWildcard(value.toLowerCase(), rule.toLowerCase())) return true;
    }
    return false;
  };
  bridge.isVideoOrMusic = function(url) {
    var value = String(url || '').toLowerCase();
    var extensions = [
      '.m3u8', '.mp4', '.flv', '.mkv', '.webm', '.mov',
      '.mp3', '.m4a', '.aac', '.flac', '.wav', '.ogg', '.opus'
    ];
    for (var i = 0; i < extensions.length; i++) {
      var extension = extensions[i];
      var index = value.indexOf(extension);
      if (index < 0) continue;
      var tail = value.substring(index + extension.length);
      if (!tail || tail.charAt(0) === '?' || tail.charAt(0) === '#') {
        return true;
      }
    }
    return false;
  };
  bridge.fetch = synchronousRequest;
  bridge.request = synchronousRequest;
  bridge.request00 = synchronousRequest;
  function invokeAsyncCallback(callback, key, result) {
    if (typeof callback === 'function') {
      try { callback(key, result); } catch (e) { try { console.error(e); } catch (_) {} }
      return;
    }
    if (typeof callback === 'string' && callback.trim()) {
      try {
        var fn = window[callback] || eval(callback);
        if (typeof fn === 'function') fn(key, result);
      } catch (e) {
        try { console.error(e); } catch (_) {}
      }
    }
  }
  bridge.fetchAsync = function(url, options, key, callback) {
    var requestOptions = {};
    var requestUrl = String(url || '');
    try {
      requestUrl = new URL(requestUrl, currentPageUrl || location.href).toString();
    } catch (_) {}
    var resultKey = requestUrl;
    var callbackValue = null;
    if (arguments.length >= 4) {
      requestOptions = options || {};
      resultKey = String(key == null ? url || '' : key);
      callbackValue = callback;
    } else if (arguments.length === 3) {
      resultKey = String(options == null ? url || '' : options);
      callbackValue = key;
    } else {
      callbackValue = options;
    }
    return call('fetchAsync', [
      requestUrl,
      normalize(requestOptions),
      resultKey
    ]).then(function(result) {
      var text = result == null ? '' : String(result);
      asyncResults[resultKey] = text;
      invokeAsyncCallback(callbackValue, resultKey, text);
      return text;
    });
  };
  bridge.requestAsync = bridge.fetchAsync;
  bridge.putVar = function(key, value) {
    if (key != null) internalVars[String(key)] = normalize(value);
  };
  bridge.getVar = function(key) {
    return internalVars[String(key)] == null ? '' : internalVars[String(key)];
  };
  bridge.clearVar = function(key) { delete internalVars[String(key)]; };
  bridge.getItem = function(key, fallback) {
    var value = internalVars[String(key)];
    return value == null ? (fallback == null ? '' : fallback) : value;
  };
  bridge.setItem = function(key, value) {
    if (key != null) internalVars[String(key)] = normalize(value);
  };
  bridge.removeItem = function(key) { delete internalVars[String(key)]; };
  bridge.listItems = function() { return JSON.stringify(Object.keys(internalVars)); };
  bridge.saveFormInputItem = function(key, value) { bridge.setItem(key, value); };
  var cookieCache = {};
  bridge.getCookie = function(url) {
    var target = String(url || currentPageUrl || location.href);
    try {
      var current = document.cookie || '';
      if (current) cookieCache[target] = current;
    } catch (_) {}
    call('getCookie', target).then(function(value) {
      if (value != null && String(value).indexOf('error:') !== 0) {
        cookieCache[target] = String(value);
      }
    });
    return cookieCache[target] || '';
  };
  bridge.refreshPage = function() { return call('refreshPage'); };
  bridge.refreshX5Desc = function(value) { return call('refreshX5Desc', value || ''); };
  bridge.back = function() { return call('back'); };
  bridge.getInternalJs = function() {
    return "globalThis._getUrls=function(){try{return JSON.parse(fy_bridge_app.getUrls());}catch(e){return [];}};";
  };
  bridge.parseDomForHtml = function(html, rule) {
    try {
      return globalThis.__hikerCommonParseDomForHtml(html, rule);
    }
    catch (_) { return ''; }
  };
  bridge.parseDomForArray = function(html, rule) {
    try {
      return JSON.stringify(
        globalThis.__hikerCommonParseDomForArray(html, rule)
      );
    } catch (_) { return '[]'; }
  };
  bridge.saveImage = function(url, path) { return call('saveImage', url || '', path || ''); };
  bridge.writeFile = function(path, content) { return call('writeFile', path || '', content || ''); };
  bridge.downloadBlob = function() {
    return call('downloadBlob', Array.prototype.slice.call(arguments));
  };
  bridge.downloadBlobUpdate = function(key, value) {
    return call('downloadBlobUpdate', key || '', value || '');
  };
  bridge.parseLazyRule = function(code) {
    var source = String(code || '');
    var marker = source.indexOf('.js:');
    if (marker >= 0) source = source.slice(marker + 4);
    try { return String(new Function('input', source)(location.href)); }
    catch (e) { return 'toast://' + String(e); }
  };
  bridge.parseLazyRuleAsync = function(code, callback) {
    setTimeout(function() {
      var result = bridge.parseLazyRule(code);
      window.input = result;
      if (typeof callback === 'function') callback(result);
      else if (typeof callback === 'string') {
        try { eval(callback); } catch (_) {}
      }
    }, 0);
  };
  bridge.parsePaste = function(value) { return String(value || ''); };
  bridge.getHeaderUrl = function(url) {
    var target = String(url || currentPageUrl || location.href);
    if (!target) return target;
    var cookie = cookieCache[currentPageUrl] || '';
    return target + ';' + headersPayload(playbackHeaders(target, cookie));
  };
  bridge.getResourceUrl = function(url) { return String(url || currentPageUrl || location.href); };
  bridge.getRequestHeaders0 = function() {
    var headers = {};
    resourceOrder.forEach(function(url) {
      var record = resourceRegistry[url];
      if (record) headers[url] = Object.assign({}, record.headers || {});
    });
    return JSON.stringify(headers);
  };
  bridge.getRequestHeaders = bridge.getRequestHeaders0;
  bridge.getUa = function() { return navigator.userAgent || ''; };
  bridge.openThirdApp = function(value) { return call('openThirdApp', value || ''); };
  bridge.findMagnetsNotify = function(value) {
    return call('findMagnetsNotify', value || '');
  };
  bridge.getRemoteEngines = function() { return '[]'; };
  bridge.getSearchEngines = function() { return '[]'; };
  bridge.clearM3u8Ad = function(url) { return String(url || ''); };
  bridge.getUrls = function() {
    var urls = resourceOrder.slice();
    try {
      performance.getEntriesByType('resource').forEach(function(entry) { urls.push(entry.name); });
    } catch (_) {}
    document.querySelectorAll('a[href],img[src],script[src],video[src],source[src]').forEach(function(node) {
      ['href','src'].forEach(function(name) {
        var value = node.getAttribute(name);
        if (value) {
          try { value = new URL(value, location.href).href; } catch (_) {}
          urls.push(value);
        }
      });
    });
    return JSON.stringify(Array.from(new Set(urls)));
  };
  bridge.log = function() {
    var text = Array.prototype.slice.call(arguments).map(function(value) { return String(value); }).join(' ');
    try { console.log(text); } catch (_) {}
    return call('log', text);
  };
  bridge.showLoading = function(message) {
    return call('showLoading', message == null ? '' : String(message));
  };
  bridge.hideLoading = function() { return call('hideLoading'); };
  bridge.toast = function(message) {
    return call('toast', message == null ? '' : String(message));
  };
  bridge.isPc = function() { return !/Android|Mobile|iPhone/i.test(navigator.userAgent || ''); };
  bridge.getNetworkRecords = function() {
    return JSON.stringify(resourceOrder.map(function(url) {
      return resourceRegistry[url];
    }).filter(Boolean));
  };
  bridge.getResultByKey = function(key) {
    var result = asyncResults[String(key)];
    delete asyncResults[String(key)];
    return result == null ? '' : String(result);
  };
  bridge.finishParse = function() {};
  bridge.setImgUrls = function() {};
  bridge.setImgHref = function() {};
  bridge.searchBySelect = function() {};
  bridge.translate = function() {};
  bridge.translateBolan = function() {};
  bridge.allowSelect = function() {};
  bridge.saveAdBlockRule = function() {};
  bridge.setAdBlock = function() {};
  bridge.storeRefererPolicy = function() {};
  bridge.storeFaviconUrl = function() {};
  bridge.registerMenuCommand = function() {};
  bridge.unregisterMenuCommand = function() {};
  ${jsonEncode(hikerWebBridgeApiNames)}.forEach(function(name) {
    if (typeof bridge[name] !== 'function') {
      bridge[name] = function() {
        return call(name, Array.prototype.slice.call(arguments));
      };
    }
  });
  window.fba = bridge;
  window.fy_bridge_app = bridge;
  var hikerUrlGlobalName = ${jsonEncode(tripleDollar)};
  var hikerModuleCache = new Map();
  function hikerFunctionSource(fn) {
    var source = Function.prototype.toString.call(fn);
    return source;
  }
  function hikerStringify(value) {
    if (value === void 0) return 'undefined';
    if (value === null) return 'null';
    if (typeof value === 'function') return hikerFunctionSource(value);
    if (Array.isArray(value)) {
      return '[' + value.map(hikerStringify).join(',') + ']';
    }
    if (typeof value === 'object') {
      return '{' + Object.keys(value).map(function(key) {
        return JSON.stringify(key) + ':' + hikerStringify(value[key]);
      }).join(',') + '}';
    }
    return JSON.stringify(value);
  }
  function hikerToString(args) {
    if (!args.length) return hikerUrlGlobalName;
    if (typeof args[0] !== 'function') return '';
    var values = Array.prototype.slice.call(args, 1).map(hikerStringify);
    return '(' + hikerFunctionSource(args[0]) + ')(' + values.join(',') + ')';
  }
  function HikerUrl(param1, param2, param3) {
    this.param = param1 || '';
    this.param1 = param1 === '' ? '' : (param1 || 'hiker://empty');
    this.param2 = param2 || '';
    this.param3 = param3;
    this.isbase64 = false;
  }
  function hikerUrlFactory(param1, param2, param3) {
    return new HikerUrl(param1, param2, param3);
  }
  hikerUrlFactory.hiker = window;
  hikerUrlFactory.exports = {};
  hikerUrlFactory.fn = {
    constructor: HikerUrl,
    b64: function(quote) {
      this.base64quote = quote || '"';
      this.isbase64 = !this.isbase64;
      return this;
    },
    rule: function() {
      return this.param1 + '@rule=' +
        (this.param2 || 'js:' + hikerToString(arguments));
    },
    lazyRule: function() {
      return this.param1 + '@lazyRule=' + this.param2 +
        '.js:' + hikerToString(arguments);
    },
    input: function() {
      return 'input://' + JSON.stringify({
        value: this.param,
        hint: this.param2,
        js: hikerToString(arguments)
      });
    },
    confirm: function() {
      return 'confirm://' + this.param + '.js:' + hikerToString(arguments);
    },
    x5Lazy: function() {
      return 'x5Rule://' + this.param + '@' + hikerToString(arguments);
    },
    webLazy: function() {
      return 'webRule://' + this.param + '@' + hikerToString(arguments);
    },
    select: function() {
      return 'select://' + JSON.stringify({
        title: this.param3,
        options: Array.isArray(this.param) ? this.param : [],
        col: this.param2 || 1,
        js: hikerToString(arguments)
      });
    }
  };
  HikerUrl.prototype = hikerUrlFactory.prototype = hikerUrlFactory.fn;
  hikerUrlFactory.toString = function() {
    return hikerToString(arguments);
  };
  hikerUrlFactory.type = function(value) {
    if (value === null || value === void 0) return String(value);
    if (Array.isArray(value)) return 'array';
    return typeof value === 'object' || typeof value === 'function'
      ? 'object'
      : typeof value;
  };
  hikerUrlFactory.stringify = hikerStringify;
  hikerUrlFactory.log = function(value) {
    bridge.log.apply(bridge, arguments);
    return value;
  };
  hikerUrlFactory.require = function(path, headers) {
    path = String(path || '');
    if (!path) return {};
    if (hikerModuleCache.has(path)) return hikerModuleCache.get(path);
    var code = '';
    if (path.indexOf('hiker://page/') === 0) {
      var payload = bridge.request(path);
      try {
        var parsed = JSON.parse(payload || '{}');
        code = String(parsed.rule || '');
      } catch (_) {
        code = String(payload || '');
      }
    } else {
      code = String(bridge.request(path, headers) || '');
    }
    if (!code.trim()) return {};
    if (code.indexOf('js:') === 0) code = code.slice(3);
    var previous = hikerUrlFactory.exports;
    hikerUrlFactory.exports = {};
    try {
      new Function(code).call(window);
      var value = hikerUrlFactory.exports;
      hikerModuleCache.set(path, value);
      return value;
    } finally {
      hikerUrlFactory.exports = previous;
    }
  };
  window[hikerUrlGlobalName] = hikerUrlFactory;
})();
''';
  }

  static double _height(HikerItem item, BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (item.colType == 'video' && item.desc.trim().isEmpty) {
      return size.width * 9 / 16;
    }
    final parts = item.desc
        .split('&&')
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    for (final value in parts) {
      final screen = RegExp(r'^screen(?:-(\d+(?:\.\d+)?))?$').firstMatch(value);
      if (screen != null) {
        final reduction = double.tryParse(screen.group(1) ?? '') ?? 0;
        return (size.height - reduction).clamp(120.0, size.height).toDouble();
      }
      if (value == 'video') return size.width * 9 / 16;
      if (value == '100%' && parts.contains('float')) return size.height;
      if (value == 'top' && parts.contains('float')) return 0;
      final pixels = RegExp(
        r'^(\d+(?:\.\d+)?)px$',
      ).firstMatch(value)?.group(1);
      final number = double.tryParse(pixels ?? value);
      if (number != null && number >= 0) return number;
    }
    return 240;
  }

  static InAppWebViewInitialData? _initialData(String value) {
    if (!value.startsWith('data:')) return null;
    final comma = value.indexOf(',');
    if (comma < 0) return null;
    final metadata = value.substring(5, comma).toLowerCase();
    final payload = value.substring(comma + 1);
    if (metadata.contains(';base64')) {
      try {
        return InAppWebViewInitialData(
          data: utf8.decode(base64Decode(payload)),
          mimeType: 'text/html',
          encoding: 'utf-8',
        );
      } on FormatException {
        return null;
      }
    }
    return InAppWebViewInitialData(
      data: Uri.decodeComponent(payload),
      mimeType: 'text/html',
      encoding: 'utf-8',
    );
  }
}

class _TapSurface extends StatelessWidget {
  const _TapSurface({
    required this.onTap,
    required this.child,
    this.filled = false,
    this.fillColor,
    this.cornerRadius,
  });

  final VoidCallback onTap;
  final Widget child;
  final bool filled;
  final Color? fillColor;
  final double? cornerRadius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = cornerRadius ?? (filled ? 10 : 0);
    return Material(
      color:
          fillColor ??
          (filled
              ? colors.surfaceContainerHighest.withValues(alpha: 0.22)
              : Colors.transparent),
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _HikerImage extends StatelessWidget {
  const _HikerImage({
    required this.url,
    this.width,
    this.height,
    this.aspectRatio,
    this.fit = BoxFit.cover,
    this.showErrorIcon = true,
    this.fallbackReferer = '',
    this.cacheWidth,
  });

  final String url;
  final double? width;
  final double? height;
  final double? aspectRatio;
  final BoxFit fit;
  final bool showErrorIcon;
  final String fallbackReferer;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    Widget image;
    final builtin = _HikerBuiltinImage.resolve(url);
    if (builtin != null) {
      image = builtin.build(context);
    } else if (url.isEmpty || url == '*') {
      image = ColoredBox(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        child: showErrorIcon
            ? Center(
                child: Icon(
                  Icons.image_outlined,
                  size: 18,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
              )
            : null,
      );
    } else {
      final spec = HikerImageSpec.parse(
        url,
        fallbackReferer: fallbackReferer,
      );
      if (spec.url.startsWith('data:')) {
        final comma = spec.url.indexOf(',');
        final metadata = comma < 0
            ? ''
            : spec.url.substring(5, comma).toLowerCase();
        if (comma >= 0) {
          try {
            final bytes = metadata.contains(';base64')
                ? base64Decode(spec.url.substring(comma + 1))
                : utf8.encode(
                    Uri.decodeComponent(spec.url.substring(comma + 1)),
                  );
            image = Image.memory(
              bytes,
              width: width,
              height: height,
              fit: fit,
              errorBuilder: (_, _, _) => _imageError(context),
            );
          } on FormatException {
            image = _imageError(context);
          }
        } else {
          image = _imageError(context);
        }
      } else {
        final resolved = spec.url.startsWith('//')
            ? 'https:${spec.url}'
            : spec.url;
        image = Image.network(
          resolved,
          width: width,
          height: height,
          headers: spec.headers.isEmpty ? null : spec.headers,
          fit: fit,
          cacheWidth: cacheWidth,
          loadingBuilder: (context, child, progress) {
            return progress == null ? child : _imagePlaceholder(context);
          },
          errorBuilder: (_, _, _) => _imageError(context),
        );
      }
    }
    if (aspectRatio != null) {
      return AspectRatio(aspectRatio: aspectRatio!, child: image);
    }
    return image;
  }

  Widget _imageError(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(
        alpha: 0.55,
      ),
      child: showErrorIcon
          ? Center(
              child: Icon(
                Icons.image_outlined,
                size: 18,
                color: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            )
          : null,
    );
  }

  Widget _imagePlaceholder(BuildContext context) {
    return ColoredBox(
      key: const ValueKey('hiker-image-placeholder'),
      color: Theme.of(
        context,
      ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
    );
  }
}

class _HikerBuiltinImage {
  const _HikerBuiltinImage._(this.name);

  static const _svgIcons = <String, String>{
    'menu_back2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <path fill="#222222" d="M467.39,96.77L142.57,383.32a68.27,68.27 0,0 0,-23.11 51.2V887.47a68.27,68.27 0,0 0,68.27 68.27h648.53a68.27,68.27 0,0 0,68.27 -68.27V434.47a68.27,68.27 0,0 0,-23.02 -51.11L557.79,96.84a68.27,68.27 0,0 0,-90.4 -0.09zM187.73,434.52L512.55,147.93 836.27,434.47V887.47H187.73V434.52z"/>
  <path fill="#00b386" d="M546.13,597.33v221.87h-68.27V597.33a34.13,34.13 0,1 1,68.27 0z"/>
</svg>''',
    'menu_rules2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <path fill="#222222" d="M119.5,41.3l0,-0.2c-0.2,-2.3 -3.1,-9.7 -10.3,-27.3c-1.3,-3.2 -4.4,-5.3 -7.9,-5.3H26.9c-3.4,0 -6.5,2.1 -7.9,5.2L15,23.6c-4.6,11.2 -6.4,16.2 -6.4,17.8c0,7.1 3.1,13.7 8.2,18.3v51.3l0,0.4c0.2,4.5 4,8.1 8.5,8.1h77.5l0.4,0c4.5,-0.2 8.1,-4 8.1,-8.5V59.6C116.4,55 119.5,48.4 119.5,41.3zM17.3,41.1l0.2,-0.6c0.3,-0.9 0.8,-2.1 1.3,-3.6l1.2,-3.1c1.7,-4.2 4,-9.8 6.9,-16.8l0,0h74.3l2.9,7.1c1.9,4.7 3.4,8.5 4.5,11.4l0.7,1.9c0.2,0.6 0.4,1.1 0.6,1.6l0.6,1.6l0.3,0.9c-0.1,4.9 -2.4,9.4 -6.2,12.4c-0.1,0.1 -0.3,0.2 -0.4,0.3c-0.6,0.4 -1.1,0.8 -1.8,1.1c-2.1,1.2 -4.7,1.8 -7.7,1.8c-4.7,0 -9.2,-2.1 -12.2,-5.7c-1.5,-1.8 -4.2,-2 -6,-0.5c-0.2,0.2 -0.4,0.3 -0.5,0.5c-3,3.6 -7.4,5.7 -12.1,5.7c-4.7,0 -9.1,-2.1 -12.1,-5.7c-1.5,-1.8 -4.2,-2 -6,-0.5c-0.1,0.1 -0.2,0.2 -0.3,0.3l-0.2,0.3c-3,3.6 -7.5,5.7 -12.2,5.7c-2.9,0 -5.4,-0.6 -7.5,-1.7l-0.5,-0.3c-0.3,-0.2 -0.7,-0.4 -1,-0.6c-0.3,-0.3 -0.7,-0.6 -1.1,-0.8c-3.6,-2.9 -5.7,-7.2 -5.9,-11.8l0,-0.2L17.3,41.1zM25.3,110.9V64.6c2.4,0.8 5.1,1.2 7.9,1.2l0.8,0c5.2,-0.2 10.2,-2 14.3,-5.2l0.5,-0.4l0.4,0.4c4.3,3.3 9.5,5.1 15,5.2l0.7,0c5.2,-0.2 10.1,-2 14.2,-5.2l0.4,-0.3l0.5,0.4c4.3,3.3 9.6,5.2 15.1,5.1c2.8,0 5.4,-0.4 7.8,-1.2v46.4H25.3z"/>
  <path fill="#00b386" d="M68.3,81.1v21.3h-8.5V81.1c0,-2.4 1.9,-4.3 4.3,-4.3C66.4,76.8 68.3,78.7 68.3,81.1C68.3,81.1 68.3,81.1 68.3,81.1z"/>
</svg>''',
    'menu_backup2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <path fill="#515151" d="M476.72,112.5L121.63,279.83a68.27,68.27 0,0 0,1.69 124.28l355.09,155.65a68.27,68.27 0,0 0,54.82 0l355.09,-155.7a68.27,68.27 0,0 0,1.67 -124.28l-355.09,-167.25a68.27,68.27 0,0 0,-58.2 0zM150.73,341.57l355.09,-167.3 355.07,167.25 -355.09,155.7 -355.07,-155.65zM860.84,685.35a34.13,34.13 0,0 1,28.96 61.78l-2.41,1.13 -368.81,155.68a34.13,34.13 0,0 1,-23.67 1.08l-2.87,-1.08 -368.79,-155.65a34.13,34.13 0,0 1,24.06 -63.83l2.49,0.94 355.5,150.05 355.53,-150.1z"/>
  <path fill="#00b386" d="M853.33,512l-341.49,153.63L170.67,512.34v55.21c0,13.47 7.75,25.65 19.71,30.92l286.19,126.98a78.8,78.8 0,0 0,35.28 8.4c12.05,0 24.08,-2.8 35.29,-8.4l286.5,-127.25A33.74,33.74 0,0 0,853.33 567.28V512z"/>
</svg>''',
  };

  static const _photoAssets = <String, String>{
    'home_bg': 'assets/images/bg/01.webp',
    'card_bg': 'assets/images/bg/02.webp',
    'home_pic1': 'assets/images/bg/03.webp',
    'home_pic2': 'assets/images/bg/04.webp',
    'home_pic3': 'assets/images/bg/05.webp',
    'home_pic4': 'assets/images/bg/06.webp',
    'home_late': 'assets/images/bg/07.webp',
    'test_pic': 'assets/images/bg/08.webp',
  };

  static const _icons = <String, IconData>{
    'account': Icons.account_circle_outlined,
    'bookmark': Icons.bookmark_border_rounded,
    'bookmark2': Icons.bookmarks_outlined,
    'collection': Icons.favorite_border_rounded,
    'code': Icons.code_rounded,
    'down': Icons.keyboard_arrow_down_rounded,
    'down5': Icons.keyboard_arrow_down_rounded,
    'download': Icons.download_rounded,
    'edit': Icons.edit_outlined,
    'file': Icons.insert_drive_file_outlined,
    'fodler': Icons.folder_outlined,
    'folder': Icons.folder_outlined,
    'fire': Icons.local_fire_department_rounded,
    'history': Icons.history_rounded,
    'history2': Icons.history_rounded,
    'home': Icons.home_outlined,
    'home_home': Icons.home_outlined,
    'hot': Icons.local_fire_department_rounded,
    'left5': Icons.chevron_left_rounded,
    'left6': Icons.chevron_left_rounded,
    'music': Icons.music_note_rounded,
    'music3': Icons.music_note_rounded,
    'menu_back2': Icons.home_outlined,
    'menu_rules2': Icons.inventory_2_outlined,
    'menu_backup2': Icons.layers_outlined,
    'right5': Icons.chevron_right_rounded,
    'right6': Icons.chevron_right_rounded,
    'rule_type_all': Icons.apps_rounded,
    'rule_type_live': Icons.live_tv_rounded,
    'search': Icons.search_rounded,
    'search5': Icons.search_rounded,
    'search6': Icons.search_rounded,
    'setting': Icons.settings_outlined,
    'share': Icons.share_outlined,
    'share5': Icons.share_outlined,
    'top': Icons.keyboard_arrow_up_rounded,
    'up': Icons.keyboard_arrow_up_rounded,
    'video': Icons.play_circle_outline_rounded,
    'video2': Icons.play_circle_outline_rounded,
  };

  final String name;

  static _HikerBuiltinImage? resolve(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'hiker' ||
        (uri.host != 'images' && uri.host != 'image')) {
      return null;
    }
    final name = uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return name.isEmpty ? null : _HikerBuiltinImage._(name);
  }

  Widget build(BuildContext context) {
    final photo = _photoAssets[name];
    if (photo != null) {
      return Image.asset(
        photo,
        key: ValueKey('hiker-builtin-image-$name'),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _icon(context),
      );
    }
    final svg = _svgIcons[name];
    if (svg != null) {
      return SizedBox.square(
        key: ValueKey('hiker-builtin-image-$name'),
        dimension: 22,
        child: SvgPicture.string(svg, fit: BoxFit.contain),
      );
    }
    return _icon(context);
  }

  Widget _icon(BuildContext context) {
    final icon = _icons[name] ?? _iconByName(name);
    return SizedBox.square(
      key: ValueKey('hiker-builtin-image-$name'),
      dimension: 22,
      child: Center(
        child: Icon(
          icon,
          color: HikerStyleTokens.text,
          size: 22,
        ),
      ),
    );
  }

  static IconData _iconByName(String value) {
    final name = value.toLowerCase();
    if (name.contains('search')) return Icons.search_rounded;
    if (name.contains('right')) return Icons.chevron_right_rounded;
    if (name.contains('left')) return Icons.chevron_left_rounded;
    if (name.contains('down')) return Icons.keyboard_arrow_down_rounded;
    if (name.contains('up') || name.contains('top')) {
      return Icons.keyboard_arrow_up_rounded;
    }
    if (name.contains('setting')) return Icons.settings_outlined;
    if (name.contains('folder') || name.contains('fodler')) {
      return Icons.folder_outlined;
    }
    if (name.contains('backup')) return Icons.layers_outlined;
    if (name.contains('back')) return Icons.home_outlined;
    if (name.contains('rules') || name.contains('rule')) {
      return Icons.inventory_2_outlined;
    }
    if (name.contains('file')) return Icons.insert_drive_file_outlined;
    if (name.contains('music')) return Icons.music_note_rounded;
    if (name.contains('video') || name.contains('play')) {
      return Icons.play_circle_outline_rounded;
    }
    if (name.contains('download')) return Icons.download_rounded;
    if (name.contains('code')) return Icons.code_rounded;
    return Icons.widgets_outlined;
  }
}

class _ButtonGroup extends StatefulWidget {
  const _ButtonGroup({
    required this.items,
    required this.scroll,
    required this.onOpen,
    required this.onLongAction,
  });

  final List<HikerItem> items;
  final bool scroll;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;

  @override
  State<_ButtonGroup> createState() => _ButtonGroupState();
}

class _ButtonGroupState extends State<_ButtonGroup> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scroll) {
      return Padding(
        key: const ValueKey('hiker-scroll-group-padding'),
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var index = 0; index < widget.items.length; index++)
                      Padding(
                        key: ValueKey('hiker-scroll-button-spacing-$index'),
                        padding: EdgeInsets.only(
                          left: index == 0 ? 0 : 5,
                          right: index == widget.items.length - 1 ? 0 : 5,
                        ),
                        child: _button(context, widget.items[index]),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: HikerExpandButton(
                key: const ValueKey('hiker-button-expand'),
                onPressed: () => _showExpanded(context),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('hiker-button-group-padding'),
      padding: const EdgeInsets.all(10),
      child: Wrap(
        key: const ValueKey('hiker-button-wrap'),
        spacing: 9,
        runSpacing: 8,
        children: [
          for (final item in widget.items) _button(context, item),
        ],
      ),
    );
  }

  Widget _button(BuildContext context, HikerItem item) {
    final colors = Theme.of(context).colorScheme;
    final explicitColor = item.extra.textColor == 0
        ? null
        : Color(item.extra.textColor);
    final explicitBackground = _parseHikerColor(
      item.extra.backgroundColor,
    );
    final selected = item.selected;
    final foreground =
        explicitColor ??
        (selected ? HikerStyleTokens.selectedText : colors.onSurface);
    return GestureDetector(
      onLongPress: () {
        final custom = item.extra.longClick;
        if (custom.isNotEmpty) {
          widget.onLongAction(item, custom.first);
        }
      },
      child: OutlinedButton(
        onPressed: () => widget.onOpen(item),
        style: OutlinedButton.styleFrom(
          backgroundColor:
              explicitBackground ??
              (selected ? HikerStyleTokens.selectedFill : null) ??
              HikerStyleTokens.compactFill,
          foregroundColor: foreground,
          side: BorderSide.none,
          padding: widget.scroll
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: widget.scroll ? const Size(0, 30) : const Size(40, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: HikerStyledText(
          item.title,
          maxLines: 1,
          textAlign: item.extra.textAlign.toLowerCase() == 'left'
              ? TextAlign.left
              : TextAlign.center,
          style: TextStyle(
            color: foreground,
            fontWeight: selected ? FontWeight.w600 : null,
          ),
        ),
      ),
    );
  }

  Future<void> _showExpanded(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return showHikerChoiceGridDialog<HikerItem>(
      context: context,
      title: '请选择',
      entries: [
        for (final item in widget.items)
          HikerChoiceEntry(
            value: item,
            label: item.title,
            selected: item.selected,
            textColor: item.extra.textColor == 0
                ? null
                : Color(item.extra.textColor),
            builder: (context) => HikerStyledText(
              item.title,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: item.extra.textColor == 0
                    ? item.selected
                          ? colors.primary
                          : colors.onSurface
                    : Color(item.extra.textColor),
                fontWeight: item.selected ? FontWeight.w600 : null,
              ),
            ),
          ),
      ],
    ).then((item) {
      if (item != null) widget.onOpen(item);
    });
  }
}

Color? _parseHikerColor(String value) {
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  return parsed == null ? null : Color(parsed);
}

class _HikerInput extends StatefulWidget {
  const _HikerInput({
    required this.item,
    required this.revision,
    required this.forceSyncRevision,
    required this.onSubmit,
    this.onChange,
  });

  final HikerItem item;
  final int revision;
  final int forceSyncRevision;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String>? onChange;

  @override
  State<_HikerInput> createState() => _HikerInputState();
}

class _HikerInputState extends State<_HikerInput> {
  late final TextEditingController controller = TextEditingController(
    text: widget.item.extra.defaultValue.isNotEmpty
        ? widget.item.extra.defaultValue
        : widget.item.extra.lastText,
  );
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = controller.text.isNotEmpty;
  }

  @override
  void didUpdateWidget(covariant _HikerInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousValue = oldWidget.item.extra.defaultValue.isNotEmpty
        ? oldWidget.item.extra.defaultValue
        : oldWidget.item.extra.lastText;
    final nextValue = widget.item.extra.defaultValue.isNotEmpty
        ? widget.item.extra.defaultValue
        : widget.item.extra.lastText;
    final pageRefreshed = oldWidget.revision != widget.revision;
    final forceSync = oldWidget.forceSyncRevision != widget.forceSyncRevision;
    final shouldSync =
        forceSync ||
        (!_focusNode.hasFocus && (pageRefreshed || previousValue != nextValue));
    if (shouldSync && controller.text != nextValue) {
      controller.value = TextEditingValue(
        text: nextValue,
        selection: TextSelection.collapsed(offset: nextValue.length),
      );
      _hasText = nextValue.isNotEmpty;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extra = widget.item.extra;
    final colors = Theme.of(context).colorScheme;
    final textarea =
        extra.inputType.toLowerCase() == 'textarea' || extra.highlight;
    final lines = textarea
        ? (extra.height < 0
              ? 3
              : extra.height == 0
              ? 3
              : extra.height.clamp(2, 12).toInt())
        : 1;
    final explicitColor = extra.textColor == 0 ? null : Color(extra.textColor);
    final actionTitle = widget.item.title.isEmpty ? '确定' : widget.item.title;
    final searchGlyph = const {
      '🔍',
      '🔎',
      '搜索图标',
    }.contains(actionTitle.trim());
    final searchLike = searchGlyph || actionTitle.trim() == '搜索';
    const actionTextStyle = TextStyle(fontWeight: FontWeight.w600);
    final actionTextPainter = TextPainter(
      text: TextSpan(text: actionTitle, style: actionTextStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final actionWidth = searchGlyph
        ? 44.0
        : (actionTextPainter.width + 32).clamp(68.0, 160.0).toDouble();
    final inputHint = widget.item.desc.trim().isNotEmpty
        ? widget.item.desc.trim()
        : searchLike
        ? '搜索'
        : '请输入';
    final textField = TextField(
      controller: controller,
      focusNode: _focusNode,
      obscureText: extra.inputType.toLowerCase() == 'password',
      keyboardType:
          extra.inputType.toLowerCase() == 'number' ||
              extra.inputType.toLowerCase() == 'numeric'
          ? TextInputType.number
          : TextInputType.text,
      minLines: lines,
      maxLines: textarea && extra.height < 0 ? null : lines,
      style: TextStyle(fontSize: 16, color: explicitColor),
      onChanged: (value) {
        if (_hasText != value.isNotEmpty) {
          setState(() => _hasText = value.isNotEmpty);
        }
        widget.onChange?.call(value);
      },
      decoration: InputDecoration(
        hintText: inputHint,
        hintStyle: TextStyle(
          color: colors.onSurfaceVariant.withValues(alpha: 0.7),
        ),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 5,
          vertical: textarea ? 12 : 11,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        suffixIconConstraints: const BoxConstraints.tightFor(
          width: 32,
          height: 32,
        ),
        suffixIcon: _hasText
            ? IconButton(
                key: const ValueKey('hiker-input-clear'),
                padding: const EdgeInsets.all(8),
                tooltip: '清空',
                onPressed: () {
                  controller.clear();
                  setState(() => _hasText = false);
                  widget.onChange?.call('');
                },
                icon: Icon(
                  Icons.cancel,
                  size: 16,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              )
            : null,
      ),
      onSubmitted: extra.highlight ? null : widget.onSubmit,
    );
    final action = extra.titleVisible && !extra.highlight
        ? InkWell(
            onTap: () => widget.onSubmit(controller.text),
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: searchGlyph ? 10 : 8,
                ),
                child: searchGlyph
                    ? Icon(
                        Icons.search_rounded,
                        key: const ValueKey('hiker-input-search-icon'),
                        size: 22,
                        color: explicitColor ?? colors.primary,
                      )
                    : HikerStyledText(
                        actionTitle,
                        key: const ValueKey('hiker-input-action-text'),
                        maxLines: 1,
                        style: TextStyle(
                          color: explicitColor ?? colors.primary,
                          fontWeight: actionTextStyle.fontWeight,
                        ),
                      ),
              ),
            ),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Container(
        key: const ValueKey('hiker-input-shell'),
        constraints: textarea ? null : const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? colors.surfaceContainerHighest.withValues(alpha: 0.3)
              : Colors.white,
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? colors.outline
                : HikerStyleTokens.text,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          children: [
            Row(
              children: [
                Expanded(child: textField),
                if (action != null) SizedBox(width: actionWidth),
              ],
            ),
            if (action != null)
              Positioned(
                key: const ValueKey('hiker-input-action-region'),
                top: 0,
                right: 0,
                bottom: 0,
                width: actionWidth,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: textarea ? 12 : 14,
                      ),
                      child: Container(
                        key: const ValueKey('hiker-input-divider'),
                        width: 1,
                        color: colors.outlineVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    Expanded(child: action),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
