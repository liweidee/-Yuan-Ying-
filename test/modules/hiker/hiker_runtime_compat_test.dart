import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_builtin_image_catalog.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_style_tokens.dart';

void main() {
  late Directory temp;
  late HikerRuleStore store;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('hiker_runtime_compat_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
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
    expect(svgAssets, hasLength(125));
    expect(rasterCount, 53);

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

void _noopItem(HikerItem item) {}
void _noopInput(HikerItem item, String value) {}
void _noop() {}
void _noopLongAction(HikerItem item, Map<String, dynamic> action) {}
Future<void> _noopUrl(String url) async {}
Future<void> _noopPayload(String payload) async {}
