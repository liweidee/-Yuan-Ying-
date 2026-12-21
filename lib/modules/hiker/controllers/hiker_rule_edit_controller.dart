import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_template.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';

class HikerRuleEditController extends GetxController {
  HikerRuleEditController(
    this.store, {
    HikerRule? rule,
    HikerRuleDraft? initialDraft,
  }) : _originalRule = rule,
       _draft =
           (initialDraft ??
                   (rule == null
                       ? HikerRuleDraft.blank()
                       : HikerRuleDraft.fromRule(rule)))
               .obs,
       _pages =
           ((initialDraft ??
                       (rule == null
                           ? HikerRuleDraft.blank()
                           : HikerRuleDraft.fromRule(rule)))
                   .pages)
               .obs {
    for (final entry in _fieldKeys.entries) {
      final controller = TextEditingController(
        text: _draft.value.text(entry.key),
      );
      controller.addListener(() {
        final value = controller.text;
        if (_draft.value.raw[entry.key]?.toString() == value) return;
        _draft.value = _draft.value.copyWithFields({entry.key: value});
        notSaved.value = true;
        validation.value = null;
        if (entry.key == 'title') {
          saveLabel.value = _resolveSaveLabel(value);
        }
      });
      _controllers[entry.key] = controller;
    }
    saveLabel.value = _resolveSaveLabel(_draft.value.title);
  }

  final HikerRuleStore store;
  HikerRule? _originalRule;
  final Rx<HikerRuleDraft> _draft;
  final RxList<HikerPageRule> _pages;
  final Map<String, TextEditingController> _controllers = {};

  final notSaved = false.obs;
  final saving = false.obs;
  final saveLabel = '保存'.obs;
  final Rxn<HikerRuleValidationResult> validation = Rxn();

  HikerRuleDraft get draft => _draft.value;
  List<HikerPageRule> get pages => List.unmodifiable(_pages);
  HikerRule? get originalRule => _originalRule;
  bool get isNew => _originalRule == null;

  static const _fieldKeys = <String, String>{
    'title': '小程序名称',
    'type': '小程序类别',
    'author': '小程序作者',
    'version': '小程序版本',
    'group': '小程序分组',
    'icon': '小程序图标地址',
    'url': '小程序链接',
    'col_type': '显示样式',
    'class_name': '分类名称',
    'class_url': '分类替换词',
    'area_name': '地区名称',
    'area_url': '地区替换词',
    'year_name': '年代名称',
    'year_url': '年代替换词',
    'sort_name': '排序名称',
    'sort_url': '排序替换词',
    'find_rule': '首页解析规则',
    'search_url': '搜索链接',
    'searchFind': '搜索解析规则',
    'detail_col_type': '二级列表显示样式',
    'detail_find_rule': '二级列表解析规则',
    'sdetail_col_type': '搜索二级列表显示样式',
    'sdetail_find_rule': '搜索二级列表解析规则',
    'last_chapter_rule': '最新章节解析规则',
    'ua': '全局 UA',
    'preRule': 'JS 预处理',
    'proxy': '网络请求代理',
  };

  static Map<String, String> get fieldLabels => _fieldKeys;

  TextEditingController controllerFor(String key) => _controllers[key]!;

  void updateField(String key, Object? value) {
    _draft.value = _draft.value.copyWithFields({key: value});
    notSaved.value = true;
    validation.value = null;
    final controller = _controllers[key];
    final text = value?.toString() ?? '';
    if (controller != null && controller.text != text) {
      controller
        ..text = text
        ..selection = TextSelection.collapsed(offset: text.length);
    }
  }

  void insertIntoField(String key, String value) {
    if (value.isEmpty) return;
    final controller = _controllers[key];
    if (controller == null) return;
    final current = controller.value;
    final selection = current.selection;
    final start = selection.isValid ? selection.start : current.text.length;
    final end = selection.isValid ? selection.end : current.text.length;
    final text = current.text.replaceRange(start, end, value);
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + value.length),
    );
  }

  void incrementVersion() {
    final next = (_draft.value.version <= 0 ? 0 : _draft.value.version) + 1;
    _draft.value = _draft.value.withVersion(next);
    final controller = _controllers['version'];
    if (controller != null) {
      controller
        ..text = '$next'
        ..selection = TextSelection.collapsed(offset: '$next'.length);
    }
    notSaved.value = true;
  }

  void applyTemplate(HikerRuleTemplate template) {
    final current = _draft.value.raw;
    final incoming = template.draft.raw;
    final merged = <String, dynamic>{...current, ...incoming};
    _draft.value = HikerRuleDraft(
      raw: merged,
      originalTitle: _draft.value.originalTitle,
      isNew: _draft.value.isNew,
      pagesNormalized: template.draft.pagesNormalized,
    );
    _syncControllers();
    _pages.assignAll(_draft.value.pages);
    notSaved.value = true;
    validation.value = null;
  }

  void setPages(List<HikerPageRule> value) {
    _pages.assignAll(value);
    _draft.value = _draft.value.withPages(value);
    notSaved.value = true;
    validation.value = null;
  }

  HikerRuleValidationResult validate() {
    final result = HikerRuleValidator.validate(_draft.value);
    validation.value = result;
    return result;
  }

  Future<HikerRule> save({
    bool incrementVersion = false,
    bool preserveGroupAndIcon = false,
    bool preserveTitleColor = false,
  }) async {
    final result = validate();
    if (!result.valid) throw ArgumentError(result.firstMessage);
    saving.value = true;
    try {
      final value = incrementVersion
          ? _draft.value.withVersion(_draft.value.version + 1)
          : _draft.value;
      final saved = await store.saveDraft(
        value,
        preserveGroupAndIcon: preserveGroupAndIcon,
        preserveTitleColor: preserveTitleColor,
      );
      final oldTitle = value.originalTitle;
      if (oldTitle != null &&
          oldTitle.isNotEmpty &&
          oldTitle != saved.title &&
          Get.isRegistered<HikerContentActivityStore>()) {
        await Get.find<HikerContentActivityStore>().renameRule(
          oldTitle,
          saved.title,
        );
      }
      _originalRule = saved;
      notSaved.value = false;
      _draft.value = HikerRuleDraft.fromRule(saved);
      _syncControllers();
      _pages.assignAll(_draft.value.pages);
      saveLabel.value = _resolveSaveLabel(saved.title);
      return saved;
    } finally {
      saving.value = false;
    }
  }

  /// 新增规则与已有规则同名时，用旧规则的未知字段作为底稿，再覆盖编辑
  /// 页已显示的字段。这样不会因为“导入同名规则”丢失新版本字段。
  Future<HikerRule> saveOverwritingExisting(
    HikerRule existing, {
    bool incrementVersion = false,
    bool preserveGroupAndIcon = false,
    bool preserveTitleColor = false,
  }) {
    final current = _draft.value;
    _draft.value = HikerRuleDraft(
      originalTitle: existing.title,
      pagesNormalized: current.pagesNormalized,
      raw: <String, dynamic>{...existing.raw, ...current.raw},
    );
    _syncControllers();
    _pages.assignAll(_draft.value.pages);
    return save(
      incrementVersion: incrementVersion,
      preserveGroupAndIcon: preserveGroupAndIcon,
      preserveTitleColor: preserveTitleColor,
    );
  }

  String _resolveSaveLabel(String title) {
    final normalized = title.trim();
    if (normalized.isEmpty) return '保存';
    if (_originalRule?.title == normalized) {
      return '更新';
    }
    return store.rule(normalized) == null ? '导入' : '更新';
  }

  void _syncControllers() {
    for (final entry in _fieldKeys.entries) {
      final controller = _controllers[entry.key];
      if (controller == null) continue;
      final text = _draft.value.text(entry.key);
      if (controller.text == text) continue;
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void onClose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.onClose();
  }
}
