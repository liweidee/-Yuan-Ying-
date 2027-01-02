import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Directory, File;
import 'dart:ui' as ui;

import 'package:enough_convert/enough_convert.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as path;
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/modules/action/widgets/simple_html_text.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_builtin_image_catalog.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_dom_parser_js.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_bridge_host.dart';
import 'package:yuanying/modules/hiker/services/hiker_web_resource_registry.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_variables.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_col_type.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_staggered_layout.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_style_tokens.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';
import 'package:yuanying/utils/adaptive_webview_layout.dart';

part 'hiker_icon_items.dart';
part 'hiker_text_line_items.dart';
part 'hiker_shared_items.dart';
part 'hiker_form_items.dart';
part 'hiker_grid_item.dart';
part 'hiker_rich_text.dart';
part 'hiker_movie_items.dart';
part 'hiker_picture_items.dart';
part 'hiker_native_items.dart';
part 'hiker_web_items.dart';

abstract final class HikerColTypeRegistry {
  static List<String> get all => HikerColTypeTable.all;

  static bool contains(String value) => HikerColTypeTable.contains(value);

  static List<String> get exported => HikerColTypeTable.exported;

  static String normalize(HikerItem item) => HikerColTypeTable.normalize(item);

  static int span(String type, {required bool landscape}) =>
      HikerColTypeTable.span(type, landscape: landscape);

  static bool isPageFullBleed(String type) =>
      type == 'movie_1_vertical_pic_blur' ||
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

bool hikerUsesFullPageAutoWebView(List<HikerItem> items) {
  return hikerIsFullViewportEmbeddedWeb(items);
}

/// 单个 auto WebView 的最终高度必须取父布局给出的真实可用高度，并扣除
/// 主壳叠在 Hiker 内容之上的底部遮挡。固定底栏高度已包含系统安全区；
/// 二级页隐藏主底栏后，固定底栏为 0，此时只扣除系统底部安全区。超出的
/// 高度会被父级直接裁掉，网页自身滚动到底时末尾仍不可见。
@visibleForTesting
double hikerFullPageAutoWebViewHeight({
  required double availableHeight,
  required double bottomBarInset,
  double systemBottomInset = 0,
}) {
  final obstruction = bottomBarInset > 0
      ? bottomBarInset
      : systemBottomInset.clamp(0.0, double.infinity).toDouble();
  return (availableHeight - obstruction).clamp(0.0, double.infinity).toDouble();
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

class HikerListRenderer extends StatelessWidget {
  const HikerListRenderer({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onInput,
    this.onInputChange,
    required this.onLoadMore,
    required this.onLongAction,
    this.onEditRule,
    required this.onOpenUrl,
    this.onOpenWebsiteHome,
    required this.onWebPlayback,
    required this.onWebRule,
    this.onWebLazyRule,
    this.onWebUrlInterceptor,
    this.pageHorizontalInset = 0,
    this.immersiveTheme = false,
    this.pageViewportHeight,
    this.imagePageUrl = '',
    this.imageUserAgent = '',
    this.revision = 0,
    this.forceSyncRevision = 0,
    this.centerRuleLoadingInViewport = false,
  });

  final List<HikerItem> items;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final void Function(HikerItem item, String value)? onInputChange;
  final VoidCallback onLoadMore;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;
  final VoidCallback? onEditRule;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(HikerItem item)? onOpenWebsiteHome;
  final Future<void> Function(String payload) onWebPlayback;
  final Future<void> Function(String payload) onWebRule;
  final Future<String> Function(String code, String pageUrl)? onWebLazyRule;
  final Future<String?> Function(HikerItem item, String url)?
  onWebUrlInterceptor;
  final int pageHorizontalInset;
  final bool immersiveTheme;
  final double? pageViewportHeight;
  final String imagePageUrl;
  final String imageUserAgent;
  final int revision;
  final int forceSyncRevision;
  final bool centerRuleLoadingInViewport;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    return HikerImageContext(
      pageUrl: imagePageUrl,
      userAgent: imageUserAgent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final children = <HikerStaggeredEntry>[];
          // 单个 x5_webview_single(auto) 不走外层 CustomScrollView，而是由
          // WebView 自己滚动。它的高度必须等于当前页面的真实可见高度：
          // 旧逻辑沿用整屏高度，父布局会裁掉超出部分，导致网页内部即使
          // 滚到 maxScrollTop，末尾仍有一段落在裁剪区外而永远看不到。
          final fullPageAutoWebView = hikerUsesFullPageAutoWebView(items);
          final fullPageViewportHeight =
              fullPageAutoWebView && constraints.hasBoundedHeight
              ? hikerFullPageAutoWebViewHeight(
                  availableHeight: constraints.maxHeight,
                  bottomBarInset: MainBottomBarInsets.contentPadding(context),
                  systemBottomInset: MainBottomBarInsets.systemBottomOf(
                    context,
                  ),
                )
              : pageViewportHeight;
          Widget buildItem(
            HikerItem item,
            String type, {
            required int index,
            bool dense = false,
          }) {
            return _HikerGridItem(
              item: item,
              type: type,
              index: index,
              dense: dense,
              onOpen: onOpen,
              onInput: onInput,
              onInputChange: onInputChange,
              onLoadMore: onLoadMore,
              onLongAction: onLongAction,
              onEditRule: onEditRule,
              onOpenUrl: onOpenUrl,
              onOpenWebsiteHome: onOpenWebsiteHome,
              onWebPlayback: onWebPlayback,
              onWebRule: onWebRule,
              onWebLazyRule: onWebLazyRule,
              onWebUrlInterceptor: onWebUrlInterceptor,
              pageHorizontalInset: pageHorizontalInset,
              immersiveTheme: immersiveTheme,
              pageViewportHeight: fullPageViewportHeight,
              revision: revision,
              forceSyncRevision: forceSyncRevision,
              centerRuleLoadingInViewport: centerRuleLoadingInViewport,
            );
          }

          Widget present(
            HikerItem item,
            String type, {
            required int index,
            bool dense = false,
          }) {
            final child = buildItem(item, type, index: index, dense: dense);
            if (!item.extra.lineVisible || !_lineBoundaryTypes.contains(type)) {
              return child;
            }
            return _HikerLineBoundary(child: child);
          }

          double edgeInsetFor(HikerItem item, String type) {
            if (pageHorizontalInset <= 0) return 0;
            final fullBleed =
                HikerColTypeRegistry.isPageFullBleed(type) ||
                item.extra.nativeView?.kind == 'movieDetailHeader';
            if (fullBleed) return 0;
            return pageHorizontalInset.toDouble();
          }

          double gridLeftInset(int column, int columns, double inset) {
            return ((columns - column) / columns * inset).truncateToDouble();
          }

          double gridRightInset(int column, int columns, double inset) {
            final left = gridLeftInset(column, columns, inset);
            return (inset * (columns + 1) / columns - left).truncateToDouble();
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
            final fillsRow =
                item.raw['_hikerFillRow'] == true &&
                (type == 'icon_5' || type == 'icon_5_no_crop');
            if (fillsRow) {
              final groupStart = index;
              final group = <HikerItem>[item];
              while (index + 1 < items.length) {
                final next = items[index + 1];
                final nextType = HikerColTypeRegistry.normalize(next);
                if (next.raw['_hikerFillRow'] != true ||
                    (nextType != 'icon_5' && nextType != 'icon_5_no_crop')) {
                  break;
                }
                group.add(items[++index]);
              }
              children.add(
                HikerStaggeredEntry(
                  span: 60,
                  horizontalInset: 0,
                  edgeInset: edgeInsetFor(item, type),
                  child: Row(
                    key: const ValueKey('hiker-full-row-icon-group'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var offset = 0; offset < group.length; offset++)
                        Expanded(
                          child: withVerticalSpacing(
                            present(
                              group[offset],
                              HikerColTypeRegistry.normalize(group[offset]),
                              index: groupStart + offset,
                            ),
                            HikerColTypeRegistry.normalize(group[offset]),
                          ),
                        ),
                    ],
                  ),
                ),
              );
              continue;
            }
            if (type == 'icon_5' || type == 'icon_5_no_crop') {
              final groupStart = index;
              final group = <HikerItem>[item];
              while (index + 1 < items.length) {
                final next = items[index + 1];
                final nextType = HikerColTypeRegistry.normalize(next);
                if (next.raw['_hikerFillRow'] == true ||
                    (nextType != 'icon_5' && nextType != 'icon_5_no_crop')) {
                  break;
                }
                group.add(items[++index]);
              }
              // 883 的 `ICON_5` 固定为 5 列，由 60 单位 GridLayoutManager 按行
              // 顺序放置。不能用最短列填充，否则尾行只有一个按钮时会跑到
              // 中间列；海阔始终让它留在首列。
              const columns = 5;
              const horizontalInset = 10.0;
              final rows = <Widget>[];
              for (
                var rowStart = 0;
                rowStart < group.length;
                rowStart += columns
              ) {
                rows.add(
                  Row(
                    key: ValueKey('hiker-icon5-row-$rowStart'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(
                          child: rowStart + column < group.length
                              ? Padding(
                                  key: ValueKey(
                                    'hiker-icon5-cell-${groupStart + rowStart + column}',
                                  ),
                                  padding: EdgeInsets.only(
                                    left: gridLeftInset(
                                      column,
                                      columns,
                                      horizontalInset,
                                    ),
                                    right: gridRightInset(
                                      column,
                                      columns,
                                      horizontalInset,
                                    ),
                                  ),
                                  child: withVerticalSpacing(
                                    present(
                                      group[rowStart + column],
                                      HikerColTypeRegistry.normalize(
                                        group[rowStart + column],
                                      ),
                                      index: groupStart + rowStart + column,
                                    ),
                                    HikerColTypeRegistry.normalize(
                                      group[rowStart + column],
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                );
              }
              children.add(
                HikerStaggeredEntry(
                  span: 60,
                  horizontalInset: 0,
                  edgeInset: edgeInsetFor(item, type),
                  child: Column(
                    key: ValueKey('hiker-icon5-grid-$groupStart'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: rows,
                  ),
                ),
              );
              continue;
            }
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
              final adjacent = index + 1 < items.length
                  ? items[index + 1]
                  : null;
              if (adjacent != null &&
                  HikerColTypeRegistry.normalize(adjacent) == type) {
                final itemIndex = index;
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
                      first: present(item, type, index: itemIndex),
                      second: present(
                        adjacent,
                        type,
                        index: itemIndex + 1,
                      ),
                    ),
                  ),
                );
                continue;
              }
            }
            if (type == 'icon_small_3') {
              final groupStart = index;
              final group = <HikerItem>[item];
              while (index + 1 < items.length) {
                final next = items[index + 1];
                if (HikerColTypeRegistry.normalize(next) != type) break;
                group.add(items[++index]);
              }
              for (var offset = 0; offset < group.length; offset++) {
                final entry = group[offset];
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
                        index: groupStart + offset,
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
                child: withVerticalSpacing(
                  present(item, type, index: index),
                  type,
                ),
              ),
            );
          }
          return HikerStaggeredLayout(entries: children);
        },
      ),
    );
  }
}
