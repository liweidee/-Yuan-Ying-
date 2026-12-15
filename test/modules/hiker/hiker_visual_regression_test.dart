import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';

void main() {
  String? goldenFontFamily;

  HikerItem webItem(String desc) => HikerItem(
    raw: {
      'col_type': 'x5_webview_single',
      'url': 'https://example.test/',
      'desc': desc,
      'extra': <String, dynamic>{},
    },
  );

  test('WebView 100%&&float 跟随小程序内容视口', () {
    expect(
      hikerEmbeddedWebViewHeight(
        webItem('100%&&float'),
        const Size(390, 844),
        pageViewportHeight: 754,
      ),
      754,
    );
  });

  test('WebView screen-10 使用内容视口并扣除规则高度', () {
    expect(
      hikerEmbeddedWebViewHeight(
        webItem('list&&screen-10'),
        const Size(390, 844),
        pageViewportHeight: 754,
      ),
      744,
    );
  });

  setUpAll(() async {
    if (!Platform.isWindows) return;
    final windowsDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
    final fontFile = File('$windowsDir\\Fonts\\msyh.ttc');
    if (!fontFile.existsSync()) return;
    final bytes = fontFile.readAsBytesSync();
    final loader = FontLoader('YuanyingGoldenFont')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    goldenFontFamily = 'YuanyingGoldenFont';
  });

  testWidgets(
    'Hiker 组件固定截图回归',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        _goldenApp(
          fontFamily: goldenFontFamily,
          child: RepaintBoundary(
            key: boundaryKey,
            child: const HikerListRenderer(
              items: _componentItems,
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
      await _precacheBuiltinImages(tester);
      await tester.pumpAndSettle();

      await expectLater(
        find.byKey(boundaryKey),
        matchesGoldenFile('goldens/hiker_components.png'),
      );
      expect(tester.takeException(), isNull);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'Hiker 模糊详情卡固定截图回归',
    (tester) async {
      tester.view.physicalSize = const Size(420, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        _goldenApp(
          fontFamily: goldenFontFamily,
          child: RepaintBoundary(
            key: boundaryKey,
            child: const HikerListRenderer(
              items: _detailItems,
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
      await _precacheBuiltinImages(tester);
      await tester.pumpAndSettle();

      await expectLater(
        find.byKey(boundaryKey),
        matchesGoldenFile('goldens/hiker_detail_blur.png'),
      );
      expect(tester.takeException(), isNull);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'Hiker 单多行输入框和搜索卡片固定截图回归',
    (tester) async {
      tester.view.physicalSize = const Size(420, 330);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        _goldenApp(
          fontFamily: goldenFontFamily,
          child: RepaintBoundary(
            key: boundaryKey,
            child: const HikerListRenderer(
              items: _formItems,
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

      await expectLater(
        find.byKey(boundaryKey),
        matchesGoldenFile('goldens/hiker_forms.png'),
      );
      expect(tester.takeException(), isNull);
    },
    skip: !Platform.isWindows,
  );
}

Future<void> _precacheBuiltinImages(WidgetTester tester) async {
  final context = tester.element(find.byType(HikerListRenderer).first);
  for (final asset in const [
    'assets/images/bg/03.webp',
    'assets/images/bg/04.webp',
    'assets/images/bg/05.webp',
    'assets/images/bg/06.webp',
  ]) {
    await tester.runAsync(() => precacheImage(AssetImage(asset), context));
  }
}

Widget _goldenApp({required String? fontFamily, required Widget child}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: false,
      fontFamily: fontFamily,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF168C80),
        brightness: Brightness.light,
      ),
      scaffoldBackgroundColor: Colors.white,
    ),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(420, 1200),
        devicePixelRatio: 1,
        textScaler: TextScaler.noScaling,
      ),
      child: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: child),
      ),
    ),
  );
}

const _componentItems = <HikerItem>[
  HikerItem(
    raw: {
      'title': '<b><font color="#168C80">JSON · 文件工作台</font></b>',
      'url': 'hiker://empty',
      'col_type': 'text_1',
      'extra': {'lineVisible': false},
    },
  ),
  HikerItem(
    raw: {
      'title': '““推荐””',
      'url': 'hiker://empty',
      'col_type': 'scroll_button',
    },
  ),
  HikerItem(
    raw: {
      'title': '电影',
      'url': 'hiker://empty',
      'col_type': 'scroll_button',
    },
  ),
  HikerItem(
    raw: {
      'title': '剧集',
      'url': 'hiker://empty',
      'col_type': 'scroll_button',
    },
  ),
  HikerItem(
    raw: {
      'title': '打开文件',
      'url': 'hiker://empty',
      'img': 'hiker://images/menu_back2',
      'col_type': 'icon_small_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '粘贴JSON',
      'url': 'hiker://empty',
      'img': 'hiker://images/menu_rules2',
      'col_type': 'icon_small_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '新建',
      'url': 'hiker://empty',
      'img': 'hiker://images/menu_backup2',
      'col_type': 'icon_small_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '输入文件路径或网址',
      'url': 'hiker://empty',
      'desc': '固定回归数据',
      'col_type': 'text_1',
    },
  ),
  HikerItem(
    raw: {
      'title': '',
      'url': 'hiker://empty',
      'col_type': 'line_blank',
    },
  ),
  HikerItem(
    raw: {
      'title': '最近文件',
      'url': 'hiker://empty',
      'col_type': 'text_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '生逢其时',
      'desc': '已完结',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic1',
      'col_type': 'movie_2',
    },
  ),
  HikerItem(
    raw: {
      'title': '飞到我心上',
      'desc': '完结',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic2',
      'col_type': 'movie_2',
    },
  ),
  HikerItem(
    raw: {
      'title': '早春晴朗',
      'desc': '更新至12集',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic3',
      'col_type': 'movie_2',
    },
  ),
  HikerItem(
    raw: {
      'title': '金色',
      'desc': '完结',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic4',
      'col_type': 'movie_2',
    },
  ),
  HikerItem(
    raw: {
      'title': '图片卡片一',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic1',
      'col_type': 'pic_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '图片卡片二',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic2',
      'col_type': 'pic_3',
    },
  ),
  HikerItem(
    raw: {
      'title': '图片卡片三',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic3',
      'col_type': 'pic_3',
    },
  ),
];

const _formItems = <HikerItem>[
  HikerItem(
    raw: {
      'title': '测试',
      'desc': '输入待添加的资源网CMS地址',
      'url': 'hiker://empty',
      'col_type': 'input',
    },
  ),
  HikerItem(
    raw: {
      'title': '自定义UA',
      'desc': '输入自定义的UA,可不填',
      'url': 'hiker://empty',
      'col_type': 'input',
      'extra': {'type': 'textarea', 'height': 2, 'textSize': 13},
    },
  ),
  HikerItem(
    raw: {
      'title': '请输入关键词',
      'url': 'hiker://empty',
      'col_type': 'icon_1_search',
    },
  ),
];

const _detailItems = <HikerItem>[
  HikerItem(
    raw: {
      'title': '异人之下之血战！唐门',
      'desc': '国产剧 · 大陆 · 2026 · 更新：2026-08-03',
      'url': 'hiker://empty',
      'img': 'hiker://images/home_pic2',
      'col_type': 'movie_1_vertical_pic_blur',
    },
  ),
  HikerItem(
    raw: {
      'title': '剧情简介',
      'desc': '固定截图用于验证模糊背景、封面尺寸、标题和描述间距。',
      'url': 'hiker://empty',
      'col_type': 'text_1',
    },
  ),
];

void _noopItem(HikerItem item) {}
void _noopInput(HikerItem item, String value) {}
void _noop() {}
void _noopLongAction(HikerItem item, Map<String, dynamic> action) {}
Future<void> _noopUrl(String url) async {}
Future<void> _noopPayload(String payload) async {}
