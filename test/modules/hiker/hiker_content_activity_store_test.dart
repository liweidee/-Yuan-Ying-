import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';

void main() {
  late Directory temp;
  late HikerContentActivityStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_activity_');
    Hive.init(temp.path);
    store = await HikerContentActivityStore.open();
  });

  tearDown(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  HikerContentRecord record({
    String rule = '小程序A',
    String url = 'https://example.com/1',
    String title = '第一条',
    String group = '影视',
  }) {
    final now = DateTime(2026, 1, 1);
    return HikerContentRecord(
      ruleTitle: rule,
      ruleGroup: '影视',
      kind: HikerContentRecordKind.detailList,
      url: url,
      title: title,
      group: group,
      createdAt: now,
      updatedAt: now,
      lastViewedAt: now,
    );
  }

  test('历史去重并更新时间，不重复追加', () async {
    await store.recordHistory(record());
    await store.recordHistory(record());
    expect(store.history, hasLength(1));
    expect(store.history.single.url, 'https://example.com/1');
  });

  test('不同小程序相同 URL 不互相覆盖', () async {
    await store.recordHistory(record(rule: '小程序A'));
    await store.recordHistory(record(rule: '小程序B'));
    expect(store.history, hasLength(2));
    expect(
      store.queryHistory(ruleTitle: '小程序A').single.ruleTitle,
      '小程序A',
    );
    expect(
      store.queryHistory(ruleTitle: '小程序B').single.ruleTitle,
      '小程序B',
    );
  });

  test('收藏切换幂等并支持规则和分组过滤', () async {
    final a = record(rule: '小程序A', group: '影视');
    await store.saveCollection(a);
    await store.saveCollection(a);
    await store.saveCollection(record(rule: '小程序B', group: '工具'));
    expect(store.collections, hasLength(2));
    expect(store.queryCollections(ruleTitle: '小程序A'), hasLength(1));
    expect(store.queryCollections(group: '影视'), hasLength(1));

    expect(await store.toggleCollection(a), isFalse);
    expect(store.collections, hasLength(1));
  });

  test('海阔 collection fetch JSON 包含 picUrl 和过滤条件', () async {
    final item = record().copyWith(picUrl: 'https://example.com/p.jpg');
    await store.saveCollection(item);
    expect(store.hikerCollectionJson(), hasLength(1));
    expect(store.hikerCollectionJson().single['picUrl'], item.picUrl);
    expect(store.hikerCollectionJson(ruleTitle: '小程序A'), hasLength(1));
    expect(store.hikerCollectionJson(ruleTitle: '不存在'), isEmpty);
    expect(store.hikerCollectionJson(group: '影视'), hasLength(1));
  });

  test('规则改名迁移记录，删除标记失效', () async {
    await store.recordHistory(record());
    await store.saveCollection(record());
    await store.renameRule('小程序A', '小程序新版');
    expect(store.history.single.ruleTitle, '小程序新版');
    expect(store.collections.single.ruleTitle, '小程序新版');
    await store.markRuleDeleted('小程序新版');
    expect(store.history.single.extraData['ruleDeleted'], isTrue);
    expect(store.collections.single.extraData['ruleDeleted'], isTrue);
  });

  test('清空单规则不影响其他规则', () async {
    await store.saveCollection(record(rule: '小程序A'));
    await store.saveCollection(record(rule: '小程序B'));
    await store.clearCollections(ruleTitle: '小程序A');
    expect(store.collections.single.ruleTitle, '小程序B');
  });

  test('超长 @rule 内容地址使用定长键并可正常收藏', () async {
    final longUrl =
        'hiker://empty@rule=js:${List<String>.filled(80, 'setResult([])').join('+')}';
    final item = record(url: longUrl);
    expect(item.storageKey.length, lessThanOrEqualTo(255));
    await store.saveCollection(item);
    expect(store.collections, hasLength(1));
    expect(
      store.isCollected(
        ruleTitle: item.ruleTitle,
        kind: item.kind,
        url: item.url,
        title: item.title,
      ),
      isTrue,
    );
  });

  test('内容记录序列化保留空的最近访问时间', () {
    final now = DateTime(2026, 1, 1);
    final item = HikerContentRecord(
      ruleTitle: '小程序A',
      kind: HikerContentRecordKind.videoUrl,
      url: 'https://example.com/video',
      title: '视频',
      createdAt: now,
      updatedAt: now,
    );
    final restored = HikerContentRecord.tryParse(item.toMap());
    expect(restored, isNotNull);
    expect(restored!.lastViewedAt, isNull);
  });
}
