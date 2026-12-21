import 'package:get/get.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_workspace_store.dart';

class HikerWorkspaceController extends GetxController {
  HikerWorkspaceController(
    this.ruleStore,
    this.workspaceStore,
    this.activityStore,
    this.ruleController,
  );

  static const String homeTabId = '__home__';
  static const String ruleTabPrefix = 'rule:';

  final HikerRuleStore ruleStore;
  final HikerWorkspaceStore workspaceStore;
  final HikerContentActivityStore activityStore;
  final HikerController ruleController;

  final activeTabId = homeTabId.obs;
  final activeTheme = HikerHomeTheme.builtInDefault().obs;
  final previewTheme = Rxn<HikerHomeTheme>();
  Future<void> _pendingWrites = Future<void>.value();

  HikerHomeTheme get displayedTheme => previewTheme.value ?? activeTheme.value;

  bool get isPreviewingTheme => previewTheme.value != null;

  bool get isHomeActive => activeTabId.value == homeTabId;

  String? get activeRuleTitle {
    final id = activeTabId.value;
    if (!id.startsWith(ruleTabPrefix)) return null;
    return id.substring(ruleTabPrefix.length);
  }

  String tabIdForRule(String title) => '$ruleTabPrefix$title';

  /// 工作台 Tab 与“全部”管理列表共用同一分组顺序。
  List<HikerRule> get rulesInDisplayOrder {
    final source = ruleController.rules;
    final ordered = <HikerRule>[];
    for (final group in ruleStore.groups) {
      ordered.addAll(source.where((rule) => rule.group == group));
    }
    ordered.addAll(source.where((rule) => rule.group.trim().isEmpty));
    return ordered;
  }

  /// 顶部栏始终展示规则库里的全部小程序，无需手工添加。
  List<String> get allRuleTitles {
    const reserved = <String>{'我的主页', '我的首页'};
    return <String>[
      for (final rule in rulesInDisplayOrder)
        if (!reserved.contains(rule.title)) rule.title,
    ];
  }

  @override
  void onInit() {
    super.onInit();
    init();
  }

  void init() {
    // 默认选中“我的主页”；每个小程序由规则库直接提供 Tab。
    activeTabId.value = homeTabId;
    refreshActiveTheme();
  }

  HikerRule? ruleForTitle(String title) => ruleStore.rule(title);

  String? openRule(String title) {
    final rule = ruleStore.rule(title);
    if (rule == null) return null;
    final id = tabIdForRule(title);
    activeTabId.value = id;
    _queueWrite(() => ruleStore.markRuleUsed(title));
    return id;
  }

  void selectTab(String id) {
    if (id != homeTabId &&
        ruleStore.rule(id.replaceFirst(ruleTabPrefix, '')) == null) {
      return;
    }
    activeTabId.value = id;
  }

  /// 清理某个小程序的运行缓存；该小程序仍保留在顶部 Tab 中。
  void clearTabSession(String title) {
    final current = activeTabId.value;
    if (current == tabIdForRule(title)) {
      activeTabId.value = homeTabId;
    }
  }

  void moveBy(int delta) {
    if (delta == 0) return;
    final ids = <String>[
      homeTabId,
      for (final title in allRuleTitles) tabIdForRule(title),
    ];
    final currentIndex = ids.indexOf(activeTabId.value);
    if (currentIndex < 0) return;
    final nextIndex = (currentIndex + delta).clamp(0, ids.length - 1);
    if (nextIndex == currentIndex) return;
    selectTab(ids[nextIndex]);
  }

  /// 管理器/规则编辑完成后同步 Tab，避免已删除或已改名规则留下失效页面。
  void syncTabs() {
    final existing = ruleStore.allRules.map((rule) => rule.title).toSet();
    final active = activeRuleTitle;
    if (active != null && !existing.contains(active)) {
      activeTabId.value = homeTabId;
    }
  }

  void refreshActiveTheme() {
    activeTheme.value = workspaceStore.activeTheme;
  }

  void setThemePreview(HikerHomeTheme theme) {
    previewTheme.value = theme;
  }

  Future<void> cancelThemePreview() async {
    previewTheme.value = null;
    refreshActiveTheme();
  }

  Future<void> applyTheme(HikerHomeTheme theme) async {
    await workspaceStore.upsertTheme(theme);
    await workspaceStore.setActiveTheme(theme.id);
    previewTheme.value = null;
    refreshActiveTheme();
  }

  Future<void> updateDisplayedTheme(HikerHomeTheme theme) async {
    if (previewTheme.value != null) {
      previewTheme.value = theme;
      return;
    }
    await workspaceStore.upsertTheme(theme);
    refreshActiveTheme();
  }

  Future<void> flush() => _pendingWrites;

  void _queueWrite(Future<void> Function() operation) {
    _pendingWrites = _pendingWrites.then((_) => operation()).catchError((_) {
      // 单个持久化失败不能让后续 Tab 操作永久挂起。
    });
  }
}
