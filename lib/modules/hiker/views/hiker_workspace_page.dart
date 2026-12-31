import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_workspace_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_import_request.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_created_rule_prompt_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_script_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_route_resolver.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_system_navigator.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_records_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_edit_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_home_theme_manager_page.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_created_rule_bar.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_horizontal_reveal.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_search_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_import_source_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

const Set<String> _hikerSessionMetadataKeys = <String>{
  'batchDeleting',
  'gmtCreate',
  'gmtModified',
  'group',
  'lastUseTime',
  'order',
  'orderIndex',
  'selected',
};

bool _hikerWorkspaceWallpaperActive() {
  try {
    return SettingPref.bgActive;
  } on Object {
    // Widget tests and early bootstrap may render before settings storage opens.
    return false;
  }
}

@visibleForTesting
bool hikerShouldDisposeSessionOnBack(HikerContentController? session) {
  return session != null &&
      session.isDedicatedImportRoot &&
      session.history.isEmpty;
}

/// 只有会影响脚本执行的规则内容变化才允许回收已加载的小程序会话。
///
/// 最近使用时间、分组和排序属于管理元数据，会被管理弹窗及 Tab 切换频繁
/// 写入；把它们纳入签名会导致打开一次管理弹窗就误判规则变更并重载页面。
@visibleForTesting
String hikerRuleRuntimeSignature(HikerRule rule) {
  final json = rule.toJson();
  return jsonEncode(<String, dynamic>{
    for (final entry in json.entries)
      if (!_hikerSessionMetadataKeys.contains(entry.key))
        entry.key: entry.value,
  });
}

class HikerWorkspacePage extends StatefulWidget {
  const HikerWorkspacePage({
    super.key,
    this.runtimeFactory,
    this.qjsPluginStateProvider,
    this.maxCachedSessions = 5,
  });

  final HikerRuntimeService Function()? runtimeFactory;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;
  final int maxCachedSessions;

  @override
  State<HikerWorkspacePage> createState() => _HikerWorkspacePageState();
}

class _HikerWorkspacePageState extends State<HikerWorkspacePage>
    with AutomaticKeepAliveClientMixin {
  late final HikerWorkspaceController controller;
  bool _storeAvailable = false;
  final Map<String, Widget> _sessionWidgets = <String, Widget>{};
  final Map<String, HikerContentController> _sessionControllers = {};
  final Map<String, HikerImportHandoff> _pendingImportHandoffs = {};
  final Map<String, String> _sessionSignatures = <String, String>{};
  final List<String> _sessionOrder = <String>[];
  var _sessionEpoch = 0;
  final ValueNotifier<int> _cacheRevision = ValueNotifier<int>(0);
  late final PageController _pageController;
  Worker? _rulesWorker;
  Worker? _tabFeedbackWorker;
  String? _lastFeedbackRuleTitle;
  HikerCreatedRulePromptStore? _createdRulePromptStore;
  Timer? _createdRuleTimer;
  HikerResultBarNotice? _resultBarNotice;
  bool? _pendingHikerSecondaryPageVisibility;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    if (!Get.isRegistered<HikerRuleStore>() ||
        !Get.isRegistered<HikerWorkspaceStore>() ||
        !Get.isRegistered<HikerContentActivityStore>()) {
      return;
    }
    final ruleStore = Get.find<HikerRuleStore>();
    final workspaceStore = Get.find<HikerWorkspaceStore>();
    final activityStore = Get.find<HikerContentActivityStore>();
    _createdRulePromptStore = Get.isRegistered<HikerCreatedRulePromptStore>()
        ? Get.find<HikerCreatedRulePromptStore>()
        : Get.put(HikerCreatedRulePromptStore(), permanent: true);
    _createdRulePromptStore!.attachPresentationHost(
      this,
      isVisible: _isWorkspaceSelectedForFeedback,
    );
    final ruleController = Get.isRegistered<HikerController>()
        ? Get.find<HikerController>()
        : Get.put(HikerController(ruleStore));
    if (Get.isRegistered<HikerWorkspaceController>()) {
      controller = Get.find<HikerWorkspaceController>();
      controller.init();
    } else {
      controller = Get.put(
        HikerWorkspaceController(
          ruleStore,
          workspaceStore,
          activityStore,
          ruleController,
        ),
      );
    }
    _rulesWorker = ever(ruleController.rules, (_) => _reconcileSessions());
    _lastFeedbackRuleTitle = controller.activeRuleTitle;
    _tabFeedbackWorker = ever(controller.activeTabId, (_) {
      final previous = _lastFeedbackRuleTitle;
      final current = controller.activeRuleTitle;
      _lastFeedbackRuleTitle = current;
      if (previous != null && previous != current) {
        unawaited(
          dismissHikerLoadingForOwner(hikerRuleLoadingOwner(previous)),
        );
      }
    });
    if (_createdRulePromptStore!.hasPending) {
      _scheduleCreatedRulePrompt();
    }
    _storeAvailable = true;
  }

  @override
  void dispose() {
    _rulesWorker?.dispose();
    _tabFeedbackWorker?.dispose();
    _createdRuleTimer?.cancel();
    _createdRulePromptStore?.detachPresentationHost(this);
    _pageController.dispose();
    _cacheRevision.dispose();
    if (Get.isRegistered<MainController>()) {
      Get.find<MainController>().setHikerSecondaryPageVisible(false);
    }
    super.dispose();
  }

  void _syncHikerSecondaryPageVisibility(bool visible) {
    if (!Get.isRegistered<MainController>()) return;
    final mainController = Get.find<MainController>();
    if (mainController.isHikerSecondaryPageVisible.value == visible) {
      _pendingHikerSecondaryPageVisibility = null;
      return;
    }
    if (_pendingHikerSecondaryPageVisibility == visible) return;
    _pendingHikerSecondaryPageVisibility = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingHikerSecondaryPageVisibility = null;
      if (!mounted || !Get.isRegistered<MainController>()) return;
      mainController.setHikerSecondaryPageVisible(visible);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_storeAvailable) {
      return const Scaffold(
        body: Center(child: Text('小程序规则库初始化失败，请重启后重试')),
      );
    }
    return HikerInteractionTheme(
      child: Obx(() {
        final allTitles = controller.allRuleTitles;
        if (_createdRulePromptStore?.hasPending ?? false) {
          _scheduleCreatedRulePrompt();
        }
        final activeTitle = controller.activeRuleTitle;
        if (activeTitle != null && allTitles.contains(activeTitle)) {
          _ensureSession(activeTitle);
        }
        final activeSession = activeTitle == null
            ? null
            : _sessionControllers[activeTitle];
        if (activeSession != null) {
          // 读取页面版本和显示标识，详情/返回时及时切换工作台头部。
          activeSession.pageRevision.value;
          activeSession.pageFlags.value;
        }
        final hideTabBar =
            activeTitle != null &&
            allTitles.contains(activeTitle) &&
            (activeSession?.isSecondaryPage ?? false);
        _syncHikerSecondaryPageVisibility(hideTabBar);
        final tabIds = <String>[
          HikerWorkspaceController.homeTabId,
          for (final title in allTitles) controller.tabIdForRule(title),
        ];
        final activeIndex = tabIds
            .indexOf(controller.activeTabId.value)
            .clamp(0, tabIds.length - 1);
        _schedulePageSync(activeIndex);
        return PopScope(
          canPop: controller.isHomeActive,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            await _navigateBackFromWorkspace();
          },
          child: Scaffold(
            // 壁纸模式由最外层 AppBackgroundLayer 统一铺底；工作台若继续画
            // 不透明 surface，会把状态栏到详情页的连续背景整块盖住。
            backgroundColor: _hikerWorkspaceWallpaperActive()
                ? Colors.transparent
                : Theme.of(context).colorScheme.surface,
            body: Stack(
              children: [
                Positioned.fill(
                  child: Column(
                    children: [
                      // 二级页与海阔一样是立即切换：不能在当前帧用
                      // AnimatedSize 慢慢收起顶部栏，否则下面的详情 body
                      // 会带着顶部进度条和右上角按钮一起上移。直接条件渲染
                      // 后，目标页首帧就位于最终沉浸坐标，返回时也直接恢复
                      // 首页原有栏高，不会产生整页滑动或回弹的假动画。
                      if (!hideTabBar)
                        SafeArea(
                          bottom: false,
                          child: _WorkspaceTabBar(
                            controller: controller,
                            pageController: _pageController,
                            onSelectHome: () {
                              controller.selectTab(
                                HikerWorkspaceController.homeTabId,
                              );
                              setState(() {});
                            },
                            onSelectRule: _selectRuleTab,
                            onLongPressHome: _showHomeActions,
                            onLongPressRule: _showTabActions,
                            onManage: _openManager,
                            onOpenSettings: _openMiniProgramSettings,
                            onSearch: _openHomeSearch,
                            onHistory: () {
                              unawaited(
                                _openRecords(HikerContentRecordsMode.history),
                              );
                            },
                            onCollection: () {
                              unawaited(
                                _openRecords(
                                  HikerContentRecordsMode.collection,
                                ),
                              );
                            },
                            onImport: _openImportFromWorkspace,
                            onCreate: _createRuleFromWorkspace,
                          ),
                        ),
                      Expanded(
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: const <PointerDeviceKind>{
                              PointerDeviceKind.touch,
                              PointerDeviceKind.stylus,
                              PointerDeviceKind.invertedStylus,
                              PointerDeviceKind.trackpad,
                              PointerDeviceKind.mouse,
                              PointerDeviceKind.unknown,
                            },
                          ),
                          child: PageView.builder(
                            controller: _pageController,
                            physics: hideTabBar
                                ? const NeverScrollableScrollPhysics()
                                : const PageScrollPhysics(),
                            itemCount: tabIds.length,
                            onPageChanged: (index) {
                              final id = tabIds[index];
                              if (controller.activeTabId.value == id) return;
                              controller.selectTab(id);
                              final title = controller.activeRuleTitle;
                              if (title != null) _ensureSession(title);
                              setState(() {});
                            },
                            itemBuilder: (context, index) {
                              if (index == 0) {
                                return TickerMode(
                                  enabled: activeTitle == null,
                                  child: _WorkspaceSessionHost(
                                    key: const ValueKey('workspace-home'),
                                    cacheRevision: _cacheRevision,
                                    shouldKeepAlive: () => true,
                                    child: _buildHome(context),
                                  ),
                                );
                              }
                              final title = allTitles[index - 1];
                              final session = _sessionWidgets[title];
                              if (session == null) {
                                return ColoredBox(
                                  color: Theme.of(context).colorScheme.surface,
                                );
                              }
                              return TickerMode(
                                enabled: activeTitle == title,
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeTop: !hideTabBar,
                                  child: _WorkspaceSessionHost(
                                    key: ValueKey('workspace-session-$title'),
                                    cacheRevision: _cacheRevision,
                                    shouldKeepAlive: () =>
                                        _sessionWidgets.containsKey(title),
                                    child: session,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_createdRulePromptStore != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: HikerCreatedRuleBarLayout.bottomInset(context),
                    child: IgnorePointer(
                      ignoring: _resultBarNotice == null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HikerCreatedRuleBar.horizontalMargin,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: HikerCreatedRuleBar.maxWidth,
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              reverseDuration: const Duration(
                                milliseconds: 140,
                              ),
                              transitionBuilder: (child, animation) {
                                final offset =
                                    Tween<Offset>(
                                      begin: const Offset(0, 0.28),
                                      end: Offset.zero,
                                    ).animate(
                                      CurvedAnimation(
                                        parent: animation,
                                        curve: Curves.easeOutCubic,
                                        reverseCurve: Curves.easeInCubic,
                                      ),
                                    );
                                return FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: offset,
                                    child: child,
                                  ),
                                );
                              },
                              child: _resultBarNotice == null
                                  ? const SizedBox.shrink(
                                      key: ValueKey('hiker-created-rule-idle'),
                                    )
                                  : HikerCreatedRuleBar(
                                      key: ValueKey(
                                        'hiker-result-${_resultBarNotice!.message}',
                                      ),
                                      message: _resultBarNotice!.message,
                                      subtitle: _resultBarNotice!.subtitle,
                                      actionLabel: '打开',
                                      onIgnore: _dismissCreatedRulePrompt,
                                      onOpen: _openCreatedRulePrompt,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildHome(BuildContext context) {
    final theme = controller.displayedTheme;
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (controller.isPreviewingTheme)
          Material(
            color: colors.tertiaryContainer.withValues(alpha: 0.65),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '正在预览「${theme.name}」，尚未应用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.onTertiaryContainer),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await controller.cancelThemePreview();
                      if (mounted) setState(() {});
                    },
                    child: const Text('取消'),
                  ),
                  FilledButton.tonal(
                    onPressed: () async {
                      await controller.applyTheme(theme);
                      if (mounted) setState(() {});
                    },
                    child: const Text('应用'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshHome,
            child: HikerHomeRenderer(
              theme: theme,
              ruleStore: controller.ruleStore,
              activityStore: controller.activityStore,
              qjsPluginStateProvider: widget.qjsPluginStateProvider,
              onOpenItem: _openHomeItem,
              onOpenUrl: _openHomeUrl,
              onThemeChanged: controller.updateDisplayedTheme,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _refreshHome() async {
    await controller.ruleController.load();
    controller.refreshActiveTheme();
    if (mounted) setState(() {});
  }

  Future<void> _openHomeItem(HikerItem item) async {
    final url = item.url.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (url.startsWith('hiker://collection')) {
      await _openRecords(
        HikerContentRecordsMode.collection,
        ruleTitle: uri?.queryParameters['rule']?.trim(),
        group: uri?.queryParameters['group']?.trim(),
      );
      return;
    }
    if (url.startsWith('hiker://history')) {
      await _openRecords(
        HikerContentRecordsMode.history,
        ruleTitle: uri?.queryParameters['rule']?.trim(),
        group: uri?.queryParameters['group']?.trim(),
      );
      return;
    }
    if (url.startsWith(HikerSystemNavigator.appNavigationPrefix)) {
      final type = HikerSystemNavigator.appNavigationTypeFromUrl(url);
      if (type == null) {
        final target = url
            .substring(HikerSystemNavigator.appNavigationPrefix.length)
            .split('#')
            .first
            .split('?')
            .first
            .trim();
        SmartDialog.showToast('未知的源影模块：${target.isEmpty ? '空' : target}');
        return;
      }
      if (!HikerSystemNavigator.openAppNavigation(type)) {
        SmartDialog.showToast('「${type.label}」未在底部导航启用，请在导航设置中开启');
      }
      return;
    }
    if (url.startsWith('hiker://home@')) {
      final target = resolveHikerHomeJumpTarget(url, controller.ruleForTitle);
      if (target?.rule case final rule?) {
        _openRule(rule.title);
      } else if (target?.url case final fallbackUrl?) {
        await _openHomeUrl(fallbackUrl);
      } else {
        final fallbackTitle = url
            .split('#')
            .first
            .substring('hiker://home@'.length)
            .split('||')
            .first
            .trim();
        SmartDialog.showToast('小程序不存在：$fallbackTitle');
      }
      return;
    }
    if (url.startsWith('hiker://download')) {
      await Get.toNamed(AppPages.cacheManager);
      return;
    }
    if (url.startsWith('hiker://localMedia') ||
        url.startsWith('hiker://explore')) {
      if (!HikerSystemNavigator.openAppNavigation(
        NavigationBarType.localFile,
      )) {
        SmartDialog.showToast('「文件」未在底部导航启用，请在导航设置中开启');
      }
      return;
    }
    if (url.startsWith('hiker://hksetting')) {
      await _openMiniProgramSettings();
      return;
    }
    if (url.startsWith('hiker://settingMore')) {
      await HikerSystemNavigator.openAppSettings(advanced: true);
      return;
    }
    if (url.startsWith('hiker://setting')) {
      await HikerSystemNavigator.openAppSettings();
      return;
    }
    if (url.startsWith('hiker://homeTheme')) {
      await _openThemeManager();
      return;
    }
    if (url.startsWith('hiker://search')) {
      await _openHomeSearch();
      return;
    }
    if (url.startsWith('hiker://home')) {
      await _openManager();
      return;
    }
    if (url.startsWith('hiker://')) {
      await _openHomeUrl(url);
      return;
    }
    final rule = controller.ruleForTitle(item.title.trim());
    if (rule != null && (url == 'hiker://empty' || url.isEmpty)) {
      _openRule(rule.title);
      return;
    }
    await _openHomeUrl(url);
  }

  Future<void> _openHomeUrl(String url) async {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      await Get.toNamed(
        AppPages.webview,
        arguments: <String, dynamic>{'url': url, 'title': '我的主页'},
      );
    }
  }

  Future<void> _openHomeSearch() async {
    final request = await showHikerHomeSearchSheet(
      context: context,
      rules: controller.rulesInDisplayOrder,
    );
    if (!mounted || request == null) return;
    await Get.toNamed<void>(
      AppPages.hikerSearchResults,
      arguments: <String, dynamic>{
        'keyword': request.keyword,
        'mode': request.mode,
        'rules': request.rules,
        'runtimeFactory': widget.runtimeFactory,
        'qjsPluginStateProvider': widget.qjsPluginStateProvider,
      },
    );
  }

  Future<void> _openRecords(
    HikerContentRecordsMode mode, {
    String? ruleTitle,
    String? group,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (pageContext) => HikerContentRecordsPage(
          mode: mode,
          ruleTitle: ruleTitle,
          group: group,
          store: controller.activityStore,
          runtimeFactory: widget.runtimeFactory,
        ),
      ),
    );
  }

  void _openRule(String title) {
    final id = controller.openRule(title);
    if (id == null) {
      SmartDialog.showToast('小程序不存在：$title');
      return;
    }
    _ensureSession(title);
    setState(() {});
  }

  void _selectRuleTab(String title) {
    final id = controller.openRule(title);
    if (id == null) {
      _reconcileSessions();
      return;
    }
    _ensureSession(title);
    setState(() {});
  }

  Future<void> _navigateBackFromWorkspace() async {
    final title = controller.activeRuleTitle;
    if (title == null) return;
    final session = _sessionControllers[title];
    // 专用口令的确认页是临时会话根页，不是聚阅首页。退出时销毁整个临时
    // 会话；否则下次点聚阅 Tab 仍会复用缓存并再次显示 importConfirm。
    if (hikerShouldDisposeSessionOnBack(session)) {
      _clearRuleSession(title);
      return;
    }
    if (session != null && session.loading.value && session.items.isNotEmpty) {
      return;
    }
    if (session != null && session.history.isNotEmpty) {
      await session.goBack();
      return;
    }
    controller.selectTab(HikerWorkspaceController.homeTabId);
    if (mounted) setState(() {});
  }

  void _clearRuleSession(String title) {
    final session = _sessionControllers[title];
    if (session != null) unawaited(session.closePage());
    _sessionWidgets.remove(title);
    _sessionControllers.remove(title);
    _sessionSignatures.remove(title);
    _sessionOrder.remove(title);
    controller.clearTabSession(title);
    _cacheRevision.value++;
    setState(() {});
  }

  void _schedulePageSync(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      final current = _pageController.page?.round();
      if (current == index) return;
      _pageController.jumpToPage(index);
    });
  }

  Widget _ensureSession(String title) {
    final existing = _sessionWidgets[title];
    if (existing != null) {
      _touchSession(title);
      return existing;
    }
    final rule = controller.ruleForTitle(title);
    if (rule == null) {
      throw StateError('小程序不存在：$title');
    }
    final signature = hikerRuleRuntimeSignature(rule);
    _sessionSignatures[title] = signature;
    final handoff = _pendingImportHandoffs.remove(title);
    late final Widget page;
    page = HikerContentPage(
      key: ValueKey('hiker-workspace-$title-${_sessionEpoch++}'),
      rule: rule,
      runtime: widget.runtimeFactory?.call(),
      qjsPluginStateProvider: widget.qjsPluginStateProvider,
      initialImportHandoffUrl: handoff?.url ?? '',
      initialImportHandoffTitle: handoff?.itemTitle ?? '云口令导入',
      embeddedInWorkspace: true,
      hideRootAppBar: true,
      onNavigateBack: _navigateBackFromWorkspace,
      onEditRule: () => _editRuleFromTab(title),
      onControllerCreated: (value) {
        if (identical(_sessionWidgets[title], page)) {
          _sessionControllers[title] = value;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
        }
      },
    );
    _sessionWidgets[title] = page;
    _touchSession(title);
    _evictOldSessions();
    return page;
  }

  void _touchSession(String title) {
    _sessionOrder
      ..remove(title)
      ..add(title);
  }

  void _evictOldSessions() {
    final active = controller.activeRuleTitle;
    while (_sessionWidgets.length > widget.maxCachedSessions) {
      String? candidate;
      for (final title in _sessionOrder) {
        if (title != active && _sessionWidgets.containsKey(title)) {
          candidate = title;
          break;
        }
      }
      if (candidate == null) break;
      final session = _sessionControllers[candidate];
      if (session != null) unawaited(session.closePage());
      _sessionOrder.remove(candidate);
      _sessionWidgets.remove(candidate);
      _sessionControllers.remove(candidate);
      _sessionSignatures.remove(candidate);
      _cacheRevision.value++;
    }
  }

  void _reconcileSessions() {
    final changed = <String>[];
    for (final title in _sessionWidgets.keys.toList()) {
      final rule = controller.ruleForTitle(title);
      if (rule == null ||
          hikerRuleRuntimeSignature(rule) != _sessionSignatures[title]) {
        changed.add(title);
      }
    }
    for (final title in changed) {
      final session = _sessionControllers[title];
      if (session != null) unawaited(session.closePage());
      _sessionWidgets.remove(title);
      _sessionControllers.remove(title);
      _sessionSignatures.remove(title);
      _sessionOrder.remove(title);
      _cacheRevision.value++;
    }
    controller.syncTabs();
    if (changed.isNotEmpty && mounted) setState(() {});
  }

  Future<void> _createRuleFromWorkspace() async {
    final result = await Get.toNamed<Object?>(AppPages.hikerRuleEdit);
    if (!mounted || result is! HikerRule) return;
    await controller.ruleController.load();
    if (!mounted) return;
    _reconcileSessions();
    setState(() {});
    _scheduleCreatedRulePrompt();
  }

  Future<void> _openImportFromWorkspace() async {
    final source = await showHikerImportSourceSheet(
      context: context,
      onClipboardSelected: _resolveDedicatedClipboardHandoff,
    );
    if (!mounted || source == null) return;
    HikerImportHandoff? handoff;
    await runHikerImportRequest(
      context,
      controller.ruleController,
      HikerImportRequest(source: source),
      onHandoff: (value) => handoff = value,
    );
    if (!mounted) return;
    if (handoff != null) {
      _openImportHandoff(handoff!);
      return;
    }
    _reconcileSessions();
    setState(() {});
    _scheduleCreatedRulePrompt();
  }

  /// 专用 `@import=js:` 口令在来源面板尚未关闭时完成解析，并直接切到目标
  /// 子页。这样解析期间不会先露出普通工作台/原小程序首页，形成可见中转。
  Future<bool> _resolveDedicatedClipboardHandoff(
    BuildContext sheetContext,
  ) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (HikerImportScriptService.parse(text) == null) return false;
    final outcome = await HikerImportScriptService(
      controller.ruleStore,
    ).execute(text);
    if (!mounted) return true;
    if (outcome.error != null) {
      showHikerToast(outcome.error!);
      return true;
    }
    if (outcome.handoff case final handoff?) {
      _openImportHandoff(handoff);
    }
    return true;
  }

  Future<void> _openManager() async {
    final result = await showHikerManagerPanel(
      context,
      runtimeFactory: widget.runtimeFactory,
      qjsPluginStateProvider: widget.qjsPluginStateProvider,
    );
    if (!mounted) return;
    _scheduleCreatedRulePrompt();
    _reconcileSessions();
    if (result?.saved != null) {
      setState(() {});
    } else if (result?.rule case final selected?) {
      _openRule(selected.title);
    } else if (result?.openSettings == true) {
      await _openMiniProgramSettings();
    }
  }

  Future<void> _openMiniProgramSettings() async {
    final handoff =
        await HikerSystemNavigator.openMiniProgramSettings<
          HikerImportHandoff
        >();
    if (!mounted) return;
    if (handoff != null) _openImportHandoff(handoff);
    _scheduleCreatedRulePrompt();
    if (Get.isRegistered<HikerWorkspaceController>()) {
      controller.refreshActiveTheme();
    }
    setState(() {});
  }

  void _openImportHandoff(HikerImportHandoff handoff) {
    final existing = _sessionControllers[handoff.ruleTitle];
    if (existing != null) {
      unawaited(
        existing.openImportHandoffPage(
          handoff.url,
          itemTitle: handoff.itemTitle,
        ),
      );
      _openRule(handoff.ruleTitle);
      return;
    }
    _pendingImportHandoffs[handoff.ruleTitle] = handoff;
    _openRule(handoff.ruleTitle);
  }

  void _scheduleCreatedRulePrompt() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _presentCreatedRulePrompt();
    });
  }

  void _presentCreatedRulePrompt() {
    final store = _createdRulePromptStore;
    if (!mounted ||
        store == null ||
        !store.hasPending ||
        !store.hasPresentationHost ||
        (ModalRoute.of(context)?.isCurrent == false)) {
      return;
    }
    final notice = store.takePending();
    if (notice == null) return;
    final rule = notice.rule;
    if (rule == null || controller.ruleForTitle(rule.title) == null) return;
    // 883 只在目标规则不是当前选中小程序 Tab 时提示打开。
    if (controller.activeRuleTitle == rule.title) {
      // 打开条被抑制时，保存反馈仍保留普通 toast；两条反馈始终只显示一条。
      showHikerToast(HikerCreatedRulePromptStore.savedToastMessage);
      return;
    }
    _createdRuleTimer?.cancel();
    setState(() => _resultBarNotice = notice);
    _createdRuleTimer = Timer(
      HikerCreatedRuleBar.visibleDuration,
      _dismissCreatedRulePrompt,
    );
  }

  bool _isWorkspaceSelectedForFeedback() {
    if (!Get.isRegistered<MainController>()) return true;
    final main = Get.find<MainController>();
    final index = main.selectedIndex.value;
    return index >= 0 &&
        index < main.navigationBars.length &&
        main.navigationBars[index] == NavigationBarType.hiker;
  }

  void _dismissCreatedRulePrompt() {
    _createdRuleTimer?.cancel();
    _createdRuleTimer = null;
    if (!mounted || _resultBarNotice == null) return;
    setState(() => _resultBarNotice = null);
  }

  void _openCreatedRulePrompt() {
    final notice = _resultBarNotice;
    _dismissCreatedRulePrompt();
    if (notice == null) return;
    final rule = notice.rule;
    if (rule != null) _openRule(rule.title);
  }

  Future<void> _openThemeManager() async {
    final result = await Navigator.of(context)
        .push<HikerHomeThemeManagerResult>(
          MaterialPageRoute(
            builder: (_) => HikerHomeThemeManagerPage(
              store: controller.workspaceStore,
              activeThemeId: controller.activeTheme.value.id,
            ),
          ),
        );
    if (result == null || !mounted) return;
    if (result.apply) {
      await controller.applyTheme(result.theme);
    } else {
      controller.setThemePreview(result.theme);
    }
    // 主题预览始终回到首页工作台展示，不能停留在另一个小程序会话中。
    controller.selectTab(HikerWorkspaceController.homeTabId);
    setState(() {});
  }

  Future<void> _editCurrentTheme() async {
    final edited = await Navigator.of(context).push<HikerHomeTheme>(
      MaterialPageRoute(
        builder: (_) => HikerHomeThemeEditPage(
          theme: controller.displayedTheme,
          occupiedNames: controller.workspaceStore.allThemes
              .where((theme) => theme.id != controller.displayedTheme.id)
              .map((theme) => theme.name)
              .toSet(),
        ),
      ),
    );
    if (edited == null || !mounted) return;
    await controller.applyTheme(edited);
    setState(() {});
  }

  Future<void> _showHomeActions() async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('主题管理'),
            onTap: () => Navigator.pop(context, 'theme'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('编辑我的主页'),
            onTap: () => Navigator.pop(context, 'edit'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'theme':
        await _openThemeManager();
      case 'edit':
        await _editCurrentTheme();
    }
  }

  Future<void> _editRuleFromTab(String title) async {
    final rule = controller.ruleForTitle(title);
    if (rule == null || !mounted) return;
    final saved = await Get.toNamed<Object?>(
      AppPages.hikerRuleEdit,
      arguments: {'rule': rule},
    );
    if (!mounted || saved is! HikerRule) return;
    await controller.ruleController.load();
    if (!mounted) return;
    _reconcileSessions();
    setState(() {});
  }

  Future<void> _showTabActions(String title) async {
    final rule = controller.ruleForTitle(title);
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          if (rule != null)
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('编辑小程序'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('刷新小程序'),
            onTap: () => Navigator.pop(context, 'refresh'),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('清理此小程序缓存'),
            onTap: () => Navigator.pop(context, 'clear'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await _editRuleFromTab(title);
      case 'refresh':
        await _sessionControllers[title]?.refreshPage(showRulePreview: true);
      case 'clear':
        _clearRuleSession(title);
    }
  }
}

class _WorkspaceSessionHost extends StatefulWidget {
  const _WorkspaceSessionHost({
    super.key,
    required this.child,
    required this.cacheRevision,
    required this.shouldKeepAlive,
  });

  final Widget child;
  final ValueNotifier<int> cacheRevision;
  final bool Function() shouldKeepAlive;

  @override
  State<_WorkspaceSessionHost> createState() => _WorkspaceSessionHostState();
}

class _WorkspaceSessionHostState extends State<_WorkspaceSessionHost>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.shouldKeepAlive();

  @override
  void initState() {
    super.initState();
    widget.cacheRevision.addListener(_onCacheRevision);
  }

  @override
  void didUpdateWidget(covariant _WorkspaceSessionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheRevision != widget.cacheRevision) {
      oldWidget.cacheRevision.removeListener(_onCacheRevision);
      widget.cacheRevision.addListener(_onCacheRevision);
    }
    updateKeepAlive();
  }

  @override
  void dispose() {
    widget.cacheRevision.removeListener(_onCacheRevision);
    super.dispose();
  }

  void _onCacheRevision() {
    if (mounted) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _WorkspaceTabBar extends StatefulWidget {
  const _WorkspaceTabBar({
    required this.controller,
    required this.pageController,
    required this.onSelectHome,
    required this.onSelectRule,
    required this.onLongPressHome,
    required this.onLongPressRule,
    required this.onManage,
    required this.onOpenSettings,
    required this.onSearch,
    required this.onHistory,
    required this.onCollection,
    required this.onImport,
    required this.onCreate,
  });

  final HikerWorkspaceController controller;
  final PageController pageController;
  final VoidCallback onSelectHome;
  final ValueChanged<String> onSelectRule;
  final VoidCallback onLongPressHome;
  final ValueChanged<String> onLongPressRule;
  final VoidCallback onManage;
  final VoidCallback onOpenSettings;
  final VoidCallback onSearch;
  final VoidCallback onHistory;
  final VoidCallback onCollection;
  final VoidCallback onImport;
  final VoidCallback onCreate;

  @override
  State<_WorkspaceTabBar> createState() => _WorkspaceTabBarState();
}

class _WorkspaceTabBarState extends State<_WorkspaceTabBar> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _tabKeys = <String, GlobalKey>{};
  final GlobalKey _stripKey = GlobalKey(
    debugLabel: 'hiker-workspace-tab-strip',
  );
  final ValueNotifier<_TabIndicatorMetrics> _indicator = ValueNotifier(
    const _TabIndicatorMetrics(0, 0),
  );
  List<_TabIndicatorMetrics> _layouts = const <_TabIndicatorMetrics>[];
  String? _lastActiveTabId;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    _lastActiveTabId = widget.controller.activeTabId.value;
    widget.pageController.addListener(_handlePageScroll);
    _scheduleReveal();
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant _WorkspaceTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget.controller.activeTabId.value;
    if (_lastActiveTabId != current) {
      _lastActiveTabId = current;
      _scheduleReveal();
    }
    _scheduleMeasure();
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_handlePageScroll);
    _scrollController.dispose();
    _indicator.dispose();
    super.dispose();
  }

  GlobalKey _tabKey(String id) => _tabKeys.putIfAbsent(
    id,
    () => GlobalKey(debugLabel: 'hiker-workspace-tab-$id'),
  );

  void _scheduleReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _tabKey(
        widget.controller.activeTabId.value,
      ).currentContext;
      if (targetContext == null) return;
      unawaited(
        revealHikerHorizontalTarget(targetContext: targetContext),
      );
    });
  }

  void _handlePageScroll() {
    _updateIndicator();
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      _measureTabs();
    });
  }

  List<({String id, String title})> _tabEntries() {
    return <({String id, String title})>[
      (
        id: HikerWorkspaceController.homeTabId,
        title: '我的主页',
      ),
      for (final title in widget.controller.allRuleTitles)
        (
          id: widget.controller.tabIdForRule(title),
          title: title,
        ),
    ];
  }

  void _measureTabs() {
    final strip = _stripKey.currentContext?.findRenderObject();
    if (strip is! RenderBox || !strip.hasSize) return;
    final layouts = <_TabIndicatorMetrics>[];
    for (final entry in _tabEntries()) {
      final box = _tabKeys[entry.id]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final origin = box.localToGlobal(Offset.zero, ancestor: strip);
      final width = _titleIndicatorWidth(entry.title);
      layouts.add(
        _TabIndicatorMetrics(
          origin.dx + (box.size.width - width) / 2,
          width,
        ),
      );
    }
    _layouts = List<_TabIndicatorMetrics>.unmodifiable(layouts);
    _updateIndicator();
  }

  void _updateIndicator() {
    if (_layouts.isEmpty) return;
    final entries = _tabEntries();
    final activeIndex = entries
        .indexWhere(
          (entry) => entry.id == widget.controller.activeTabId.value,
        )
        .clamp(0, entries.length - 1);
    var page = activeIndex.toDouble();
    if (widget.pageController.hasClients &&
        widget.pageController.position.haveDimensions) {
      final current = widget.pageController.page;
      if (current != null) {
        page = current.clamp(0.0, entries.length - 1.0).toDouble();
      }
    }
    final lower = page.floor().clamp(0, entries.length - 1).toInt();
    final upper = page.ceil().clamp(0, entries.length - 1).toInt();
    final progress = page - lower;
    final from = _layouts[lower];
    final to = _layouts[upper];
    final next = _TabIndicatorMetrics(
      from.left + (to.left - from.left) * progress,
      from.width + (to.width - from.width) * progress,
    );
    if ((next.left - _indicator.value.left).abs() < 0.01 &&
        (next.width - _indicator.value.width).abs() < 0.01) {
      return;
    }
    _indicator.value = next;
  }

  double _titleIndicatorWidth(String title) {
    final baseStyle = DefaultTextStyle.of(context).style.merge(
      const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
    );
    final painter = TextPainter(
      text: TextSpan(text: title, style: baseStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    // 与首页分类栏保持一致：最小约 1 个中文字符，最大限制 4 个中文字符。
    return math.max(14, math.min(painter.width, 56));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final entries = _tabEntries();
    _scheduleMeasure();
    return Material(
      color: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            key: const ValueKey('hiker-workspace-top-bar'),
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 8),
                _WorkspaceHomeLogoButton(
                  onTap: widget.onSelectHome,
                  onLongPress: widget.onOpenSettings,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '小程序',
                    key: const ValueKey('hiker-workspace-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ),
                _WorkspaceTopActionButton(
                  key: const ValueKey('hiker-workspace-action-search'),
                  tooltip: '搜索小程序',
                  icon: Icons.search_rounded,
                  onPressed: widget.onSearch,
                ),
                _WorkspaceTopActionButton(
                  key: const ValueKey('hiker-workspace-action-history'),
                  tooltip: '历史记录',
                  icon: Icons.history_rounded,
                  onPressed: widget.onHistory,
                ),
                _WorkspaceTopActionButton(
                  key: const ValueKey('hiker-workspace-action-collection'),
                  tooltip: '收藏',
                  icon: Icons.favorite_border_rounded,
                  onPressed: widget.onCollection,
                ),
                _WorkspaceTopActionButton(
                  key: const ValueKey('hiker-workspace-action-import'),
                  tooltip: '导入小程序',
                  icon: Icons.content_paste_go_rounded,
                  onPressed: widget.onImport,
                ),
                _WorkspaceTopActionButton(
                  key: const ValueKey('hiker-workspace-action-create'),
                  tooltip: '新增小程序',
                  icon: Icons.add_rounded,
                  onPressed: widget.onCreate,
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
          SizedBox(
            key: const ValueKey('hiker-workspace-tab-row'),
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.zero,
                      child: Stack(
                        key: _stripKey,
                        clipBehavior: Clip.none,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final entry in entries)
                                KeyedSubtree(
                                  key: _tabKey(entry.id),
                                  child: _HikerCategoryTab(
                                    title: entry.title,
                                    selected:
                                        widget.controller.activeTabId.value ==
                                        entry.id,
                                    onTap:
                                        entry.id ==
                                            HikerWorkspaceController.homeTabId
                                        ? widget.onSelectHome
                                        : () =>
                                              widget.onSelectRule(entry.title),
                                    onLongPress:
                                        entry.id ==
                                            HikerWorkspaceController.homeTabId
                                        ? widget.onLongPressHome
                                        : () => widget.onLongPressRule(
                                            entry.title,
                                          ),
                                  ),
                                ),
                            ],
                          ),
                          ValueListenableBuilder<_TabIndicatorMetrics>(
                            valueListenable: _indicator,
                            builder: (context, metrics, _) {
                              if (metrics.width <= 0) {
                                return const SizedBox.shrink();
                              }
                              final pageIndex = entries
                                  .indexWhere(
                                    (entry) =>
                                        entry.id ==
                                        widget.controller.activeTabId.value,
                                  )
                                  .clamp(0, entries.length - 1)
                                  .toInt();
                              return Positioned(
                                left: metrics.left,
                                bottom: 4,
                                child: IgnorePointer(
                                  child: SizedBox(
                                    width: metrics.width,
                                    child: Container(
                                      key: ValueKey(
                                        'hiker-workspace-tab-indicator-'
                                        '${entries[pageIndex].title}',
                                      ),
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        borderRadius: const BorderRadius.only(
                                          topLeft: Radius.circular(3),
                                          topRight: Radius.circular(3),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '小程序管理',
                  onPressed: widget.onManage,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 42,
                    height: 44,
                  ),
                  icon: Icon(
                    Icons.menu_rounded,
                    size: 23,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceHomeLogoButton extends StatelessWidget {
  const _WorkspaceHomeLogoButton({
    required this.onTap,
    required this.onLongPress,
  });

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '点击返回我的主题，长按打开小程序设置',
      key: const ValueKey('hiker-workspace-home-logo'),
      child: InkResponse(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          onLongPress();
        },
        radius: 24,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Image.asset(
              'assets/hiker/icons/hiker_round_logo.png',
              width: 28,
              height: 28,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceTopActionButton extends StatelessWidget {
  const _WorkspaceTopActionButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 42),
      iconSize: 20,
      color: Theme.of(context).colorScheme.onSurface,
      icon: Icon(icon),
    );
  }
}

class _HikerCategoryTab extends StatelessWidget {
  const _HikerCategoryTab({
    required this.title,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              title,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                color: selected ? colors.primary : colors.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabIndicatorMetrics {
  const _TabIndicatorMetrics(this.left, this.width);

  final double left;
  final double width;
}
