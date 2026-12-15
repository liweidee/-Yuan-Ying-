import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_expand_button.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/views/music_player_view.dart';

@visibleForTesting
bool hikerShouldShowAudioBar({required String sourceKind}) {
  return sourceKind == 'hiker';
}

class HikerContentPage extends StatefulWidget {
  const HikerContentPage({
    super.key,
    this.rule,
    this.runtime,
    this.onControllerCreated,
  });

  final HikerRule? rule;
  final HikerRuntimeService? runtime;
  final ValueChanged<HikerContentController>? onControllerCreated;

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
    if (rule == null) {
      throw StateError('HikerContentPage 缺少小程序规则');
    }
    _tag = 'hiker_content_${rule.title}_${identityHashCode(this)}';
    controller = Get.put(
      HikerContentController(
        rule,
        Get.find<HikerRuleStore>(),
        runtime: runtime,
      ),
      tag: _tag,
    );
    widget.onControllerCreated?.call(controller);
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
        child: Obx(() {
          final flags =
              controller.pageFlags.value ??
              HikerUrlFlags.parse(controller.currentUrl);
          final secondaryPage = controller.isSecondaryPage;
          final overlayToolbar = secondaryPage && flags.usesOverlayToolbar;
          final fullBleed = secondaryPage && flags.usesFullBleed;
          final hideAppBar = overlayToolbar || fullBleed;
          final gameClose = flags.usesGameCloseButton;
          return Stack(
            fit: StackFit.expand,
            children: [
              Scaffold(
                extendBodyBehindAppBar: overlayToolbar,
                bottomNavigationBar: const _HikerInlineAudioBar(),
                appBar: hideAppBar
                    ? overlayToolbar
                          ? AppBar(
                              backgroundColor: Colors.transparent,
                              elevation: 0,
                              scrolledUnderElevation: 0,
                              surfaceTintColor: Colors.transparent,
                              flexibleSpace: _ImmersiveToolbarBackground(
                                visible: _immersiveToolbarScrolled,
                              ),
                              title: Obx(
                                () => Text(controller.displayTitle),
                              ),
                              actions: _pageActions(includeMenu: true),
                            )
                          : null
                    : AppBar(
                        title: Obx(() => Text(controller.displayTitle)),
                        actions: _pageActions(),
                      ),
                body: Obx(() {
                  if (controller.loading.value && controller.items.isEmpty) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  if (controller.error.value.isNotEmpty &&
                      controller.items.isEmpty) {
                    return _HikerError(
                      message: controller.error.value,
                      warnings: controller.warnings,
                      onRetry: controller.refreshPage,
                    );
                  }
                  final pageViewportHeight =
                      MediaQuery.sizeOf(context).height -
                      (hideAppBar
                          ? 0
                          : MediaQuery.paddingOf(context).top +
                                kToolbarHeight) -
                      MediaQuery.viewPaddingOf(context).bottom;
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
                      onOpenUrl: (url) => controller.openUrl(url),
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
                      slivers: [
                        if (controller.history.isEmpty)
                          SliverToBoxAdapter(
                            child: _HeaderFilters(controller: controller),
                          ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
                          sliver: SliverToBoxAdapter(
                            child: controller.items.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 80),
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
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                8,
                              ),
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
                          onRefresh: controller.refreshPage,
                          child: scrollView,
                        );
                  return pageContent;
                }),
              ),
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
                        onTap: _showPageMenu,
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
            ],
          );
        }),
      ),
    );
  }

  List<Widget> _pageActions({bool includeMenu = false}) {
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
      if (includeMenu)
        IconButton(
          tooltip: '页面菜单',
          onPressed: _showPageMenu,
          icon: const Icon(Icons.more_vert),
        ),
      const SizedBox(width: 6),
    ];
  }

  void _setImmersiveToolbarScrolled(bool scrolled) {
    if (!mounted || _immersiveToolbarScrolled == scrolled) return;
    setState(() => _immersiveToolbarScrolled = scrolled);
  }

  Future<void> _exitPage() async {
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

  Future<void> _showPageMenu() async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('刷新页面'),
              onTap: () => Navigator.pop(context, 'refresh'),
            ),
            if (controller.rule.searchFind.trim().isNotEmpty)
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('搜索'),
                onTap: () => Navigator.pop(context, 'search'),
              ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('复制页面链接'),
              onTap: () => Navigator.pop(context, 'copy'),
            ),
            ListTile(
              leading: const Icon(Icons.exit_to_app),
              title: const Text('退出页面'),
              onTap: () => Navigator.pop(context, 'exit'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'refresh':
        await controller.refreshPage();
      case 'search':
        await _showSearch(controller.rule);
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: controller.copyablePageUrl),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('页面链接已复制')),
          );
        }
      case 'exit':
        await _exitPage();
    }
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
            borderRadius: BorderRadius.circular(16),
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
  const _ImmersiveToolbarBackground({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      key: const ValueKey('hiker-immersive-toolbar-blur'),
      child: visible
          ? ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: const ColoredBox(color: Color(0x80FFFFFF)),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
