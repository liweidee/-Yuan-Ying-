import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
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
  final selectedTitle = RxnString();
  final selectedGroup = RxnString();
  final selectedType = RxnString();

  @override
  void onInit() {
    super.onInit();
    selectedTitle.value = store.lastUsedTitle;
    load();
  }

  Future<void> load() async {
    loading.value = true;
    try {
      rules.assignAll(store.allRules);
      if (selectedTitle.value == null ||
          !rules.any((rule) => rule.title == selectedTitle.value)) {
        selectedTitle.value = rules.isEmpty ? null : rules.first.title;
      }
      error.value = '';
    } catch (value) {
      error.value = value.toString();
    } finally {
      loading.value = false;
    }
  }

  Future<void> select(String title) async {
    selectedTitle.value = title;
    await store.setLastUsedTitle(title);
  }

  Future<bool> rename(String oldTitle, String newTitle) async {
    final renamed = await store.renameRule(oldTitle, newTitle);
    if (renamed) {
      if (selectedTitle.value == oldTitle) {
        selectedTitle.value = newTitle.trim();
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
    await store.deleteRule(title);
    await load();
  }

  List<HikerRule> filteredRules(String query) {
    final normalized = query.trim().toLowerCase();
    final group = selectedGroup.value;
    final type = selectedType.value;
    return rules
        .where((rule) {
          if (group != null && rule.group != group) return false;
          if (type != null && _typeBucket(rule.type) != type) return false;
          if (normalized.isEmpty) return true;
          return rule.title.toLowerCase().contains(normalized) ||
              rule.author.toLowerCase().contains(normalized) ||
              rule.group.toLowerCase().contains(normalized);
        })
        .toList(growable: false);
  }

  void setGroup(String? group) => selectedGroup.value = group;

  void setType(String? type) => selectedType.value = type;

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
    if (result.success) await load();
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
    if (result.success) await load();
    return result;
  }

  Future<HikerImportResult> importUrl(
    String url, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final result = await importService.importUrl(
      url,
      conflictPolicy: conflictPolicy,
    );
    if (result.success) await load();
    return result;
  }

  static String _typeBucket(String type) {
    switch (type.toLowerCase()) {
      case 'video':
        return '视频';
      case 'music':
      case 'audio':
        return '音乐';
      case 'read':
      case 'news':
        return '小说';
      case 'cartoon':
        return '漫画';
      case 'live':
        return '直播';
      case 'tool':
        return '工具';
      default:
        return '其他';
    }
  }
}
