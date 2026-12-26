import 'dart:io';

import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_legacy_file_repair.dart';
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

class HikerRuleTitleConflict implements Exception {
  const HikerRuleTitleConflict(this.title);

  final String title;

  @override
  String toString() => '小程序名称已存在：$title';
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

    final store = HikerRuleStore._(
      paths: paths,
      rulesBox: await openBox(HikerStorageKeys.rulesBox),
      groupsBox: await openBox(HikerStorageKeys.groupsBox),
      historyBox: await openBox(HikerStorageKeys.historyBox),
      favoritesBox: await openBox(HikerStorageKeys.favoritesBox),
      ticketsBox: await openBox(HikerStorageKeys.ticketsBox),
      subscriptionsBox: await openBox(HikerStorageKeys.subscriptionsBox),
      settingsBox: await openBox(HikerStorageKeys.settingsBox),
    );
    await store._repairLegacyGroupData();
    await HikerLegacyFileRepair.repair(paths);
    return store;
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

  List<String> get groupOrder {
    final raw = settingsBox.get(HikerStorageKeys.groupOrderKey);
    if (raw is! List) return const [];
    final values = <String>[];
    for (final value in raw) {
      final group = _normalizeGroup(value.toString());
      if (group.isNotEmpty && !values.contains(group)) values.add(group);
    }
    return values;
  }

  String? get lastUsedTitle {
    final value = settingsBox.get(HikerStorageKeys.lastUsedTitleKey);
    final title = value?.toString() ?? '';
    return title.isEmpty ? null : title;
  }

  String get developerName =>
      settingsBox.get(HikerStorageKeys.developerNameKey)?.toString() ?? '';

  Future<void> setDeveloperName(String value) {
    final name = value.trim();
    if (name.isEmpty) {
      return settingsBox.delete(HikerStorageKeys.developerNameKey);
    }
    return settingsBox.put(HikerStorageKeys.developerNameKey, name);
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
      final normalizedGroup = _normalizeGroup(source.group);
      final normalizedSource = normalizedGroup == source.group
          ? source
          : HikerRule(raw: {...source.raw, 'group': normalizedGroup});
      final originalTitle = normalizedSource.title;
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
            final preservedGroup = _normalizeGroup(existing.group);
            final saved = HikerRule(
              raw: {
                ...existing.raw,
                ...normalizedSource.raw,
                // 883 批量导入已有规则时先保留旧 group，再更新其余字段。
                'group': preservedGroup,
                'title': originalTitle,
              },
            );
            await rulesBox.put(originalTitle, saved.toJson());
            if (preservedGroup.isNotEmpty) {
              await _appendGroupOrder(preservedGroup);
            }
            await _removeEmptyGroups({preservedGroup, normalizedGroup});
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
              raw: {...normalizedSource.raw, 'title': title},
            );
            await rulesBox.put(title, saved.toJson());
            await _appendOrder(title);
            if (normalizedGroup.isNotEmpty) {
              await _appendGroupOrder(normalizedGroup);
            }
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

      await rulesBox.put(originalTitle, normalizedSource.toJson());
      await _appendOrder(originalTitle);
      if (normalizedGroup.isNotEmpty) await _appendGroupOrder(normalizedGroup);
      results.add(
        HikerRuleWriteResult(
          rule: normalizedSource,
          action: HikerRuleWriteAction.imported,
        ),
      );
    }
    return results;
  }

  Future<void> setLastUsedTitle(String title) =>
      settingsBox.put(HikerStorageKeys.lastUsedTitleKey, title);

  /// 记录一次用户主动打开小程序的时间，供海阔 `getLastRules` 复用。
  Future<void> markRuleUsed(String title) async {
    final current = rule(title);
    if (current == null) return;
    await rulesBox.put(
      title,
      HikerRule(
        raw: <String, dynamic>{
          ...current.raw,
          'lastUseTime': DateTime.now().millisecondsSinceEpoch,
        },
      ).toJson(),
    );
  }

  /// 与海阔 883 `getLastRules` 一致：排除主页，只返回使用过的规则，
  /// 按 `lastUseTime` 倒序。
  List<HikerRule> recentlyUsedRules({int count = 12}) {
    if (count <= 0) return const <HikerRule>[];
    const reserved = <String>{'我的主页', '我的首页'};
    final result =
        allRules
            .where(
              (rule) => !reserved.contains(rule.title) && rule.lastUseTime > 0,
            )
            .toList(growable: false)
          ..sort((a, b) => b.lastUseTime.compareTo(a.lastUseTime));
    return result.take(count).toList(growable: false);
  }

  /// 编辑页的统一保存入口。
  ///
  /// 保留旧规则未知字段；标题变化时同步迁移排序、收藏、历史、最近使用及
  /// rules/data/data2/libs 目录。任何一步失败都会尽量恢复到调用前状态。
  Future<HikerRule> saveDraft(
    HikerRuleDraft draft, {
    bool preserveGroupAndIcon = false,
    bool preserveTitleColor = false,
  }) async {
    final validation = HikerRuleValidator.validate(draft);
    if (!validation.valid) throw ArgumentError(validation.firstMessage);

    final oldTitle = draft.originalTitle;
    final oldRule = oldTitle == null ? null : rule(oldTitle);
    final nextTitle = draft.title.trim();
    if (nextTitle != oldTitle && rulesBox.containsKey(nextTitle)) {
      throw HikerRuleTitleConflict(nextTitle);
    }

    final oldOrder = [...ruleOrder];
    final oldGroupOrder = [...groupOrder];
    final oldLastUsed = lastUsedTitle;
    final wasFavorite = oldTitle != null && isFavorite(oldTitle);
    final oldHistory = oldTitle == null ? null : historyBox.get(oldTitle);
    final oldRaw = oldRule?.raw;
    var renamed = false;
    try {
      // A draft created from an import carries the incoming title as
      // originalTitle even though it is not in the store yet. Only rename a
      // persisted rule; otherwise imports whose source title has surrounding
      // spaces (trimmed on save) incorrectly report a title conflict.
      if (oldRule != null && oldTitle != null && nextTitle != oldTitle) {
        final success = await renameRule(oldTitle, nextTitle);
        if (!success) throw HikerRuleTitleConflict(nextTitle);
        renamed = true;
      }

      final mergedRaw = <String, dynamic>{
        ...?oldRaw,
        ...draft.raw,
        if (preserveGroupAndIcon && oldRaw != null) ...{
          'group': oldRaw['group'],
          'icon': oldRaw['icon'],
        },
        'title': nextTitle,
      };
      if (preserveTitleColor && oldRaw != null) {
        if (oldRaw.containsKey('titleColor')) {
          mergedRaw['titleColor'] = oldRaw['titleColor'];
        } else {
          mergedRaw.remove('titleColor');
        }
      }
      final mergedGroup = _normalizeGroup(
        mergedRaw['group']?.toString() ?? '',
      );
      mergedRaw['group'] = mergedGroup;
      final saved = HikerRule(raw: mergedRaw);
      await rulesBox.put(nextTitle, saved.toJson());
      if (oldRule == null && !ruleOrder.contains(nextTitle)) {
        await _appendOrder(nextTitle);
      }
      if (mergedGroup.isNotEmpty) await _appendGroupOrder(mergedGroup);
      await _removeEmptyGroups({_normalizeGroup(oldRule?.group ?? '')});
      return saved;
    } catch (_) {
      try {
        if (renamed && rulesBox.containsKey(nextTitle)) {
          await renameRule(nextTitle, oldTitle!);
        }
        if (oldTitle != null && oldRaw != null) {
          await rulesBox.put(oldTitle, oldRaw);
        } else if (oldRule == null) {
          await rulesBox.delete(nextTitle);
        }
        await settingsBox.put(HikerStorageKeys.ruleOrderKey, oldOrder);
        await settingsBox.put(
          HikerStorageKeys.groupOrderKey,
          oldGroupOrder,
        );
        if (oldLastUsed != null) {
          await setLastUsedTitle(oldLastUsed);
        } else {
          await settingsBox.delete(HikerStorageKeys.lastUsedTitleKey);
        }
        if (oldTitle != null) {
          await setFavorite(oldTitle, wasFavorite);
          if (oldHistory != null) {
            await historyBox.put(oldTitle, oldHistory);
          }
        }
      } catch (_) {
        // Best-effort rollback; the original exception remains the useful one.
      }
      rethrow;
    }
  }

  Future<void> deleteRule(String title) async {
    final previous = rule(title);
    await rulesBox.delete(title);
    await historyBox.delete(title);
    final order = ruleOrder.where((value) => value != title).toList();
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, order);
    if (previous != null) {
      await _removeEmptyGroups({previous.group});
    }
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
    final previousGroup = _normalizeGroup(current.group);
    final normalized = _normalizeGroup(group);
    await rulesBox.put(
      title,
      HikerRule(raw: {...current.raw, 'group': normalized}).toJson(),
    );
    if (normalized.isNotEmpty) await _appendGroupOrder(normalized);
    if (previousGroup.isNotEmpty && previousGroup != normalized) {
      await _removeEmptyGroups({previousGroup});
    }
  }

  Future<void> setRulesGroup(Iterable<String> titles, String group) async {
    final normalized = _normalizeGroup(group);
    final affected = <String>{};
    for (final title in titles.toSet()) {
      final current = rule(title);
      if (current == null) continue;
      final previous = _normalizeGroup(current.group);
      if (previous.isNotEmpty && previous != normalized) {
        affected.add(previous);
      }
      await rulesBox.put(
        title,
        HikerRule(raw: {...current.raw, 'group': normalized}).toJson(),
      );
    }
    if (normalized.isNotEmpty) await _appendGroupOrder(normalized);
    await _removeEmptyGroups(affected);
  }

  List<String> get groups {
    final values = _occupiedGroups();
    final order = groupOrder;
    final ordered = <String>[];
    for (final group in order) {
      if (values.remove(group)) ordered.add(group);
    }
    final remaining = values.toList()..sort();
    return ordered..addAll(remaining);
  }

  /// Groups are derived from rules. Keeping this safe no-op prevents legacy
  /// callers from creating an empty group.
  Future<bool> addGroup(String value) async => groups.contains(
    _normalizeGroup(value),
  );

  Future<void> setGroupOrder(Iterable<String> values) async {
    final available = _occupiedGroups();
    final ordered = <String>[];
    for (final value in values) {
      final group = _normalizeGroup(value);
      if (group.isNotEmpty && available.remove(group)) ordered.add(group);
    }
    ordered.addAll(available.toList()..sort());
    await settingsBox.put(HikerStorageKeys.groupOrderKey, ordered);
  }

  Future<bool> renameGroup(String oldName, String newName) async {
    final oldGroup = _normalizeGroup(oldName);
    final nextGroup = _normalizeGroup(newName);
    if (oldGroup.isEmpty || nextGroup.isEmpty || oldGroup == nextGroup) {
      return false;
    }
    final affected = allRules
        .where((rule) => _normalizeGroup(rule.group) == oldGroup)
        .toList(growable: false);
    if (affected.isEmpty) return false;
    for (final rule in affected) {
      await rulesBox.put(
        rule.title,
        HikerRule(raw: {...rule.raw, 'group': nextGroup}).toJson(),
      );
    }
    await _deleteGroupKeys({oldGroup});
    await _appendGroupOrder(nextGroup);
    await _removeEmptyGroups({oldGroup});
    return true;
  }

  Future<void> deleteGroup(String value) async {
    final group = _normalizeGroup(value);
    if (group.isEmpty) return;
    final affected = allRules
        .where((rule) => _normalizeGroup(rule.group) == group)
        .toList(growable: false);
    for (final rule in affected) {
      await rulesBox.put(
        rule.title,
        HikerRule(raw: {...rule.raw, 'group': ''}).toJson(),
      );
    }
    await _deleteGroupKeys({group});
    await setGroupOrder(groupOrder.where((entry) => entry != group));
  }

  Future<void> reorderRules(Iterable<String> orderedSubset) async {
    final titles = allRules.map((rule) => rule.title).toList();
    final requested = <String>[];
    final seen = <String>{};
    for (final title in orderedSubset) {
      if (titles.contains(title) && seen.add(title)) requested.add(title);
    }
    if (requested.isEmpty) return;
    final requestedSet = requested.toSet();
    final slots = <int>[
      for (var index = 0; index < titles.length; index++)
        if (requestedSet.contains(titles[index])) index,
    ];
    if (slots.length != requested.length) return;
    for (var index = 0; index < slots.length; index++) {
      titles[slots[index]] = requested[index];
    }
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, titles);
  }

  /// 将每条规则移到其所属分组的顶部，不跨越分组边界。
  Future<void> moveRulesToTop(Iterable<String> ruleTitles) async {
    await _moveRulesWithinGroups(ruleTitles, toBottom: false);
  }

  /// 将每条规则移到其所属分组的底部，保持“全部分类”的分组连续性。
  Future<void> moveRulesToBottom(Iterable<String> ruleTitles) async {
    await _moveRulesWithinGroups(ruleTitles, toBottom: true);
  }

  Future<void> deleteRules(
    Iterable<String> ruleTitles, {
    bool deleteDependencies = true,
  }) async {
    final titles = ruleTitles.toSet();
    final affectedGroups = <String>{
      for (final rule in allRules)
        if (titles.contains(rule.title)) _normalizeGroup(rule.group),
    };
    for (final title in titles) {
      await rulesBox.delete(title);
      await historyBox.delete(title);
      await favoritesBox.delete(title);
      await ticketsBox.delete(title);
      await subscriptionsBox.delete(title);
      if (deleteDependencies) {
        _deleteDirectory(paths.libsFor(title));
        _deleteDirectory(paths.dataFor(title));
        _deleteDirectory(paths.data2For(title));
        _deleteDirectory(paths.rulePackageFor(title));
      }
    }
    final order = ruleOrder
        .where((title) => !titles.contains(title))
        .toList(growable: false);
    await settingsBox.put(HikerStorageKeys.ruleOrderKey, order);
    if (titles.contains(lastUsedTitle)) {
      await settingsBox.delete(HikerStorageKeys.lastUsedTitleKey);
    }
    await _removeEmptyGroups(affectedGroups);
  }

  Future<void> clearRuleData(Iterable<String> ruleTitles) async {
    for (final title in ruleTitles.toSet()) {
      await historyBox.delete(title);
      await ticketsBox.delete(title);
      await subscriptionsBox.delete(title);
      _deleteDirectory(paths.dataFor(title));
      _deleteDirectory(paths.data2For(title));
    }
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

  Future<void> _moveRulesWithinGroups(
    Iterable<String> ruleTitles, {
    required bool toBottom,
  }) async {
    final selected = ruleTitles.toSet();
    if (selected.isEmpty) return;
    final groups = <String>[];
    for (final rule in allRules) {
      if (selected.contains(rule.title) && !groups.contains(rule.group)) {
        groups.add(rule.group);
      }
    }
    for (final group in groups) {
      final current = allRules;
      final selectedInGroup = current
          .where((rule) => rule.group == group && selected.contains(rule.title))
          .map((rule) => rule.title)
          .toList(growable: false);
      if (selectedInGroup.isEmpty) continue;
      final selectedInGroupSet = selectedInGroup.toSet();
      final sameGroup = current
          .where(
            (rule) =>
                rule.group == group && !selectedInGroupSet.contains(rule.title),
          )
          .map((rule) => rule.title)
          .toList(growable: false);
      final allTitles = current.map((rule) => rule.title).toList();
      final originalStart = allTitles.indexWhere(
        selectedInGroupSet.contains,
      );
      final remaining = allTitles
          .where((title) => !selectedInGroupSet.contains(title))
          .toList();
      final insertAt = sameGroup.isEmpty
          ? originalStart
          : toBottom
          ? remaining.indexOf(sameGroup.last) + 1
          : remaining.indexOf(sameGroup.first);
      remaining.insertAll(
        insertAt.clamp(0, remaining.length),
        selectedInGroup,
      );
      await settingsBox.put(HikerStorageKeys.ruleOrderKey, remaining);
    }
  }

  Future<void> _appendGroupOrder(String group) async {
    final order = [...groupOrder];
    if (order.contains(group)) return;
    order.add(group);
    await settingsBox.put(HikerStorageKeys.groupOrderKey, order);
  }

  static String _normalizeGroup(String value) {
    final normalized = value
        .trim()
        .replaceFirst(RegExp(r'^(?:类型|分组)\s*[：:]\s*'), '')
        .trim();
    return const {'全部', '全部分组'}.contains(normalized) ? '' : normalized;
  }

  static String normalizeGroupName(String value) => _normalizeGroup(value);

  Set<String> _occupiedGroups() => {
    for (final rule in allRules)
      if (_normalizeGroup(rule.group).isNotEmpty) _normalizeGroup(rule.group),
  };

  Future<void> _deleteGroupKeys(Set<String> groups) async {
    if (groups.isEmpty) return;
    final keys = [
      for (final key in groupsBox.keys)
        if (groups.contains(_normalizeGroup(key.toString()))) key,
    ];
    for (final key in keys) {
      await groupsBox.delete(key);
    }
  }

  Future<void> _removeEmptyGroups(Iterable<String> candidates) async {
    final affected = {
      for (final value in candidates)
        if (_normalizeGroup(value).isNotEmpty) _normalizeGroup(value),
    };
    if (affected.isEmpty) return;
    final occupied = _occupiedGroups();
    final empty = affected.where((group) => !occupied.contains(group)).toSet();
    if (empty.isEmpty) return;
    await _deleteGroupKeys(empty);
    final order = groupOrder.where((group) => !empty.contains(group)).toList();
    await settingsBox.put(HikerStorageKeys.groupOrderKey, order);
  }

  Future<void> _repairLegacyGroupData() async {
    for (final rule in allRules.toList(growable: false)) {
      final group = _normalizeGroup(rule.group);
      if (group == rule.group) continue;
      await rulesBox.put(
        rule.title,
        HikerRule(raw: {...rule.raw, 'group': group}).toJson(),
      );
    }

    final occupied = {
      for (final rule in allRules) _normalizeGroup(rule.group),
    };
    // groupsBox is legacy metadata. Rule.group is the only source of truth.
    await groupsBox.clear();

    final seen = <String>{};
    final order = <String>[];
    for (final value in groupOrder) {
      final group = _normalizeGroup(value);
      if (group.isEmpty || !occupied.contains(group) || !seen.add(group)) {
        continue;
      }
      order.add(group);
    }
    await settingsBox.put(HikerStorageKeys.groupOrderKey, order);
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

  static void _deleteDirectory(Directory directory) {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}
