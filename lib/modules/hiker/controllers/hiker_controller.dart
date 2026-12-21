import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_detector.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

class HikerController extends GetxController {
  HikerController(this.store, {HikerImportService? importService})
    : importService = importService ?? HikerImportService(store);

  final HikerRuleStore store;
  final HikerImportService importService;

  final rules = <HikerRule>[].obs;
  final loading = false.obs;
  final error = ''.obs;
  final selectedGroup = RxnString();

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading.value = true;
    try {
      rules.assignAll(store.allRules);
      final selected = selectedGroup.value;
      if (selected != null && !store.groups.contains(selected)) {
        selectedGroup.value = null;
      }
      error.value = '';
    } catch (value) {
      error.value = value.toString();
    } finally {
      loading.value = false;
    }
  }

  Future<bool> rename(String oldTitle, String newTitle) async {
    final renamed = await store.renameRule(oldTitle, newTitle);
    if (renamed) {
      if (Get.isRegistered<HikerContentActivityStore>()) {
        await Get.find<HikerContentActivityStore>().renameRule(
          oldTitle,
          newTitle,
        );
      }
      await load();
    }
    return renamed;
  }

  Future<void> moveToGroup(String title, String group) async {
    await store.setRuleGroup(title, group.trim());
    await load();
  }

  Future<void> toggleFavorite(String title) async {
    await store.setFavorite(title, !store.isFavorite(title));
  }

  Future<void> delete(String title) async {
    await store.deleteRules([title]);
    if (Get.isRegistered<HikerContentActivityStore>()) {
      await Get.find<HikerContentActivityStore>().markRuleDeleted(title);
    }
    await load();
  }

  Future<void> deleteMany(Iterable<String> titles) async {
    final values = titles.toSet();
    await store.deleteRules(values);
    if (Get.isRegistered<HikerContentActivityStore>()) {
      final activityStore = Get.find<HikerContentActivityStore>();
      for (final title in values) {
        await activityStore.markRuleDeleted(title);
      }
    }
    await load();
  }

  Future<void> moveManyToTop(Iterable<String> titles) async {
    await store.moveRulesToTop(titles);
    await load();
  }

  Future<void> moveManyToBottom(Iterable<String> titles) async {
    await store.moveRulesToBottom(titles);
    await load();
  }

  Future<void> reorderVisible(Iterable<String> titles) async {
    await store.reorderRules(titles);
    await load();
  }

  Future<void> clearData(Iterable<String> titles) async {
    await store.clearRuleData(titles);
  }

  Future<void> moveManyToGroup(
    Iterable<String> titles,
    String group,
  ) async {
    await store.setRulesGroup(titles, group);
    await load();
  }

  Future<void> moveToGroupAndFollow(String title, String group) async {
    final sourceGroup = selectedGroup.value;
    await moveToGroup(title, group);
    _followMovedGroup(sourceGroup, group);
  }

  Future<void> moveManyToGroupAndFollow(
    Iterable<String> titles,
    String group,
  ) async {
    final sourceGroup = selectedGroup.value;
    await moveManyToGroup(titles, group);
    _followMovedGroup(sourceGroup, group);
  }

  void _followMovedGroup(String? sourceGroup, String targetGroup) {
    final normalizedTarget = HikerRuleStore.normalizeGroupName(targetGroup);
    if (normalizedTarget.isNotEmpty) {
      setGroup(normalizedTarget);
      return;
    }
    if (sourceGroup != null &&
        !store.allRules.any((candidate) => candidate.group == sourceGroup)) {
      setGroup(null);
    }
  }

  List<HikerRule> filteredRules(String query) {
    final normalized = query.trim().toLowerCase();
    final group = selectedGroup.value;
    final matched = rules
        .where((rule) {
          if (group != null && rule.group != group) return false;
          if (normalized.isEmpty) return true;
          return rule.title.toLowerCase().contains(normalized) ||
              rule.author.toLowerCase().contains(normalized) ||
              rule.group.toLowerCase().contains(normalized);
        })
        .toList(growable: false);
    if (group != null || normalized.isNotEmpty) return matched;
    return _orderedByGroup(matched);
  }

  List<HikerRule> _orderedByGroup(List<HikerRule> source) {
    final grouped = <HikerRule>[];
    for (final group in store.groups) {
      grouped.addAll(source.where((rule) => rule.group == group));
    }
    grouped.addAll(source.where((rule) => rule.group.trim().isEmpty));
    return List<HikerRule>.unmodifiable(grouped);
  }

  void setGroup(String? group) {
    final normalized = group == null
        ? null
        : HikerRuleStore.normalizeGroupName(group);
    selectedGroup.value =
        normalized != null && store.groups.contains(normalized)
        ? normalized
        : null;
  }

  Future<HikerImportResult> importClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      return const HikerImportResult(
        kind: HikerImportKind.unsupported,
        error: '剪贴板没有可识别的文本',
      );
    }
    final result = await importText(text);
    return result;
  }

  Future<HikerImportResult> importText(
    String text, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final result = await importService.importText(
      text,
      conflictPolicy: conflictPolicy,
    );
    if (result.success) {
      await load();
      followGroupOf(result.rules.isEmpty ? null : result.rules.first);
    }
    return result;
  }

  Future<HikerImportResult> importRules(
    Iterable<HikerRule> rules, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final result = await importService.importRules(
      rules,
      conflictPolicy: conflictPolicy,
    );
    if (result.success) {
      await load();
      followGroupOf(result.rules.isEmpty ? null : result.rules.first);
    }
    return result;
  }

  Future<HikerImportResult> importCloudEntries(
    Iterable<HikerCloudPasteEntry> entries, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final result = await importService.importCloudEntries(
      entries,
      conflictPolicy: conflictPolicy,
    );
    if (result.success) {
      await load();
      followGroupOf(result.rules.isEmpty ? null : result.rules.first);
    }
    return result;
  }

  Future<HikerImportResult> importUrl(
    String url, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final result = await importService.importExternalSource(
      url,
      conflictPolicy: conflictPolicy,
    );
    if (result.success) {
      await load();
      followGroupOf(result.rules.isEmpty ? null : result.rules.first);
    }
    return result;
  }

  void followGroupOf(HikerRule? rule) {
    if (rule == null) return;
    final group = HikerRuleStore.normalizeGroupName(rule.group);
    setGroup(group.isEmpty ? null : group);
  }
}
