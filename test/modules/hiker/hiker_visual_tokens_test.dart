import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_builtin_image_catalog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_editor_parts.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_preview.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_edit_fields.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_styled_text.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_theme_module_card.dart';

void main() {
  test('首页快速 @js 求值按 JavaScript 规则解码 HTML 标签转义', () {
    expect(
      hikerDecodeSimpleJsLiteral(
        r"我的收藏\n\n\<small>12条珍藏\</small>",
      ),
      '我的收藏\n\n<small>12条珍藏</small>',
    );
    expect(hikerDecodeSimpleJsLiteral(r'\0珍藏'), '\u0000珍藏');
    expect(hikerDecodeSimpleJsLiteral(r'<\/small>'), '</small>');
    // JS 中双反斜杠代表字面反斜杠，不能再被当作 HTML 标签转义吞掉。
    expect(hikerDecodeSimpleJsLiteral(r'\\<small>'), r'\<small>');
  });

  test('默认主题收藏图标使用与其他快捷入口一致的圆形 SVG 规格', () {
    expect(
      HikerBuiltinImageCatalog.assets['collection'],
      'assets/hiker/icons/home_collection.svg',
    );
    for (final key in const [
      'home_history2',
      'home_download',
      'home_setting',
    ]) {
      expect(HikerBuiltinImageCatalog.assets[key], endsWith('.svg'));
    }
  });

  testWidgets('底部弹窗关闭按钮保留统一视觉圆底和 44dp 触控区', (tester) async {
    var taps = 0;
    const closeKey = ValueKey('test-sheet-close');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerSheetCloseButton(
            key: closeKey,
            onPressed: () => taps++,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.getSize(find.byKey(closeKey)), const Size.square(44));
    final visual = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('hiker-sheet-close-visual')),
    );
    final decoration = visual.decoration as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(
      decoration.color,
      Theme.of(
        tester.element(find.byKey(closeKey)),
      ).colorScheme.surfaceContainerHighest,
    );

    await tester.tap(find.byKey(closeKey));
    expect(taps, 1);
  });

  testWidgets('默认主题收藏卡片保留富文本标题、无限行数和 883 灰遮罩', (
    tester,
  ) async {
    final defaultTheme = HikerHomeTheme.builtInDefault();
    final collectionModule = defaultTheme.modules.firstWhere(
      (module) => module.name == '收藏卡片',
    );
    expect(collectionModule.title, contains('collection.length'));
    expect(collectionModule.title, contains('<small>'));
    // 默认主题会原样进入 JavaScript 字符串。HTML 标签里的 `<` 不是需要
    // 转义的字符；保留反斜杠会被部分 JS 引擎错误解释成控制字符。
    expect(collectionModule.title, isNot(contains(r'\<small>')));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: const [
              HikerItem(
                raw: {
                  'title': '““””我的收藏\n\n<small>1条珍藏</small>',
                  'pic': 'hiker://images/card_bg',
                  'url': 'hiker://collection',
                  'col_type': 'card_pic_2',
                  'desc': '25',
                },
              ),
            ],
            onOpen: (_) {},
            onInput: (_, _) {},
            onLoadMore: () {},
            onLongAction: (_, _) {},
            onOpenUrl: (_) async {},
            onWebPlayback: (_) async {},
            onWebRule: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tint = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('hiker-card-pic-2-tint')),
    );
    expect(tint.color, const Color(0x80808080));
    final title = tester.widget<HikerStyledText>(
      find.byWidgetPredicate(
        (widget) => widget is HikerStyledText && widget.value.contains('条珍藏'),
      ),
    );
    expect(title.maxLines, isNull);
    expect(find.textContaining('条珍藏', findRichText: true), findsOneWidget);
  });

  testWidgets('card_pic_2_2 原图卡片不叠加模糊灰遮罩', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: const [
              HikerItem(
                raw: {
                  'title': '影视首页',
                  'pic': 'hiker://images/home_pic1',
                  'url': 'hiker://app@home',
                  'col_type': 'card_pic_2_2',
                  'desc': '7',
                },
              ),
              HikerItem(
                raw: {
                  'title': '直播',
                  'pic': 'hiker://images/home_pic3',
                  'url': 'hiker://app@live',
                  'col_type': 'card_pic_2_2',
                  'desc': '7',
                },
              ),
            ],
            onOpen: (_) {},
            onInput: (_, _) {},
            onLoadMore: () {},
            onLongAction: (_, _) {},
            onOpenUrl: (_) async {},
            onWebPlayback: (_) async {},
            onWebRule: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('影视首页'), findsOneWidget);
    expect(find.text('直播'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-card-pic-2-tint')),
      findsNothing,
    );
  });

  testWidgets('长按小程序元素可从底部弹窗直接编辑所属小程序', (tester) async {
    var edited = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerListRenderer(
            items: const [
              HikerItem(
                raw: {
                  'title': '长按元素',
                  'url': 'hiker://empty',
                  'col_type': 'text_1',
                },
              ),
            ],
            onOpen: (_) {},
            onInput: (_, _) {},
            onLoadMore: () {},
            onLongAction: (_, _) {},
            onEditRule: () => edited = true,
            onOpenUrl: (_) async {},
            onWebPlayback: (_) async {},
            onWebRule: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('长按元素'));
    await tester.pumpAndSettle();
    expect(find.text('编辑小程序'), findsOneWidget);
    await tester.tap(find.text('编辑小程序'));
    await tester.pumpAndSettle();
    expect(edited, isTrue);
  });

  testWidgets('线路按钮完整渲染并解析规则内联文字颜色', (tester) async {
    final items = [
      const HikerItem(
        raw: {
          'title': '““””<b><span style="color: #1aad19">正序</span></b>',
          'url': 'hiker://empty',
          'col_type': 'flex_button',
          'extra': {'id': 'sort'},
        },
      ),
      for (var index = 0; index < 8; index++)
        HikerItem(
          raw: {
            'title': '线路$index',
            'url': 'hiker://empty',
            'col_type': 'flex_button',
            'extra': {'id': 'line$index'},
          },
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HikerListRenderer(
              items: items,
              onOpen: (_) {},
              onInput: (_, _) {},
              onLoadMore: () {},
              onLongAction: (_, _) {},
              onOpenUrl: (_) async {},
              onWebPlayback: (_) async {},
              onWebRule: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('正序', findRichText: true), findsOneWidget);
    for (var index = 0; index < 8; index++) {
      expect(find.text('线路$index'), findsOneWidget);
    }
    final richText = tester.widget<RichText>(
      find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == '正序',
      ),
    );
    final spans = (richText.text as TextSpan).children!
        .whereType<TextSpan>()
        .map((span) => span.style?.color)
        .whereType<Color>();
    expect(spans, contains(const Color(0xFF1AAD19)));
  });

  testWidgets('小程序底部弹窗统一使用全局顶部圆角令牌', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showHikerAdaptiveBottomSheet<void>(
                  context: context,
                  builder: (context) => const SizedBox(height: 120),
                );
              },
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();

    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(
      sheet.shape,
      const RoundedRectangleBorder(borderRadius: Style.bottomSheetRadius),
    );
    expect(
      sheet.backgroundColor,
      Theme.of(tester.element(find.byType(BottomSheet))).colorScheme.surface,
    );
    expect(sheet.clipBehavior, Clip.antiAlias);
  });

  testWidgets('主题管理、编辑与规则分组卡片统一使用全局卡片圆角', (tester) async {
    final theme = HikerHomeTheme.builtInDefault();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              SizedBox(
                width: 240,
                height: 160,
                child: HikerHomeThemePreview(theme: theme),
              ),
              const HikerHomeThemeSettingsCard(
                title: '设置分组',
                icon: Icons.tune,
                children: [SizedBox(height: 20)],
              ),
              HikerThemeModuleCard(
                index: 0,
                module: theme.modules[1],
                onEdit: () {},
                onToggle: (_) {},
                onMoveUp: () {},
                onMoveDown: () {},
                onMove: () {},
                onDelete: () {},
              ),
              const HikerRuleSection(
                title: '基础规则',
                children: [SizedBox(height: 20)],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final previewBox = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(HikerHomeThemePreview),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (previewBox.decoration as BoxDecoration).borderRadius,
      Style.mdRadius,
    );

    final settingsMaterial = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(HikerHomeThemeSettingsCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      (settingsMaterial.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );

    final moduleMaterial = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(HikerThemeModuleCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      (moduleMaterial.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );

    final ruleSectionBox = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('hiker-rule-section-基础规则')),
    );
    expect(
      (ruleSectionBox.decoration as BoxDecoration).borderRadius,
      Style.mdRadius,
    );
  });
}
