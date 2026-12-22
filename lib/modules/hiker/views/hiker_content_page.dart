import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_top_page_progress.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/views/music_player_view.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

@visibleForTesting
bool hikerShouldShowAudioBar({required String sourceKind}) {
  return sourceKind == 'hiker';
}

bool _hikerWallpaperActive() {
  try {
    return SettingPref.bgActive;
  } on Object {
    // Widget tests and early bootstrap may render before settings storage opens.
    return false;
  }
}

/// 计算页面内嵌 WebView 可使用的真实高度。
///
/// [layoutHeight] 是 HikerContentPage 在当前工作台/路由中实际拿到的约束，
/// 不再直接使用整屏高度。固定底栏存在时扣除底栏高度（已含系统安全区）；
/// 没有固定底栏时才仅扣除系统底部安全区。
@visibleForTesting
double hikerPageViewportHeight({
  required double layoutHeight,
  required double appBarHeight,
  required double mainBarInset,
  required double systemBottom,
}) {
  // 固定底栏的可滚动页面还会由 HikerPageInsets 追加 12dp 尾部间距；
  // WebView 自身高度要把这 12dp 一并预留，否则外层仍会多出十几像素
  // 只能靠嵌套滚动看到，而 iOS 平台视图会吞掉这最后一段拖动。
  final bottomObstruction = mainBarInset > 0
      ? mainBarInset + HikerPageInsets.contentSpacing
      : systemBottom;
  return (layoutHeight - appBarHeight - bottomObstruction)
      .clamp(0.0, double.infinity)
      .toDouble();
}

class HikerContentPage extends StatefulWidget {
  const HikerContentPage({
    super.key,
    this.rule,
    this.runtime,
    this.initialContentRecord,
    this.initialUrl = '',
    this.initialTitle = '',
    this.initialImportHandoffUrl = '',
    this.initialImportHandoffTitle = '云口令导入',
    this.embeddedInWorkspace = false,
    this.hideRootAppBar = false,
    this.onNavigateBack,
    this.onControllerCreated,
    this.onEditRule,
  });

  final HikerRule? rule;
  final HikerRuntimeService? runtime;
  final HikerContentRecord? initialContentRecord;
  final String initialUrl;
  final String initialTitle;
  final String initialImportHandoffUrl;
  final String initialImportHandoffTitle;
  final bool embeddedInWorkspace;
  final bool hideRootAppBar;
  final Future<void> Function()? onNavigateBack;
  final ValueChanged<HikerContentController>? onControllerCreated;
  final Future<void> Function()? onEditRule;

  @override
  State<HikerContentPage> createState() => _HikerContentPageState();
}

class _HikerContentPageState extends State<HikerContentPage> {
  late final HikerContentController controller;
  late final ScrollController _scrollController;
  late final Worker _pageWorker;
  late final String _tag;
  bool _nextPageScheduled = false;
  bool _immersiveToolbarScrolled = false;
  final GlobalKey _pageMenuAnchorKey = GlobalKey(
    debugLabel: 'hiker-page-menu-anchor',
  );
  final GlobalKey _gameCloseAnchorKey = GlobalKey(
    debugLabel: 'hiker-game-close-anchor',
  );

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    final rule =
        widget.rule ??
        (arguments is Map ? arguments['rule'] as HikerRule? : null);
    final runtime =
        widget.runtime ??
        (arguments is Map
            ? arguments['runtime'] as HikerRuntimeService?
            : null);
    final activityStore = Get.isRegistered<HikerContentActivityStore>()
        ? Get.find<HikerContentActivityStore>()
        : null;
    final initialContentRecord =
        widget.initialContentRecord ??
        (arguments is Map
            ? arguments['contentRecord'] as HikerContentRecord?
            : null);
    if (rule == null) {
      throw StateError('HikerContentPage 缺少小程序规则');
    }
    _tag = 'hiker_content_${rule.title}_${identityHashCode(this)}';
    controller = Get.put(
      HikerContentController(
        rule,
        Get.find<HikerRuleStore>(),
        runtime: runtime,
        activityStore: activityStore,
        initialContentRecord: initialContentRecord,
        initialImportHandoffUrl: widget.initialImportHandoffUrl,
        initialImportHandoffTitle: widget.initialImportHandoffTitle,
        isUiVisible: widget.embeddedInWorkspace
            ? () {
                if (!Get.isRegistered<HikerWorkspaceController>()) return true;
                return Get.find<HikerWorkspaceController>().activeRuleTitle ==
                    rule.title;
              }
            : null,
      ),
      tag: _tag,
    );
    widget.onControllerCreated?.call(controller);
    if (widget.initialUrl.trim().isNotEmpty) {
      unawaited(
        controller.openUrl(
          widget.initialUrl,
          itemTitle: widget.initialTitle,
        ),
      );
    }
    _scrollController = ScrollController();
    _pageWorker = ever(controller.pageRevision, (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
        if (mounted && _immersiveToolbarScrolled) {
          setState(() => _immersiveToolbarScrolled = false);
        }
      });
    });
    final openSearch = arguments is Map && arguments['openSearch'] == true;
    final initialSearch = arguments is Map
        ? arguments['initialSearch']?.toString().trim() ?? ''
        : '';
    if (openSearch || initialSearch.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (initialSearch.isNotEmpty) {
          controller.search(initialSearch);
        } else {
          _showSearch(controller.rule);
        }
      });
    }
  }

  @override
  void dispose() {
    _pageWorker.dispose();
    _scrollController.dispose();
    Get.delete<HikerContentController>(tag: _tag, force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wallpaperActive = _hikerWallpaperActive();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final transparentSystemChrome =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemStatusBarContrastEnforced: false,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            );
    // 主壳放行后，普通详情页的 AppBar 也会覆盖到 iOS 状态栏区域。
    // 壁纸模式下 AppBar 背景为透明，Flutter 会误判成深色背景并把图标
    // 变白；这里沿用主壳的明暗规则，保证普通详情页状态栏表现不变。
    final standardAppBarSystemChrome =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent);
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final layoutHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return Obx(() {
          final flags =
              controller.pageFlags.value ??
              HikerUrlFlags.parse(controller.currentUrl);
          final secondaryPage = controller.isSecondaryPage;
          final overlayToolbar = secondaryPage && flags.usesOverlayToolbar;
          final fullBleed = secondaryPage && flags.usesFullBleed;
          final gameClose = flags.usesGameCloseButton;
          final hideAppBar =
              overlayToolbar ||
              fullBleed ||
              (widget.hideRootAppBar && !secondaryPage);
          final detailLeading =
              widget.embeddedInWorkspace && secondaryPage && !gameClose
              ? IconButton(
                  tooltip: '返回',
                  onPressed: _handleEmbeddedBack,
                  icon: const Icon(Icons.arrow_back),
                )
              : null;
          final transparentChrome =
              secondaryPage && (overlayToolbar || fullBleed);
          final scaffold = Scaffold(
            // 壁纸模式与 Web 顶部保持一致：页面不画整块不透明 surface，让
            // AppBackgroundLayer 从状态栏一直连续到内容区。
            backgroundColor: wallpaperActive
                ? Colors.transparent
                : colors.surface,
            extendBodyBehindAppBar: overlayToolbar,
            bottomNavigationBar: const _HikerInlineAudioBar(),
            appBar: hideAppBar
                ? overlayToolbar
                      ? AppBar(
                          leading: detailLeading,
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          scrolledUnderElevation: 0,
                          surfaceTintColor: Colors.transparent,
                          flexibleSpace: _ImmersiveToolbarBackground(
                            visible: _immersiveToolbarScrolled,
                            wallpaperActive: wallpaperActive,
                          ),
                          title: Obx(() => Text(controller.displayTitle)),
                          actions: _detailActions(
                            embedded: widget.embeddedInWorkspace,
                          ),
                        )
                      : null
                : AppBar(
                    leading: detailLeading,
                    title: Obx(() => Text(controller.displayTitle)),
                    systemOverlayStyle: standardAppBarSystemChrome,
                    actions: secondaryPage
                        ? _detailActions(embedded: widget.embeddedInWorkspace)
                        : _pageActions(),
                  ),
            body: Stack(
              fit: StackFit.expand,
              children: [
                Obx(() {
                  final showHostProgress =
                      controller.showTopPageProgress.value &&
                      controller.loading.value &&
                      !controller.ruleLoading.value &&
                      !controller.hasProgressivePreview;
                  if ((controller.loading.value ||
                          controller.ruleLoading.value) &&
                      controller.items.isEmpty &&
                      !showHostProgress) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  if (controller.error.value.isNotEmpty &&
                      controller.items.isEmpty) {
                    return _HikerError(
                      message: controller.error.value,
                      warnings: controller.warnings,
                      onRetry: _refreshContent,
                    );
                  }
                  final centerRuleLoadingInViewport =
                      hikerHasOnlyRuleLoadingPlaceholders(controller.items);
                  // 嵌入工作台的普通详情页在改造前拿不到状态栏高度，Web
                  // 视口只扣除了工具栏高度。主壳放行后需继续按原口径计算，
                  // 避免 #auto# / #screen# / #100%# 嵌入网页高度发生变化。
                  final preserveEmbeddedStandardViewport =
                      widget.embeddedInWorkspace &&
                      secondaryPage &&
                      !overlayToolbar &&
                      !fullBleed;
                  final appBarHeightForViewport = hideAppBar
                      ? 0.0
                      : preserveEmbeddedStandardViewport
                      ? kToolbarHeight
                      : MediaQuery.paddingOf(context).top + kToolbarHeight;
                  final pageViewportHeight = hikerPageViewportHeight(
                    layoutHeight: layoutHeight,
                    appBarHeight: appBarHeightForViewport,
                    mainBarInset: widget.embeddedInWorkspace
                        ? MainBottomBarInsets.of(context)
                        : 0,
                    systemBottom: MediaQuery.viewPaddingOf(context).bottom,
                  );
                  final fullPageAutoWebView = hikerUsesFullPageAutoWebView(
                    controller.items,
                  );
                  final currentUri = Uri.tryParse(controller.currentUrl);
                  final ruleUri = Uri.tryParse(controller.rule.url);
                  final imagePageUrl =
                      currentUri != null &&
                          (currentUri.scheme == 'http' ||
                              currentUri.scheme == 'https')
                      ? controller.currentUrl
                      : ruleUri != null &&
                            (ruleUri.scheme == 'http' ||
                                ruleUri.scheme == 'https')
                      ? controller.rule.url
                      : '';
                  Widget buildListRenderer() {
                    return HikerListRenderer(
                      items: controller.items,
                      onOpen: controller.openItem,
                      onInput: controller.executeInput,
                      onInputChange: controller.executeInputChange,
                      onLoadMore: controller.loadNextPage,
                      onLongAction: controller.executeLongAction,
                      onEditRule: _editRule,
                      onOpenUrl: (url) => controller.openUrl(url),
                      onOpenWebsiteHome: (item) =>
                          controller.openWebsiteHome(itemUrl: item.url),
                      onWebPlayback: (payload) =>
                          controller.openWebPlayback(payload),
                      onWebRule: (payload) => controller.openWebRule(payload),
                      onWebUrlInterceptor: controller.evaluateWebUrlInterceptor,
                      pageHorizontalInset: 0,
                      immersiveTheme:
                          secondaryPage && (overlayToolbar || fullBleed),
                      pageViewportHeight: pageViewportHeight,
                      imagePageUrl: imagePageUrl,
                      imageUserAgent: HikerScriptBuilder.mobileUa,
                      revision: controller.pageRevision.value,
                      forceSyncRevision: controller.inputCommitRevision.value,
                      centerRuleLoadingInViewport: centerRuleLoadingInViewport,
                    );
                  }

                  if (fullPageAutoWebView) {
                    return buildListRenderer();
                  }
                  final scrollView = NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.axis == Axis.vertical) {
                        _setImmersiveToolbarScrolled(
                          notification.metrics.pixels > 0,
                        );
                        if (notification.metrics.extentAfter < 320) {
                          _scheduleNextPage();
                        }
                      }
                      return false;
                    },
                    child: CustomScrollView(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        if (controller.history.isEmpty)
                          SliverToBoxAdapter(
                            child: _HeaderFilters(controller: controller),
                          ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
                          sliver: SliverToBoxAdapter(
                            child: controller.items.isEmpty
                                ? controller.loading.value
                                      ? const SizedBox.shrink()
                                      : Padding(
                                          padding: const EdgeInsets.only(
                                            top: 80,
                                          ),
                                          child: Center(
                                            child: Text(
                                              '这个页面没有返回内容',
                                              style: TextStyle(
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        )
                                : buildListRenderer(),
                          ),
                        ),
                        if (controller.loadingNext.value)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                              child: Center(
                                child: SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (controller.noMore.value)
                          SliverToBoxAdapter(
                            child: Padding(
                              key: const ValueKey('hiker-no-more'),
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                              child: Center(
                                child: Text(
                                  '没有更多了',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            key: const ValueKey('hiker-content-bottom-inset'),
                            height: HikerPageInsets.scrollBottom(context),
                          ),
                        ),
                      ],
                    ),
                  );
                  final pageContent = flags.noRefresh
                      ? scrollView
                      : RefreshIndicator(
                          onRefresh: _refreshContent,
                          child: scrollView,
                        );
                  if (!controller.ruleLoading.value ||
                      controller.hasProgressivePreview ||
                      controller.items.isEmpty) {
                    return pageContent;
                  }
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      pageContent,
                      _HikerLocalLoadingOverlay(
                        message: controller.ruleLoadingMessage.value,
                      ),
                    ],
                  );
                }),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: Obx(() {
                    final visible =
                        controller.showTopPageProgress.value &&
                        controller.loading.value &&
                        !controller.ruleLoading.value &&
                        !controller.hasProgressivePreview;
                    if (!visible) {
                      return const SizedBox.shrink(
                        key: ValueKey('hiker-top-page-progress-hidden'),
                      );
                    }
                    return const HikerTopPageProgress();
                  }),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Obx(() {
                      if (!hikerHasOnlyRuleLoadingPlaceholders(
                        controller.items,
                      )) {
                        return const SizedBox.shrink(
                          key: ValueKey('hiker-rule-loading-viewport-hidden'),
                        );
                      }
                      return const HikerRuleLoadingIndicator(
                        key: ValueKey('hiker-rule-loading-viewport'),
                        fillAvailableArea: true,
                      );
                    }),
                  ),
                ),
              ],
            ),
          );
          final contentStack = Stack(
            fit: StackFit.expand,
            children: [
              if (transparentChrome)
                AnnotatedRegion<SystemUiOverlayStyle>(
                  value: transparentSystemChrome,
                  child: scaffold,
                )
              else
                scaffold,
              Obx(() {
                if (!controller.loadingOverlayEnabled.value ||
                    !controller.loading.value ||
                    controller.items.isEmpty) {
                  return const SizedBox.shrink();
                }
                return _HikerLoadingOverlay(
                  message: controller.loadingMessage.value,
                );
              }),
              if (gameClose)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 15,
                  right: 15,
                  child: KeyedSubtree(
                    key: _gameCloseAnchorKey,
                    child: Semantics(
                      button: true,
                      label: '退出页面',
                      child: Material(
                        key: const ValueKey('hiker-game-close'),
                        color: const Color(0x80FFFFFF),
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              _showPageMenu(anchorKey: _gameCloseAnchorKey),
                          child: const SizedBox.square(
                            dimension: 24,
                            child: Icon(
                              Icons.adjust_rounded,
                              size: 18,
                              color: Color(0xFF4A4A4A),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
          // 本次刘海适配只覆盖纯 immersiveTheme 的滚动毛玻璃模式，以及带
          // 右上角退出按钮的 gameTheme 全出血模式。fullTheme/readTheme/
          // autoReader 虽沿用同一套无顶栏布局，但不是本次目标；主壳统一
          // 放行后，这里为它们保留改造前的状态栏占位坐标，避免扩大影响面。
          final preserveLegacyFullBleedStrip =
              widget.embeddedInWorkspace &&
              secondaryPage &&
              fullBleed &&
              !gameClose;
          if (!preserveLegacyFullBleedStrip) return contentStack;
          return Padding(
            key: const ValueKey('hiker-legacy-fullbleed-status-inset'),
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: contentStack,
            ),
          );
        });
      },
    );
    if (widget.embeddedInWorkspace) {
      return HikerInteractionTheme(child: content);
    }
    return HikerInteractionTheme(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (controller.loading.value && controller.items.isNotEmpty) return;
          if (controller.history.isNotEmpty) {
            await controller.goBack();
            return;
          }
          final navigator = Navigator.of(context);
          await controller.closePage();
          if (mounted) navigator.pop();
        },
        child: content,
      ),
    );
  }

  List<Widget> _pageActions() {
    return [
      IconButton(
        tooltip: '搜索',
        onPressed: () => _showSearch(controller.rule),
        icon: const Icon(Icons.search),
      ),
      IconButton(
        tooltip: '刷新',
        onPressed: controller.refreshPage,
        icon: const Icon(Icons.refresh),
      ),
      const SizedBox(width: 6),
    ];
  }

  List<Widget> _detailActions({required bool embedded}) {
    if (!embedded) {
      return [
        IconButton(
          tooltip: '搜索',
          onPressed: () => _showSearch(controller.rule),
          icon: const Icon(Icons.search),
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: controller.refreshPage,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: '页面菜单',
          onPressed: _showPageMenu,
          icon: const Icon(Icons.more_vert),
        ),
        const SizedBox(width: 6),
      ];
    }
    return [
      Obx(() {
        final collected = controller.isCurrentContentCollected.value;
        return IconButton(
          tooltip: collected ? '取消收藏' : '收藏',
          onPressed: _toggleCurrentCollection,
          icon: Icon(
            collected ? Icons.favorite : Icons.favorite_border,
            color: collected ? Theme.of(context).colorScheme.primary : null,
          ),
        );
      }),
      IconButton(
        key: _pageMenuAnchorKey,
        tooltip: '页面菜单',
        onPressed: () => _showPageMenu(anchorKey: _pageMenuAnchorKey),
        icon: const Icon(Icons.more_vert),
      ),
      const SizedBox(width: 6),
    ];
  }

  Future<void> _handleEmbeddedBack() async {
    final callback = widget.onNavigateBack;
    if (callback != null) {
      await callback();
      return;
    }
    if (controller.history.isNotEmpty) {
      await controller.goBack();
    }
  }

  Future<void> _toggleCurrentCollection() async {
    if (!controller.hasCurrentContent.value ||
        controller.currentContentRecord == null) {
      showHikerToast('当前页面没有可收藏的详情内容');
      return;
    }
    final next = await controller.toggleCurrentCollection();
    showHikerToast(next ? '已收藏当前内容' : '已取消收藏');
  }

  void _setImmersiveToolbarScrolled(bool scrolled) {
    if (!mounted || _immersiveToolbarScrolled == scrolled) return;
    setState(() => _immersiveToolbarScrolled = scrolled);
  }

  Future<void> _exitPage() async {
    if (widget.embeddedInWorkspace) {
      final callback = widget.onNavigateBack;
      if (callback != null) {
        await callback();
      } else if (controller.history.isNotEmpty) {
        await controller.goBack();
      }
      return;
    }
    final navigator = Navigator.of(context);
    await controller.closePage();
    if (mounted) navigator.pop();
  }

  Future<void> _showSearch(HikerRule rule) async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => _HikerSearchDialog(
        title: rule.displayTitle,
        enabled: rule.searchFind.trim().isNotEmpty,
      ),
    );
    if (value == null || value.trim().isEmpty) return;
    await controller.search(value);
  }

  Future<void> _showPageMenu({GlobalKey? anchorKey}) async {
    final canCollect = controller.hasCurrentContent.value;
    final collected = controller.isCurrentContentCollected.value;
    final colors = Theme.of(context).colorScheme;
    final overlayBox = Overlay.of(context).context.findRenderObject();
    final anchorBox = anchorKey?.currentContext?.findRenderObject();
    final fallbackTop = MediaQuery.paddingOf(context).top + 8;
    final anchorRect =
        overlayBox is RenderBox &&
            anchorBox is RenderBox &&
            overlayBox.hasSize &&
            anchorBox.hasSize
        ? anchorBox.localToGlobal(Offset.zero, ancestor: overlayBox) &
              anchorBox.size
        : Rect.fromLTWH(
            (overlayBox is RenderBox ? overlayBox.size.width : 360) - 56,
            fallbackTop,
            48,
            48,
          );
    final position = overlayBox is RenderBox && overlayBox.hasSize
        ? RelativeRect.fromRect(
            Rect.fromLTRB(
              anchorRect.left,
              anchorRect.bottom + 4,
              (anchorRect.right - 8)
                  .clamp(anchorRect.left, anchorRect.right)
                  .toDouble(),
              anchorRect.bottom + 4,
            ),
            Offset.zero & overlayBox.size,
          )
        : const RelativeRect.fromLTRB(300, 64, 8, 0);
    final action = await showMenu<String>(
      context: context,
      position: position,
      color: colors.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: Style.lgRadius,
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      constraints: const BoxConstraints(minWidth: 176),
      items: <PopupMenuEntry<String>>[
        _pageMenuItem(
          value: 'refresh',
          icon: Icons.refresh_rounded,
          label: '刷新页面',
        ),
        _pageMenuItem(
          value: 'copy',
          icon: Icons.copy_outlined,
          label: '复制页面链接',
        ),
        _pageMenuItem(
          value: 'edit_rule',
          icon: Icons.edit_note_rounded,
          label: '编辑小程序',
        ),
        if (canCollect)
          _pageMenuItem(
            value: 'collect',
            icon: collected ? Icons.favorite : Icons.favorite_border,
            label: collected ? '取消收藏当前内容' : '收藏当前内容',
            color: collected ? colors.primary : null,
          ),
        _pageMenuItem(
          value: 'exit',
          icon: Icons.exit_to_app_rounded,
          label: '退出页面',
        ),
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'refresh':
        await _refreshContent();
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: controller.copyablePageUrl),
        );
        showHikerToast('页面链接已复制');
      case 'edit_rule':
        await _editRule();
      case 'collect':
        await _toggleCurrentCollection();
      case 'exit':
        await _exitPage();
    }
  }

  Future<void> _editRule() async {
    final callback = widget.onEditRule;
    if (callback != null) {
      await callback();
      return;
    }
    final saved = await Get.toNamed<Object?>(
      AppPages.hikerRuleEdit,
      arguments: {'rule': controller.rule},
    );
    if (!mounted || saved is! HikerRule) return;
    await controller.refreshPage();
  }

  PopupMenuItem<String> _pageMenuItem({
    required String value,
    required IconData icon,
    required String label,
    Color? color,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 46,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color),
            ),
          ),
        ],
      ),
    );
  }

  void _scheduleNextPage() {
    if (_nextPageScheduled ||
        controller.loading.value ||
        controller.loadingNext.value ||
        !controller.hasNextPage.value) {
      return;
    }
    _nextPageScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nextPageScheduled = false;
      if (mounted) {
        controller.loadNextPage();
      }
    });
  }

  Future<void> _refreshContent() {
    HikerImageRequestCache.clearRecentFailures();
    // 下拉刷新和页面菜单刷新属于首屏级主动刷新，海阔会消费规则通过
    // setPreResult 提交的临时内容；普通分类 lazyRule 内调用 refreshPage
    // 则仍保持默认值 false，只显示顶部宿主进度条。
    return controller.refreshPage(showRulePreview: true);
  }
}

class _HikerInlineAudioBar extends StatelessWidget {
  const _HikerInlineAudioBar();

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<MusicPlayerController>()) {
      return const SizedBox.shrink();
    }
    final controller = Get.find<MusicPlayerController>();
    return Obx(() {
      if (!hikerShouldShowAudioBar(
        sourceKind: controller.currentSourceKind.value,
      )) {
        return const SizedBox.shrink();
      }
      return MusicPlayerView(
        cancelMargin: true,
        onClose: () async {
          await controller.dismissPlayback();
        },
      );
    });
  }
}

class _HikerLoadingOverlay extends StatelessWidget {
  const _HikerLoadingOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      key: const ValueKey('hiker-navigation-loading'),
      children: [
        const ModalBarrier(
          dismissible: false,
          color: Color(0x66000000),
        ),
        Center(
          child: Material(
            color: colors.surface,
            elevation: 12,
            borderRadius: Style.lgRadius,
            child: SizedBox(
              width: 156,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox.square(
                      dimension: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: 14,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HikerLocalLoadingOverlay extends StatelessWidget {
  const _HikerLocalLoadingOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AbsorbPointer(
      key: const ValueKey('hiker-page-local-loading'),
      child: ColoredBox(
        color: colors.surface.withValues(alpha: 0.72),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 26,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              if (message.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  message,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HikerSearchDialog extends StatefulWidget {
  const _HikerSearchDialog({required this.title, required this.enabled});

  final String title;
  final bool enabled;

  @override
  State<_HikerSearchDialog> createState() => _HikerSearchDialogState();
}

class _HikerSearchDialogState extends State<_HikerSearchDialog> {
  final TextEditingController _editor = TextEditingController();

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: Text('搜索 ${widget.title}'),
      content: ClearableTextField(
        controller: _editor,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.enabled ? '输入关键词' : '当前小程序未配置搜索',
        ),
        onSubmitted: widget.enabled
            ? (value) => Navigator.pop(context, value)
            : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: widget.enabled
              ? () => Navigator.pop(context, _editor.text)
              : null,
          child: const Text('搜索'),
        ),
      ],
    );
  }
}

class _ImmersiveToolbarBackground extends StatelessWidget {
  const _ImmersiveToolbarBackground({
    required this.visible,
    required this.wallpaperActive,
  });

  final bool visible;
  final bool wallpaperActive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = wallpaperActive
        ? colors.surface.withValues(alpha: dark ? 0.75 : 0.65)
        : colors.surface.withValues(alpha: dark ? 0.88 : 0.90);
    return SizedBox.expand(
      key: const ValueKey('hiker-immersive-toolbar-blur'),
      child: visible
          ? ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: wallpaperActive ? 15 : 12,
                  sigmaY: wallpaperActive ? 15 : 12,
                ),
                child: DecoratedBox(
                  key: const ValueKey('hiker-immersive-toolbar-tint'),
                  decoration: BoxDecoration(
                    color: tint,
                    border: Border(
                      bottom: BorderSide(
                        color: colors.outline.withValues(alpha: 0.08),
                        width: 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _HeaderFilters extends StatelessWidget {
  const _HeaderFilters({required this.controller});

  final HikerContentController controller;

  @override
  Widget build(BuildContext context) {
    final rule = controller.rule;
    final rows = <Widget>[];
    void addRow(
      String label,
      String names,
      String urls,
      String selected,
      void Function(String name, String url) onSelect,
    ) {
      final items = _splitValues(names);
      if (items.isEmpty) return;
      final targets = _splitValues(urls);
      rows.add(
        _FilterRow(
          label: label,
          values: [
            for (var index = 0; index < items.length; index++)
              (
                name: items[index],
                url: index < targets.length ? targets[index] : items[index],
              ),
          ],
          selected: selected,
          onSelect: onSelect,
        ),
      );
    }

    addRow(
      '分类',
      rule.className,
      rule.classUrl,
      controller.className,
      controller.selectClass,
    );
    addRow(
      '地区',
      rule.areaName,
      rule.areaUrl,
      controller.areaName,
      controller.selectArea,
    );
    addRow(
      '年份',
      rule.yearName,
      rule.yearUrl,
      controller.yearName,
      controller.selectYear,
    );
    addRow(
      '排序',
      rule.sortName,
      rule.sortUrl,
      controller.sortName,
      controller.selectSort,
    );
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  static List<String> _splitValues(String value) {
    return value
        .replaceAll('&amp;', '&')
        .split('&')
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.onSelect,
  });

  final String label;
  final List<({String name, String url})> values;
  final String selected;
  final void Function(String name, String url) onSelect;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 0, 5, 9),
        child: SizedBox(
          height: 30,
          child: Row(
            children: [
              Expanded(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.zero,
                  itemCount: values.length,
                  itemBuilder: (context, index) {
                    final item = values[index];
                    return Padding(
                      padding: EdgeInsets.only(
                        left: 5,
                        right: index == values.length - 1 ? 5 : 0,
                      ),
                      child: _FilterChip(
                        title: item.name,
                        selected: selected == item.name,
                        onTap: () => onSelect(item.name, item.url),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 3),
                child: HikerExpandButton(
                  onPressed: () => _showExpanded(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showExpanded(BuildContext context) {
    return showHikerChoiceGridDialog<String>(
      context: context,
      title: '请选择分类',
      entries: [
        for (final item in values)
          HikerChoiceEntry(
            value: item.name,
            label: item.name,
            selected: selected == item.name,
          ),
      ],
    ).then((value) {
      if (value != null) {
        final item = values.firstWhere((entry) => entry.name == value);
        onSelect(item.name, item.url);
      }
    });
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark
        ? selected
              ? colors.primaryContainer.withValues(alpha: 0.68)
              : colors.surfaceContainerHighest
        : selected
        ? const Color(0xF0E6F3E6)
        : const Color(0xFFF5F5F5);
    final foreground = dark
        ? selected
              ? colors.primary
              : colors.onSurface
        : selected
        ? const Color(0xFF109D58)
        : const Color(0xFF222222);
    return Material(
      key: ValueKey('hiker-filter-chip-$title'),
      color: background,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Center(
              widthFactor: 1,
              child: HikerStyledText(
                title,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 16,
                  color: foreground,
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HikerError extends StatelessWidget {
  const _HikerError({
    required this.message,
    required this.warnings,
    required this.onRetry,
  });

  final String message;
  final List<String> warnings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: colors.error, size: 44),
            const SizedBox(height: 12),
            const Text('小程序页面执行失败'),
            const SizedBox(height: 8),
            SelectableText(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
            if (warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                warnings.take(4).join('\n'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
