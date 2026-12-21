import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/hiker_storage_keys.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

/// 海阔内容级历史/收藏的独立持久化层。
///
/// 不与规则级收藏、旧版 `hiker_history` 方框混用，避免语义变化导致旧数据
/// 被误迁移。
class HikerContentActivityStore extends GetxService {
  HikerContentActivityStore._(this._historyBox, this._collectionBox);

  static const int historyLimit = 300;

  final Box<dynamic> _historyBox;
  final Box<dynamic> _collectionBox;
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<HikerContentActivityStore> open() async {
    Future<Box<dynamic>> openBox(String name) async {
      if (Hive.isBoxOpen(name)) return Hive.box<dynamic>(name);
      return Hive.openBox<dynamic>(name);
    }

    final store = HikerContentActivityStore._(
      await openBox(HikerStorageKeys.contentHistoryBox),
      await openBox(HikerStorageKeys.contentCollectionBox),
    );
    await store._migrateStorageKeys();
    await store._pruneNonRestorableActions();
    return store;
  }

  Future<void> _migrateStorageKeys() async {
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      var changed = false;
      final pending = <String, HikerContentRecord>{};
      for (final key in box.keys.toList()) {
        final record = HikerContentRecord.tryParse(box.get(key));
        if (record == null) continue;
        final nextKey = record.storageKey;
        if (key.toString() == nextKey) continue;
        final existing = pending[nextKey];
        if (existing == null || record.updatedAt.isAfter(existing.updatedAt)) {
          pending[nextKey] = record;
        }
        await box.delete(key);
        changed = true;
      }
      for (final entry in pending.entries) {
        await box.put(entry.key, entry.value.toMap());
      }
      if (changed) await box.flush();
    }
  }

  Future<void> _pruneNonRestorableActions() async {
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      final invalidKeys = <dynamic>[];
      for (final key in box.keys.toList()) {
        final record = HikerContentRecord.tryParse(box.get(key));
        if (record != null &&
            HikerContentRecord.isNonRestorableActionUrl(record.url)) {
          invalidKeys.add(key);
        }
      }
      if (invalidKeys.isEmpty) continue;
      for (final key in invalidKeys) {
        await box.delete(key);
      }
      await box.flush();
      revision.value++;
    }
  }

  List<HikerContentRecord> get history => _read(_historyBox);

  List<HikerContentRecord> get collections => _read(_collectionBox);

  List<HikerContentRecord> queryHistory({
    String? ruleTitle,
    String? group,
    String query = '',
  }) {
    return _filter(
      history,
      ruleTitle: ruleTitle,
      group: group,
      query: query,
    );
  }

  List<HikerContentRecord> queryCollections({
    String? ruleTitle,
    String? group,
    String query = '',
  }) {
    return _filter(
      collections,
      ruleTitle: ruleTitle,
      group: group,
      query: query,
    );
  }

  HikerContentRecord? findCollection({
    required String ruleTitle,
    required HikerContentRecordKind kind,
    required String url,
    String title = '',
  }) {
    final candidate = HikerContentRecord(
      ruleTitle: ruleTitle,
      kind: kind,
      url: url,
      title: title,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    return HikerContentRecord.tryParse(
      _collectionBox.get(candidate.storageKey),
    );
  }

  bool isCollected({
    required String ruleTitle,
    required HikerContentRecordKind kind,
    required String url,
    String title = '',
  }) {
    return findCollection(
          ruleTitle: ruleTitle,
          kind: kind,
          url: url,
          title: title,
        ) !=
        null;
  }

  Future<void> recordHistory(HikerContentRecord record) async {
    final now = DateTime.now();
    final existing = HikerContentRecord.tryParse(
      _historyBox.get(record.storageKey),
    );
    final next = record.copyWith(
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      lastViewedAt: now,
    );
    await _historyBox.put(next.storageKey, next.toMap());
    await _trimHistory();
    await _historyBox.flush();
    revision.value++;
  }

  Future<void> saveCollection(HikerContentRecord record) async {
    final now = DateTime.now();
    final existing = HikerContentRecord.tryParse(
      _collectionBox.get(record.storageKey),
    );
    final next = record.copyWith(
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _collectionBox.put(next.storageKey, next.toMap());
    await _collectionBox.flush();
    revision.value++;
  }

  /// 旧记录补全页面标识后，将历史和收藏一起迁移到新的稳定键。
  Future<void> replaceRecord(
    HikerContentRecord previous,
    HikerContentRecord upgraded,
  ) async {
    if (previous.storageKey == upgraded.storageKey) return;
    var changed = false;
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      final oldKey = previous.storageKey;
      if (!box.containsKey(oldKey)) continue;
      final existing = HikerContentRecord.tryParse(box.get(oldKey));
      final migrated = existing == null
          ? upgraded
          : upgraded.copyWith(
              createdAt: existing.createdAt,
              updatedAt: existing.updatedAt,
              lastViewedAt: existing.lastViewedAt,
              picUrl: upgraded.picUrl.trim().isEmpty
                  ? existing.picUrl
                  : upgraded.picUrl,
            );
      await box.delete(oldKey);
      final targetKey = migrated.storageKey;
      final existingTarget = HikerContentRecord.tryParse(box.get(targetKey));
      if (existingTarget == null ||
          migrated.updatedAt.isAfter(existingTarget.updatedAt)) {
        await box.put(targetKey, migrated.toMap());
      }
      changed = true;
    }
    if (!changed) return;
    await _historyBox.flush();
    await _collectionBox.flush();
    revision.value++;
  }

  Future<bool> toggleCollection(HikerContentRecord record) async {
    final key = record.storageKey;
    if (_collectionBox.containsKey(key)) {
      await _collectionBox.delete(key);
      await _collectionBox.flush();
      revision.value++;
      return false;
    }
    await saveCollection(record);
    return true;
  }

  Future<void> removeHistory(String storageKey) async {
    await _historyBox.delete(storageKey);
    await _historyBox.flush();
    revision.value++;
  }

  Future<void> removeCollection(String storageKey) async {
    await _collectionBox.delete(storageKey);
    await _collectionBox.flush();
    revision.value++;
  }

  Future<void> clearHistory({String? ruleTitle}) async {
    await _removeWhere(
      _historyBox,
      ruleTitle == null
          ? (_) => true
          : (record) => record.ruleTitle == ruleTitle,
    );
  }

  Future<void> clearCollections({String? ruleTitle}) async {
    await _removeWhere(
      _collectionBox,
      ruleTitle == null
          ? (_) => true
          : (record) => record.ruleTitle == ruleTitle,
    );
  }

  /// 规则改名时同步迁移内容记录，保持历史/收藏归属不变。
  Future<void> renameRule(String oldTitle, String newTitle) async {
    if (oldTitle.trim().isEmpty ||
        newTitle.trim().isEmpty ||
        oldTitle == newTitle) {
      return;
    }
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      final records = <HikerContentRecord>[];
      for (final key in box.keys.toList()) {
        final record = HikerContentRecord.tryParse(box.get(key));
        if (record != null && record.ruleTitle == oldTitle) {
          records.add(record);
        }
      }
      for (final record in records) {
        await box.delete(record.storageKey);
        final renamed = record.copyWith(
          ruleTitle: newTitle,
          ruleSnapshot: <String, dynamic>{
            ...record.ruleSnapshot,
            'title': newTitle,
          },
        );
        await box.put(renamed.storageKey, renamed.toMap());
      }
      if (records.isNotEmpty) await box.flush();
    }
    revision.value++;
  }

  /// 删除规则后保留记录快照，并标记为失效来源；若重新导入同名规则可继续使用。
  Future<void> markRuleDeleted(String ruleTitle) async {
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      var changed = false;
      for (final key in box.keys.toList()) {
        final record = HikerContentRecord.tryParse(box.get(key));
        if (record == null || record.ruleTitle != ruleTitle) continue;
        final marked = record.copyWith(
          extraData: <String, dynamic>{
            ...record.extraData,
            'ruleDeleted': true,
          },
        );
        await box.put(key.toString(), marked.toMap());
        changed = true;
      }
      if (changed) await box.flush();
    }
    revision.value++;
  }

  /// 后台或其他变化后规则重新出现时清除失效标记。
  Future<void> markRuleAvailable(String ruleTitle) async {
    for (final box in <Box<dynamic>>[_historyBox, _collectionBox]) {
      var changed = false;
      for (final key in box.keys.toList()) {
        final record = HikerContentRecord.tryParse(box.get(key));
        if (record == null || record.ruleTitle != ruleTitle) continue;
        if (record.extraData['ruleDeleted'] != true) continue;
        final extra = <String, dynamic>{...record.extraData}
          ..remove('ruleDeleted');
        await box.put(
          key.toString(),
          record.copyWith(extraData: extra).toMap(),
        );
        changed = true;
      }
      if (changed) await box.flush();
    }
    revision.value++;
  }

  /// 提供给 Hiker 主题 JS 的 `fetch("hiker://collection")` 数据。
  List<Map<String, dynamic>> hikerCollectionJson({
    String? ruleTitle,
    String? group,
  }) {
    return <Map<String, dynamic>>[
      for (final record in queryCollections(
        ruleTitle: ruleTitle,
        group: group,
      ))
        record.toHikerJson(),
    ];
  }

  List<Map<String, dynamic>> hikerHistoryJson({
    String? ruleTitle,
    String? group,
  }) {
    return <Map<String, dynamic>>[
      for (final record in queryHistory(
        ruleTitle: ruleTitle,
        group: group,
      ))
        record.toHikerJson(),
    ];
  }

  static HikerContentRecord fromRule({
    required HikerRule rule,
    required HikerContentRecordKind kind,
    required String url,
    required String title,
    String picUrl = '',
    Map<String, dynamic> params = const <String, dynamic>{},
    String videoUrl = '',
    Map<String, dynamic> extraData = const <String, dynamic>{},
  }) {
    final now = DateTime.now();
    return HikerContentRecord(
      ruleTitle: rule.title,
      ruleGroup: rule.group,
      ruleBaseUrl: rule.url,
      ruleSnapshot: rule.raw,
      kind: kind,
      url: url,
      title: title,
      picUrl: picUrl,
      group: rule.group,
      params: params,
      videoUrl: videoUrl,
      extraData: extraData,
      createdAt: now,
      updatedAt: now,
      lastViewedAt: kind == HikerContentRecordKind.videoUrl ? null : now,
    );
  }

  List<HikerContentRecord> _read(Box<dynamic> box) {
    final result = <HikerContentRecord>[];
    for (final key in box.keys) {
      final record = HikerContentRecord.tryParse(box.get(key));
      if (record == null ||
          HikerContentRecord.isNonRestorableActionUrl(record.url)) {
        continue;
      }
      result.add(record);
    }
    result.sort((a, b) {
      final aTime = a.lastViewedAt ?? a.updatedAt;
      final bTime = b.lastViewedAt ?? b.updatedAt;
      return bTime.compareTo(aTime);
    });
    return result;
  }

  List<HikerContentRecord> _filter(
    List<HikerContentRecord> source, {
    String? ruleTitle,
    String? group,
    String query = '',
  }) {
    final rule = ruleTitle?.trim() ?? '';
    final targetGroup = group?.trim() ?? '';
    final keyword = query.trim().toLowerCase();
    return source
        .where((record) {
          if (rule.isNotEmpty && record.ruleTitle != rule) return false;
          if (targetGroup.isNotEmpty && record.displayGroup != targetGroup) {
            return false;
          }
          if (keyword.isEmpty) return true;
          return record.title.toLowerCase().contains(keyword) ||
              record.url.toLowerCase().contains(keyword) ||
              record.ruleTitle.toLowerCase().contains(keyword);
        })
        .toList(growable: false);
  }

  Future<void> _trimHistory() async {
    final records = history;
    if (records.length <= historyLimit) return;
    for (final record in records.skip(historyLimit)) {
      await _historyBox.delete(record.storageKey);
    }
  }

  Future<void> _removeWhere(
    Box<dynamic> box,
    bool Function(HikerContentRecord record) predicate,
  ) async {
    var changed = false;
    for (final key in box.keys.toList()) {
      final record = HikerContentRecord.tryParse(box.get(key));
      if (record != null && predicate(record)) {
        await box.delete(key);
        changed = true;
      }
    }
    if (changed) revision.value++;
    if (changed) await box.flush();
  }
}
