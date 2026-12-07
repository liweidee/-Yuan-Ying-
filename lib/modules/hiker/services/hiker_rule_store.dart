import 'dart:io';

import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

enum HikerImportConflictPolicy { overwrite, skip, keepBoth }

enum HikerRuleWriteAction { imported, overwritten, renamed, skipped }

class HikerRuleWriteResult {
  const HikerRuleWriteResult({
    required this.rule,
    required this.action,
    this.previousTitle,
  });

  final HikerRule rule;
  final HikerRuleWriteAction action;
  final String? previousTitle;
}

class HikerRuleStore {
  HikerRuleStore._({
    required this.paths,
    required this.rulesBox,
    required this.groupsBox,
    required this.historyBox,
    required this.favoritesBox,
    required this.ticketsBox,
    required this.subscriptionsBox,
    required this.settingsBox,
  });

  final HikerPaths paths;
  final Box<dynamic> rulesBox;
  final Box<dynamic> groupsBox;
  final Box<dynamic> historyBox;
  final Box<dynamic> favoritesBox;
  final Box<dynamic> ticketsBox;
  final Box<dynamic> subscriptionsBox;
  final Box<dynamic> settingsBox;

  static Future<HikerRuleStore> open({Directory? root}) async {
    final paths = await HikerPaths.open(root: root);
    Future<Box<dynamic>> openBox(String name) async {
      if (Hive.isBoxOpen(name)) return Hive.box<dynamic>(name);
      return Hive.openBox<dynamic>(name);
    }

    return HikerRuleStore._(
      paths: paths,
      rulesBox: await openBox(HikerStorageKeys.rulesBox),
      groupsBox: await openBox(HikerStorageKeys.groupsBox),
      historyBox: await openBox(HikerStorageKeys.historyBox),
      favoritesBox: await openBox(HikerStorageKeys.favoritesBox),
      ticketsBox: await openBox(HikerStorageKeys.ticketsBox),
      subscriptionsBox: await openBox(HikerStorageKeys.subscriptionsBox),
      settingsBox: await openBox(HikerStorageKeys.settingsBox),
    );
  }

  List<HikerRule> get allRules {
    final order = ruleOrder;
    final byTitle = <String, HikerRule>{};
    for (final key in rulesBox.keys) {
      final value = rulesBox.get(key);
      final rule = HikerRule.tryParse(value);
      if (rule != null) byTitle[key.toString()] = rule;
    }
    final ordered = <HikerRule>[];
    for (final title in order) {
      final rule = byTitle.remove(title);
      if (rule != null) ordered.add(rule);
    }
    final remaining = byTitle.values.toList()
      ..sort((a, b) => a.title.compareTo(b.title));
    ordered.addAll(remaining);
    return ordered;
  }

  List<String> get ruleOrder {
    final raw = settingsBox.get(HikerStorageKeys.ruleOrderKey);
    if (raw is! List) return const [];
    return raw.map((value) => value.toString()).toList(growable: false);
  }

  String? get lastUsedTitle {
    final value = settingsBox.get(HikerStorageKeys.lastUsedTitleKey);
    final title = value?.toString() ?? '';
    return title.isEmpty ? null : title;
  }

  HikerRule? rule(String title) {
    return HikerRule.tryParse(rulesBox.get(title));
  }

  Future<List<HikerRuleWriteResult>> writeRules(
    Iterable<HikerRule> rules, {
    HikerImportConflictPolicy conflictPolicy =
        HikerImportConflictPolicy.overwrite,
  }) async {
    final results = <HikerRuleWriteResult>[];
    for (final source in rules) {
      final originalTitle = source.title;
      final existing = rule(originalTitle);
      if (existing != null) {
        switch (conflictPolicy) {
          case HikerImportConflictPolicy.skip:
            results.add(
              HikerRuleWriteResult(
                rule: existing,
                action: HikerRuleWriteAction.skipped,
              ),
            );
            continue;
          case HikerImportConflictPolicy.overwrite:
            final saved = HikerRule(
              raw: {
                ...existing.raw,
                ...source.raw,
                'title': originalTitle,
              },
            );
            await rulesBox.put(originalTitle, saved.toJson());
            results.add(
              HikerRuleWriteResult(
                rule: saved,
                action: HikerRuleWriteAction.overwritten,
                previousTitle: originalTitle,
              ),
            );
            continue;
          case HikerImportConflictPolicy.keepBoth:
            final title = _uniqueTitle(originalTitle);
            final saved = HikerRule(
              raw: {...source.raw, 'title': title},
            );
            await rulesBox.put(title, saved.toJson());
            await _appendOrder(title);
            results.add(
              HikerRuleWriteResult(
                rule: saved,
                action: HikerRuleWriteAction.renamed,
                previousTitle: originalTitle,
              ),
            );
            continue;
        }
      }

      await rulesBox.put(originalTitle, source.toJson());
      await _appendOrder(originalTitle);
      results.add(
        HikerRuleWriteResult(
          rule: source,
          action: HikerRuleWriteAction.imported,
        ),
      );
    }
    return results;
  }

  Future<void> setLastUsedTitle(String title) =>
      settingsBox.put(HikerStorageKeys.lastUsedTitleKey, title);

  Future<void> deleteRule(String title) async {
    await rulesBox.delete(title);
    await historyBox.delete(title);
    final order = ruleOrder.where((value) => value != title).toList();
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, order);
  }

  Future<bool> renameRule(String oldTitle, String newTitle) async {
    final normalized = newTitle.trim();
    if (normalized.isEmpty || oldTitle == normalized) return false;
    if (rulesBox.containsKey(normalized)) return false;
    final current = rule(oldTitle);
    if (current == null) return false;
    final renamed = HikerRule(raw: {...current.raw, 'title': normalized});
    await rulesBox.put(normalized, renamed.toJson());
    await rulesBox.delete(oldTitle);
    final order = ruleOrder
        .map((value) => value == oldTitle ? normalized : value)
        .toList(growable: false);
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, order);
    if (lastUsedTitle == oldTitle) await setLastUsedTitle(normalized);
    if (isFavorite(oldTitle)) {
      await setFavorite(oldTitle, false);
      await setFavorite(normalized, true);
    }
    final history = historyBox.get(oldTitle);
    if (history != null) {
      await historyBox.put(normalized, history);
      await historyBox.delete(oldTitle);
    }
    _moveDirectory(paths.libsFor(oldTitle), paths.libsFor(normalized));
    _moveDirectory(paths.dataFor(oldTitle), paths.dataFor(normalized));
    _moveDirectory(paths.data2For(oldTitle), paths.data2For(normalized));
    _moveDirectory(
      paths.rulePackageFor(oldTitle),
      paths.rulePackageFor(normalized),
    );
    return true;
  }

  Future<void> setRuleGroup(String title, String group) async {
    final current = rule(title);
    if (current == null) return;
    await rulesBox.put(
      title,
      HikerRule(raw: {...current.raw, 'group': group}).toJson(),
    );
    if (group.trim().isNotEmpty) await groupsBox.put(group, true);
  }

  List<String> get groups {
    final values = <String>{
      for (final key in groupsBox.keys) key.toString(),
      for (final rule in allRules)
        if (rule.group.trim().isNotEmpty) rule.group,
    }.toList();
    return values..sort();
  }

  Future<void> setFavorite(String title, bool favorite) async {
    if (favorite) {
      await favoritesBox.put(title, true);
    } else {
      await favoritesBox.delete(title);
    }
  }

  bool isFavorite(String title) => favoritesBox.get(title) == true;

  Box<dynamic> get history => historyBox;
  Box<dynamic> get subscriptions => subscriptionsBox;
  Box<dynamic> get tickets => ticketsBox;

  Future<void> _appendOrder(String title) async {
    final order = [...ruleOrder];
    if (order.contains(title)) return;
    order.add(title);
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, order);
  }

  String _uniqueTitle(String title) {
    var index = 2;
    var candidate = '$title ($index)';
    while (rulesBox.containsKey(candidate)) {
      index++;
      candidate = '$title ($index)';
    }
    return candidate;
  }

  void _moveDirectory(Directory source, Directory target) {
    if (!source.existsSync() || target.existsSync()) return;
    target.parent.createSync(recursive: true);
    source.renameSync(target.path);
  }
}
