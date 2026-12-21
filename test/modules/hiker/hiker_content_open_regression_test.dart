import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/views/hiker_workspace_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late HikerRuleStore ruleStore;
  late HikerContentActivityStore activityStore;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_content_open_');
    Hive.init(temp.path);
    ruleStore = await HikerRuleStore.open(root: temp);
    activityStore = await HikerContentActivityStore.open();
  });

  tearDown(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('换线路刷新动作不会覆盖真实详情收藏记录', () async {
    const refreshAction =
        '#noLoading#@lazyRule=.js:(function(s,ix){putMyVar(\'curLine_\'+s,String(ix));'
        'refreshPage(false);return\'hiker://empty\';})(\'vod/detail?vodId=1\',1)';
    const rule = HikerRule(
      raw: {
        'title': '4K测试',
        'url': 'hiker://empty##fypage',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    final runtime = _RefreshActionRuntime(ruleStore, refreshAction);
    final controller = HikerContentController(
      rule,
      ruleStore,
      runtime: runtime,
      activityStore: activityStore,
    );

    await controller.openUrl(
      'https://example.com/vod/detail/1',
      itemTitle: '测试剧集',
    );
    expect(
      controller.currentContentRecord?.url,
      'https://example.com/vod/detail/1',
    );

    await controller.openItem(controller.items.first);
    expect(runtime.refreshCalls, 1);
    expect(controller.loadingOverlayEnabled.value, isFalse);
    expect(
      controller.currentContentRecord?.url,
      'https://example.com/vod/detail/1',
    );
    expect(controller.currentContentRecord?.title, '测试剧集');
    expect(
      HikerContentRecord.isNonRestorableActionUrl(
        controller.currentContentRecord!.url,
      ),
      isFalse,
    );

    await controller.toggleCurrentCollection();
    expect(activityStore.collections, hasLength(1));
    expect(
      activityStore.collections.single.url,
      'https://example.com/vod/detail/1',
    );
    expect(activityStore.collections.single.title, '测试剧集');
  });

  test('重新打开内容库会清理旧的换线路伪详情记录', () async {
    final now = DateTime(2026, 1, 1);
    final invalid = HikerContentRecord(
      ruleTitle: '4K影视',
      kind: HikerContentRecordKind.detailList,
      url:
          '@lazyRule=.js:(function(s,ix){putMyVar(\'curLine_\'+s,String(ix));'
          'refreshPage(false);return\'hiker://empty\';})(\'vod/detail\',1)',
      title: '快速4K',
      createdAt: now,
      updatedAt: now,
    );
    final valid = HikerContentRecord(
      ruleTitle: '4K河豚',
      kind: HikerContentRecordKind.detailList,
      url: 'https://example.com/detail/valid',
      title: '有效详情',
      createdAt: now,
      updatedAt: now,
    );
    await activityStore.saveCollection(invalid);
    await activityStore.saveCollection(valid);
    await activityStore.recordHistory(invalid);
    expect(activityStore.collections.map((record) => record.url), [
      'https://example.com/detail/valid',
    ]);
    expect(activityStore.history, isEmpty);

    await Hive.close();
    Hive.init(temp.path);
    final reopened = await HikerContentActivityStore.open();

    expect(reopened.collections.map((record) => record.url), [
      'https://example.com/detail/valid',
    ]);
    expect(reopened.history, isEmpty);
  });

  test('聚阅 X5 封面头图转换为全幅背景详情头', () async {
    const rule = HikerRule(
      raw: {
        'title': '封面头图测试',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    );
    final payload = {
      '片名': '小狸猫与小狐狸',
      '图片': 'https://img.example/cover.jpg',
      '年份': '2026',
      '类型': '日本动漫',
      '状态': '第12集',
    };
    final runtime = _DetailHeaderRuntime(
      ruleStore,
      '/storage/emulated/0/cache/juyue-rule-x5-v1.html?url='
      '${jsonEncode(payload)}&case={}',
    );
    final controller = HikerContentController(
      rule,
      ruleStore,
      runtime: runtime,
    );

    await controller.refreshPage();

    final header = controller.items.single;
    expect(header.colType, 'movie_1_vertical_pic_blur');
    expect(header.title, '小狸猫与小狐狸');
    expect(header.pic, 'https://img.example/cover.jpg');
    expect(header.desc, '2026\n日本动漫\n第12集');
    expect(header.extra.gradient, isTrue);
    expect(header.extra.nativeView?.kind, 'fullCoverDetailHeader');
    expect(header.extra.nativeView?.itemString('title'), '小狸猫与小狐狸');
    expect(
      header.extra.nativeView?.itemString('cover'),
      'https://img.example/cover.jpg',
    );
    expect(header.extra.nativeView?.item['metaItems'], [
      '2026',
      '日本动漫',
      '第12集',
    ]);
  });

  test('hiker://page 地址即使查询参数含图片后缀也进入二级页面', () async {
    const rule = HikerRule(
      raw: {
        'title': '哲风壁纸',
        'url': 'https://haowallpaper.com',
        'find_rule': 'js:setResult([])',
        'pages': [
          {
            'name': '壁纸大图',
            'path': 'zfDetail',
            'rule': 'js:setResult([])',
          },
        ],
      },
    );
    final runtime = _PageRouteRuntime(ruleStore);
    var galleryCalls = 0;
    final controller = HikerContentController(
      rule,
      ruleStore,
      runtime: runtime,
      galleryLauncher: (_, _) async {
        galleryCalls++;
      },
    );
    const item = HikerItem(
      raw: {
        'title': '4k侧颜壁纸',
        'url':
            'hiker://page/zfDetail?id=1'
            '&img=https%3A%2F%2Fimg.example%2Fall.webp'
            '&low=https%3A%2F%2Fimg.example%2Flow.webp'
            '&t=4k侧颜壁纸#noHistory#',
        'pic': 'https://img.example/thumb.webp',
        'col_type': 'pic_2_card',
      },
    );

    await controller.openItem(item);

    expect(galleryCalls, 0);
    expect(runtime.lastContext?.page?.path, 'zfDetail');
    expect(controller.pageRule?.path, 'zfDetail');
  });

  test('hiker://page 按 rule 参数执行目标小程序的子页面', () async {
    const hostRule = HikerRule(
      raw: {
        'title': '聚阅',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    );
    const targetRule = HikerRule(
      raw: {
        'title': '本地资源管理',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
        'pages': [
          {
            'name': '本地资源',
            'path': 'Main.view',
            'rule': 'js:setResult([])',
          },
        ],
      },
    );
    await ruleStore.writeRules(const [hostRule, targetRule]);
    final runtime = _PageRouteRuntime(ruleStore);
    final controller = HikerContentController(
      hostRule,
      ruleStore,
      runtime: runtime,
    );

    await controller.openUrl(
      'hiker://page/Main.view?rule=本地资源管理',
    );

    expect(runtime.lastContext?.rule.title, '本地资源管理');
    expect(runtime.lastContext?.page?.path, 'Main.view');
    expect(controller.pageRule?.path, 'Main.view');
  });

  test('专用口令直接把指定页面作为会话根路由，不先加载小程序首页', () async {
    const rule = HikerRule(
      raw: {
        'title': '聚阅',
        'url': 'hiker://empty##fypage',
        'find_rule': 'js:setResult([])',
        'pages': [
          {
            'name': '导入确认页',
            'path': 'importConfirm',
            'rule': 'js:setResult([])',
          },
        ],
      },
    );
    await ruleStore.writeRules(const [rule]);
    final runtime = _DelayedImportRuntime(ruleStore);
    final controller = HikerContentController(
      rule,
      ruleStore,
      runtime: runtime,
      initialImportHandoffUrl: 'hiker://page/importConfirm?rule=聚阅',
      initialImportHandoffTitle: '云口令导入',
    )..onInit();

    // 首帧就必须已经是专用确认页：不能先显示聚阅首页、普通 Tab 栏或加载
    // 中转态，否则用户会看到一次明显的错误跳转。
    expect(controller.pageRule?.path, 'importConfirm');
    expect(controller.isSecondaryPage, isTrue);
    expect(controller.isDedicatedImportRoot, isTrue);
    expect(hikerShouldDisposeSessionOnBack(controller), isTrue);
    expect(controller.title.value, '云口令导入');
    expect(controller.history, isEmpty);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(runtime.homeCalls, 0);
    expect(runtime.importCalls, 1);
    expect(controller.pageRule?.path, 'importConfirm');
    expect(controller.history, isEmpty);
    expect(controller.items.single.title, '导入确认');

    // 根确认页没有“原首页”可回；工作台会据此直接退出整个小程序。
    await controller.goBack();
    expect(controller.pageRule?.path, 'importConfirm');
    expect(controller.items.single.title, '导入确认');
  });

  test('正常进入小程序会话不会被当作专用口令临时根页', () {
    const rule = HikerRule(
      raw: {
        'title': '聚阅',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(rule, ruleStore);

    expect(controller.isDedicatedImportRoot, isFalse);
    expect(hikerShouldDisposeSessionOnBack(controller), isFalse);
  });

  test('已有缓存会话收到专用口令时重置为确认页根路由', () async {
    const rule = HikerRule(
      raw: {
        'title': '聚阅',
        'url': 'hiker://empty##fypage',
        'find_rule': 'js:setResult([])',
        'pages': [
          {
            'name': '导入确认页',
            'path': 'importConfirm',
            'rule': 'js:setResult([])',
          },
        ],
      },
    );
    await ruleStore.writeRules(const [rule]);
    final runtime = _DelayedImportRuntime(ruleStore);
    final controller = HikerContentController(
      rule,
      ruleStore,
      runtime: runtime,
    )..onInit();
    runtime.homeFinished.complete(
      const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '聚阅首页',
              'url': 'hiker://empty',
              'col_type': 'text_1',
            },
          ),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.items.single.title, '聚阅首页');

    await controller.openImportHandoffPage(
      'hiker://page/importConfirm?rule=聚阅',
    );

    expect(runtime.importCalls, 1);
    expect(controller.pageRule?.path, 'importConfirm');
    expect(controller.isDedicatedImportRoot, isTrue);
    expect(hikerShouldDisposeSessionOnBack(controller), isTrue);
    expect(controller.history, isEmpty);
    expect(controller.items.single.title, '导入确认');
    await controller.goBack();
    expect(controller.pageRule?.path, 'importConfirm');
    expect(controller.items.single.title, '导入确认');
  });
}

class _RefreshActionRuntime extends HikerRuntimeService {
  _RefreshActionRuntime(super.store, this.refreshAction);

  final String refreshAction;
  int detailCalls = 0;
  int refreshCalls = 0;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.eval) {
      refreshCalls++;
      return const HikerExecutionResult(
        rawResult: 'hiker://empty',
        refreshRequested: true,
      );
    }
    detailCalls++;
    return HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': '快速4K',
            'url': refreshAction,
            'col_type': 'scroll_button',
          },
        ),
        if (detailCalls > 1)
          const HikerItem(
            raw: {
              'title': '刷新后的剧集详情',
              'url': 'hiker://empty',
              'col_type': 'text_1',
            },
          ),
      ],
    );
  }
}

class _PageRouteRuntime extends HikerRuntimeService {
  _PageRouteRuntime(super.store);

  HikerExecutionContext? lastContext;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    lastContext = context;
    return const HikerExecutionResult(items: []);
  }
}

class _DetailHeaderRuntime extends HikerRuntimeService {
  _DetailHeaderRuntime(super.store, this.headerUrl);

  final String headerUrl;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    return HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': '',
            'url': headerUrl,
            'col_type': 'x5_webview_single',
          },
        ),
      ],
    );
  }
}

class _DelayedImportRuntime extends HikerRuntimeService {
  _DelayedImportRuntime(super.store);

  final Completer<HikerExecutionResult> homeFinished =
      Completer<HikerExecutionResult>();
  int homeCalls = 0;
  int importCalls = 0;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) {
    if (context.page?.path == 'importConfirm') {
      importCalls++;
      return Future.value(
        const HikerExecutionResult(
          items: [
            HikerItem(
              raw: {
                'title': '导入确认',
                'url': 'hiker://empty',
                'col_type': 'text_1',
              },
            ),
          ],
        ),
      );
    }
    homeCalls++;
    return homeFinished.future;
  }
}
