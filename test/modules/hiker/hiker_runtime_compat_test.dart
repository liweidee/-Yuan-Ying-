import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_content_record.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_builtin_image_catalog.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_style_tokens.dart';

void main() {
  late Directory temp;
  late HikerRuleStore store;
  late HikerContentActivityStore activityStore;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('hiker_runtime_compat_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    activityStore = await HikerContentActivityStore.open();
  });

  tearDownAll(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('含 fypage 的 @rule 卡片优先执行内联规则', () async {
    const inlineRule = 'js:setResult([])';
    const rule = HikerRule(
      raw: {
        'title': '片单子页面',
        'url': r'hiker://empty$page{fypage}/#/推荐#noHistory#',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:erji()',
      },
    );
    final runtime = _CaptureRuntime(store);
    final controller = HikerContentController(
      rule,
      store,
      runtime: runtime,
    );

    await controller.openUrl(
      r'hiker://empty$page{fypage}/#/推荐#noHistory#@rule='
      '$inlineRule',
    );

    expect(runtime.lastContext?.type, HikerExecutionType.detail);
    expect(runtime.lastContext?.rule.raw['detail_find_rule'], inlineRule);
    expect(runtime.lastContext?.url, contains(r'$page{fypage}'));
  });

  test('hiker://page 页面继承点击项 extra 作为 MY_PARAMS', () async {
    final rule = HikerRule(
      raw: <String, dynamic>{
        'title': 'dm盒子文档探针',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
        'pages': jsonEncode(<Map<String, String>>[
          <String, String>{
            'name': '文档展示',
            'path': 'doc',
            'rule': 'js:setResult([])',
          },
        ]),
      },
    );
    await store.writeRules([rule]);
    final runtime = _CaptureRuntime(store);
    final controller = HikerContentController(rule, store, runtime: runtime);

    await controller.openUrl(
      'hiker://page/doc#immersiveTheme#',
      itemParams: const <String, dynamic>{'docType': 'help'},
    );

    expect(runtime.lastContext?.page?.path, 'doc');
    expect(runtime.lastContext?.params['docType'], 'help');
  });

  test('hiker://page 页面按 883 读取 URL 查询参数与完整页面地址', () async {
    const targetUrl = 'https://hongguoduanju.com/player/7671966197985856536';
    final rule = HikerRule(
      raw: <String, dynamic>{
        'title': '红果畅看',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
        'pages': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'name': '详情',
            'path': 'detail',
            'rule': 'js:setResult([])',
            'params': <String, String>{'id': '页面编辑器的默认值'},
          },
        ]),
      },
    );
    await store.writeRules([rule]);
    final runtime = _CaptureRuntime(store);
    final controller = HikerContentController(rule, store, runtime: runtime);
    const pageUrl =
        'hiker://page/detail?rule=红果畅看&id=https%3A%2F%2Fhongguoduanju.com'
        '%2Fplayer%2F7671966197985856536#immersiveTheme#';

    await controller.openUrl(
      pageUrl,
      pageUrl: 'hiker://empty',
      itemParams: const <String, dynamic>{},
    );

    expect(runtime.lastContext?.page?.path, 'detail');
    expect(runtime.lastContext?.params['rule'], '红果畅看');
    expect(runtime.lastContext?.params['id'], targetUrl);
    // 883 的临时规则 URL 是完整 page URL；历史恢复即使带着 ruleBaseUrl，
    // 也不能把父规则首页误塞给 MY_URL。
    expect(
      runtime.lastContext?.url,
      pageUrl.replaceFirst('#immersiveTheme#', ''),
    );
  });

  test('从历史或收藏恢复 page 详情时仍使用页面协议参数', () async {
    const rule = HikerRule(
      raw: <String, dynamic>{
        'title': '红果畅看',
        'url': 'https://example.com/rule-home',
        'find_rule': 'js:setResult([])',
        'pages': <Map<String, String>>[
          <String, String>{
            'name': '详情',
            'path': 'detail',
            'rule': 'js:setResult([])',
          },
        ],
      },
    );
    await store.writeRules(const [rule]);
    final runtime = _CaptureRuntime(store);
    final controller = HikerContentController(rule, store, runtime: runtime);
    final now = DateTime(2026, 12, 21);
    final record = HikerContentRecord(
      ruleTitle: rule.title,
      ruleBaseUrl: rule.url,
      kind: HikerContentRecordKind.detailList,
      url:
          'hiker://page/detail?rule=红果畅看&id=7671966197985856536'
          '#immersiveTheme#',
      title: '红果详情',
      createdAt: now,
      updatedAt: now,
    );

    await controller.openContentRecord(record);

    expect(runtime.lastContext?.page?.path, 'detail');
    expect(runtime.lastContext?.params['id'], '7671966197985856536');
    expect(
      runtime.lastContext?.url,
      'hiker://page/detail?rule=红果畅看&id=7671966197985856536',
    );
    expect(runtime.lastContext?.url, isNot(rule.url));
  });

  test('复制页面链接保留完整的海阔页面标识', () {
    const rule = HikerRule(
      raw: {
        'title': '标识复制',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(rule, store);
    const source =
        'https://example.com/detail/1#immersiveTheme##autoCache##gameTheme#';
    controller
      ..currentUrl = 'https://example.com/detail/1'
      ..pageFlags.value = HikerUrlFlags.parse(source);

    expect(controller.copyablePageUrl, source);
  });

  test('详情标题显示前去掉海阔 HTML 标签，原始页面标识仍可复制', () {
    const rule = HikerRule(
      raw: {
        'title': '河豚小程序',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(rule, store);
    controller.title.value = '“”<small>灵魂巡逻队\n未知</small>';

    expect(controller.displayTitle, '灵魂巡逻队 未知');
    expect(controller.title.value, contains('<small>'));
  });

  test('导航清理成对井号标识，但收藏中的完整地址保持不变', () {
    const source = 'https://example.com/detail/7#关键字#?from=search#noCache#';
    final flags = HikerUrlFlags.parse(source);
    final record = HikerContentRecord(
      ruleTitle: '标识测试',
      kind: HikerContentRecordKind.webView,
      url: source,
      title: '测试',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    expect(flags.cleanUrl, 'https://example.com/detail/7?from=search');
    expect(flags.tags, containsAll(<String>['#关键字#', '#noCache#']));
    expect(record.url, source);
  });

  test('网站首页按海阔规则从地址提取网站根域', () {
    expect(
      HikerUrlCodec.websiteHomeUrl(
        'https://www.sypfjy.com/voddetail/148846.html?from=list',
      ),
      'https://www.sypfjy.com',
    );
    expect(
      HikerUrlCodec.websiteHomeUrl(
        'hiker://empty##https://example.com/list/fypage',
      ),
      'https://example.com',
    );
    expect(
      HikerUrlCodec.websiteHomeUrl(
        'webRule://https://sub.example.com:8443/detail@js:let x=1',
      ),
      'https://sub.example.com:8443',
    );
    expect(HikerUrlCodec.websiteHomeUrl('hiker://empty##fypage'), isNull);
  });

  test('@lazyRule 原地修改线路和剧集后保持当前详情页', () async {
    await activityStore.clearHistory();
    await activityStore.clearCollections();
    const rule = HikerRule(
      raw: {
        'title': 'JYS式线路切换',
        'url': 'hiker://empty##fypage',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': r'js:$.require("erji")',
      },
    );
    final runtime = _LazyMutationRuntime(store);
    final controller = HikerContentController(
      rule,
      store,
      runtime: runtime,
      activityStore: activityStore,
    );

    await controller.openUrl(
      'hiker://empty148846#immersiveTheme##gameTheme##autoCache#'
      '@rule=js:\$.require("erji")',
      itemTitle: '隐瞒之事',
    );
    expect(await controller.toggleCurrentCollection(), isTrue);
    final detailRecord = controller.currentContentRecord!;
    final historyBefore = activityStore.history.toList();
    final line = controller.items.firstWhere(
      (item) => item.extra.id == 'lineA',
    );
    await controller.openItem(line);

    expect(runtime.lazyContext?.currentItems, hasLength(4));
    expect(
      controller.items.map((item) => item.title),
      ['倒序', '““线路A””', '1', ''],
    );
    expect(controller.items.any((item) => item.extra.id == 'old'), isFalse);
    expect(controller.currentUrl, 'hiker://empty148846');
    expect(controller.lastActionTarget.value, isEmpty);
    expect(controller.lastActionError.value, isEmpty);
    expect(controller.history, isEmpty);
    expect(controller.pageFlags.value?.gameTheme, isTrue);
    expect(controller.isCurrentContentCollected.value, isTrue);
    expect(controller.currentContentRecord?.url, detailRecord.url);
    expect(controller.currentContentRecord?.title, '隐瞒之事');
    expect(activityStore.collections.single.url, detailRecord.url);
    expect(
      activityStore.history.map((record) => record.identity),
      historyBefore.map((record) => record.identity),
    );
  });

  test('沉浸式详情记录保存完整标识，旧收藏可恢复并迁移到同一记录', () async {
    await activityStore.clearHistory();
    await activityStore.clearCollections();
    final snapshot = <String, dynamic>{
      'title': '沉浸式收藏恢复测试',
      'url': 'hiker://empty##fypage',
      'find_rule': 'js:setResult([])',
      'detail_find_rule': '',
      'pages': jsonEncode([
        {
          'path': 'hs',
          'rule':
              'setResult([{url:"hiker://empty"+id+'
              '\'#immersiveTheme##gameTheme##autoCache#@rule=js:\$.require("erji")\'}])',
        },
      ]),
    };
    final rule = HikerRule(raw: snapshot);
    final controller = HikerContentController(
      rule,
      store,
      runtime: _CaptureRuntime(store),
      activityStore: activityStore,
    );
    const oldUrl = 'hiker://empty148846@rule=js:\$.require("erji")';
    const restoredUrl =
        'hiker://empty148846#immersiveTheme##gameTheme##autoCache#'
        '@rule=js:\$.require("erji")';
    final legacy = HikerContentRecord(
      ruleTitle: rule.title,
      ruleGroup: rule.group,
      ruleBaseUrl: rule.url,
      ruleSnapshot: snapshot,
      kind: HikerContentRecordKind.detailList,
      url: oldUrl,
      title: '隐瞒之事',
      picUrl: 'https://img.example/cover.jpg',
      group: rule.group,
      params: const {'vid': '148846'},
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 2),
    );
    expect(legacy.restorableUrl, restoredUrl);
    await activityStore.saveCollection(legacy);
    await activityStore.recordHistory(legacy);

    await controller.openContentRecord(legacy);

    expect(controller.error.value, isEmpty);
    expect(controller.pageFlags.value?.immersiveTheme, isTrue);
    expect(controller.pageFlags.value?.gameTheme, isTrue);
    expect(controller.currentContentRecord?.url, restoredUrl);
    expect(controller.hasCurrentContent.value, isTrue);
    expect(controller.isCurrentContentCollected.value, isTrue);
    expect(activityStore.collections.single.url, restoredUrl);
    expect(activityStore.history.single.url, restoredUrl);
    expect(controller.currentUrl, 'hiker://empty148846');
  });

  test('旧动态详情记录可从规则脚本参数中恢复封面地址', () {
    final record = HikerContentRecord(
      ruleTitle: '4K河豚',
      kind: HikerContentRecordKind.detailList,
      url:
          'hiker://empty#page=fypageautoCache#@rule=js:erji("vod/detail?id=7","21","名称","http://img.test.com/cover.webp")',
      title: '名称',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    expect(record.displayCoverUrl, 'http://img.test.com/cover.webp');
  });

  test('详情访问记录内容历史、遵守 noHistory 并支持内容收藏', () async {
    await activityStore.clearHistory();
    await activityStore.clearCollections();
    const rule = HikerRule(
      raw: {
        'title': '记录测试',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(
      rule,
      store,
      runtime: _CaptureRuntime(store),
      activityStore: activityStore,
    );

    await controller.openUrl(
      'https://example.com/detail/1',
      itemTitle: '第一条详情',
      itemParams: const {'id': 1},
    );
    final duplicateController = HikerContentController(
      rule,
      store,
      runtime: _CaptureRuntime(store),
      activityStore: activityStore,
    );
    await duplicateController.openUrl(
      'https://example.com/detail/1',
      itemTitle: '第一条详情',
      itemParams: const {'id': 1},
    );
    expect(activityStore.history, hasLength(1));
    expect(activityStore.history.single.ruleTitle, '记录测试');
    expect(activityStore.history.single.title, '第一条详情');

    // 历史/收藏重新进入具体内容时会打开新的内容会话；普通二级页里的 HTTP
    // 链接则留在当前会话并进入 WebView，不再二次套用 detail_find_rule。
    final noHistoryController = HikerContentController(
      rule,
      store,
      runtime: _CaptureRuntime(store),
      activityStore: activityStore,
    );
    await noHistoryController.openUrl(
      'https://example.com/detail/2#noHistory#',
      itemTitle: '不记录',
    );
    expect(activityStore.history, hasLength(1));

    final inlineController = HikerContentController(
      rule,
      store,
      runtime: _CaptureRuntime(store),
      activityStore: activityStore,
    );
    await inlineController.openUrl(
      'hiker://empty@rule=js:setResult([])',
      itemTitle: '内联规则详情',
    );
    final inlineRecord = activityStore.history.firstWhere(
      (item) => item.title == '内联规则详情',
    );
    expect(inlineRecord.url, contains('@rule='));

    expect(await inlineController.toggleCurrentCollection(), isTrue);
    expect(activityStore.collections, hasLength(1));
    expect(await inlineController.toggleCurrentCollection(), isFalse);
    expect(activityStore.collections, isEmpty);
  });

  testWidgets('图片加载前始终显示海阔式占位背景', (tester) async {
    const item = HikerItem(
      raw: {
        'title': '加载中的图片',
        'url': 'hiker://empty',
        'img': 'https://example.com/loading.jpg',
        'col_type': 'card_pic_1',
      },
    );

    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(dark),
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: const Scaffold(
            body: HikerListRenderer(
              items: [item],
              onOpen: _noopItem,
              onInput: _noopInput,
              onLoadMore: _noop,
              onLongAction: _noopLongAction,
              onOpenUrl: _noopUrl,
              onWebPlayback: _noopPayload,
              onWebRule: _noopPayload,
            ),
          ),
        ),
      );
      await tester.pump();

      final placeholder = find.byKey(
        const ValueKey('hiker-image-placeholder'),
      );
      final tile = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: placeholder,
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = tile.decoration as BoxDecoration;
      expect(
        decoration.color,
        dark
            ? HikerStyleTokens.darkLineBlank
            : HikerStyleTokens.imagePlaceholder,
      );
      expect(decoration.borderRadius, BorderRadius.circular(6));
    }
  });

  testWidgets('icon_2 加载前及失败时显示海阔 icon_load_failed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: [
              HikerItem(
                raw: {
                  'title': '推荐',
                  'url': 'hiker://empty',
                  'img': 'https://example.com/missing-icon.png',
                  'col_type': 'icon_2',
                },
              ),
            ],
            onOpen: _noopItem,
            onInput: _noopInput,
            onLoadMore: _noop,
            onLongAction: _noopLongAction,
            onOpenUrl: _noopUrl,
            onWebPlayback: _noopPayload,
            onWebRule: _noopPayload,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('hiker-icon-load-failed-placeholder')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.image_outlined), findsNothing);
  });

  testWidgets('标准图标占位显示标题首字，内置未知图标使用海阔资源', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: [
              HikerItem(
                raw: {
                  'title': '分类',
                  'url': 'hiker://empty',
                  'img': 'https://example.com/missing-icon.png',
                  'col_type': 'icon_4',
                },
              ),
              HikerItem(
                raw: {
                  'title': '未知',
                  'url': 'hiker://empty',
                  'img': 'hiker://images/icon_unknown',
                  'col_type': 'icon_4',
                },
              ),
            ],
            onOpen: _noopItem,
            onInput: _noopInput,
            onLoadMore: _noop,
            onLongAction: _noopLongAction,
            onOpenUrl: _noopUrl,
            onWebPlayback: _noopPayload,
            onWebRule: _noopPayload,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('F'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-builtin-svg-icon_unknown')),
      findsOneWidget,
    );
  });

  testWidgets('图标失败后保持尺寸并切换海阔彩色占位', (tester) async {
    HikerImageRequestCache.resetDiskCacheForTesting();
    HikerImageRequestCache.loaderOverride = (_, _) async => null;
    addTearDown(HikerImageRequestCache.resetDiskCacheForTesting);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: [
              HikerItem(
                raw: {
                  'title': '剧照',
                  'url': 'hiker://empty',
                  'img': 'https://example.com/missing-1.png',
                  'col_type': 'icon_round_small_4',
                },
              ),
              HikerItem(
                raw: {
                  'title': '短评',
                  'url': 'hiker://empty',
                  'img': 'https://example.com/missing-2.png',
                  'col_type': 'icon_round_small_4',
                },
              ),
            ],
            onOpen: _noopItem,
            onInput: _noopInput,
            onLoadMore: _noop,
            onLongAction: _noopLongAction,
            onOpenUrl: _noopUrl,
            onWebPlayback: _noopPayload,
            onWebRule: _noopPayload,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final placeholders = find.byKey(
      const ValueKey('hiker-image-placeholder'),
    );
    expect(placeholders, findsNWidgets(2));
    for (final element in placeholders.evaluate()) {
      expect(tester.getSize(find.byWidget(element.widget)), const Size(32, 32));
    }
    expect(find.text('J'), findsOneWidget);
    expect(find.text('D'), findsOneWidget);
    final colors = tester
        .widgetList<DecoratedBox>(
          find.byKey(const ValueKey('hiker-image-error-background')),
        )
        .map((box) => (box.decoration as BoxDecoration).color)
        .toList();
    expect(
      colors,
      containsAll(<Color>[
        HikerStyleTokens.imageFailurePlaceholders[0],
        HikerStyleTokens.imageFailurePlaceholders[1],
      ]),
    );
  });

  testWidgets('178 个海阔内置图片地址均已移植且可解码', (tester) async {
    const assets = HikerBuiltinImageCatalog.assets;
    expect(assets, hasLength(178));

    final svgAssets = <String>[];
    var rasterCount = 0;
    for (final entry in assets.entries) {
      final data = await rootBundle.load(entry.value);
      expect(data.lengthInBytes, greaterThan(0), reason: entry.key);
      if (entry.value.endsWith('.svg')) {
        svgAssets.add(entry.value);
      } else {
        rasterCount++;
      }
    }
    expect(svgAssets, hasLength(126));
    expect(rasterCount, 52);

    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: Wrap(
            children: [
              for (final path in svgAssets)
                SvgPicture.asset(path, width: 16, height: 16),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _CaptureRuntime extends HikerRuntimeService {
  _CaptureRuntime(super.store);

  HikerExecutionContext? lastContext;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    lastContext = context;
    return const HikerExecutionResult(
      rawResult: {'data': []},
      items: [],
    );
  }
}

class _LazyMutationRuntime extends HikerRuntimeService {
  _LazyMutationRuntime(super.store);

  HikerExecutionContext? lazyContext;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.eval) {
      lazyContext = context;
      final updated = [
        for (final raw in context.currentItems)
          <String, dynamic>{
            ...raw,
            'extra': <String, dynamic>{
              ...?(raw['extra'] is Map
                  ? (raw['extra'] as Map).map(
                      (key, value) => MapEntry(key.toString(), value),
                    )
                  : null),
            },
          },
      ];
      for (final item in updated) {
        final id = (item['extra'] as Map)['id'];
        if (id == 'sort') item['title'] = '倒序';
        if (id == 'lineA') item['title'] = '““线路A””';
      }
      updated.removeWhere(
        (item) => ((item['extra'] as Map)['cls']?.toString() ?? '') == 'jz_选集',
      );
      final footer = updated.indexWhere(
        (item) => (item['extra'] as Map)['id'] == 'footer',
      );
      updated.insert(
        footer,
        {
          'title': '1',
          'url': 'hiker://empty#ep1',
          'col_type': 'text_4',
          'extra': {'id': 'ep1', 'cls': 'jz_选集'},
        },
      );
      return HikerExecutionResult(
        items: HikerItem.parseMany(updated),
        itemsMutated: true,
        // 与 883/真实运行时一致：eval 的返回表达式是 hiker://empty，
        // rawResult 只是被修改后的当前列表快照，并不代表要播放该快照。
        rawResult: {'data': updated},
        resultSet: false,
      );
    }
    return const HikerExecutionResult(
      items: [
        HikerItem(
          raw: {
            'title': '正序',
            'url': '#noLoading#@lazyRule=.js:switchLine()',
            'col_type': 'flex_button',
            'extra': {'id': 'sort'},
          },
        ),
        HikerItem(
          raw: {
            'title': '线路A',
            'url': '#noLoading#@lazyRule=.js:switchLine()',
            'col_type': 'flex_button',
            'extra': {'id': 'lineA'},
          },
        ),
        HikerItem(
          raw: {
            'title': '旧剧集',
            'url': 'https://cdn.example/old@lazyRule=.js:play(0)',
            'col_type': 'text_4',
            'extra': {'id': 'old', 'cls': 'jz_选集'},
          },
        ),
        HikerItem(
          raw: {
            'title': '',
            'col_type': 'big_blank_block',
            'extra': {'id': 'footer'},
          },
        ),
      ],
    );
  }
}

void _noopItem(HikerItem item) {}
void _noopInput(HikerItem item, String value) {}
void _noop() {}
void _noopLongAction(HikerItem item, Map<String, dynamic> action) {}
Future<void> _noopUrl(String url) async {}
Future<void> _noopPayload(String payload) async {}
