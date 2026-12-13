import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows WebView blockRules 使用请求拦截且不崩溃',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HikerListRenderer(
              items: [
                HikerItem(
                  raw: {
                    'title': '内嵌网页',
                    'url':
                        'data:text/html,<html><body>hiker blocker ok</body></html>',
                    'col_type': 'x5_webview_single',
                    'extra': {
                      'blockRules': ['google', 'doubleclick'],
                      'showProgress': false,
                    },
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

      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find
            .byKey(const ValueKey('hiker-webview-loaded'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('hiker-webview-loaded')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    r'Windows WebView 注入海阔 $$$ 兼容对象',
    (tester) async {
      String? playback;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HikerListRenderer(
              items: const [
                HikerItem(
                  raw: {
                    'title': r'$$$ 桥接自检',
                    'url':
                        'data:text/html,<html><body>hiker dollar bridge</body></html>',
                    'col_type': 'x5_webview_single',
                    'extra': {
                      'showProgress': false,
                      'js': r'''
setTimeout(function() {
  var lazy = $$$("https://page.example.com")
    .lazyRule(function(value) { return value; }, "lazy-ok");
  var ok = typeof $$$ === "function" &&
    $$$.toString() === "$$$" &&
    typeof $$$.require === "function" &&
    lazy.indexOf("@lazyRule=.js:") >= 0;
  if (ok) {
    fba.playVideos(JSON.stringify([{
      title: "$$$-ok",
      url: "https://cdn.example.com/bridge-ok.mp4"
    }]));
  } else {
    fba.log("$$$-missing");
  }
}, 50);
''',
                    },
                  },
                ),
              ],
              onOpen: _noopItem,
              onInput: _noopInput,
              onLoadMore: _noop,
              onLongAction: _noopLongAction,
              onOpenUrl: _noopUrl,
              onWebPlayback: (value) async => playback = value,
              onWebRule: _noopPayload,
            ),
          ),
        ),
      );

      for (var attempt = 0; attempt < 100 && playback == null; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(playback, contains(r'$$$-ok'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Windows WebView parseDom 使用 CommonParser 语义',
    (tester) async {
      String? playback;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HikerListRenderer(
              items: const [
                HikerItem(
                  raw: {
                    'title': 'WebView 选择器自检',
                    'url':
                        'data:text/html,<html><body>hiker dom parser</body></html>',
                    'col_type': 'x5_webview_single',
                    'extra': {
                      'showProgress': false,
                      'js': r'''
setTimeout(function() {
  var html = '<div id="list"><ul class="items">' +
    '<li class="item"><a href="/a" title="A"><span>One</span></a></li>' +
    '<li class="item ad"><a href="//cdn.example/b" title="B"><span>Two</span></a></li>' +
    '<li class="item"><a href="?c" title="C"><span>Three</span></a></li>' +
    '<li class="item"><a href="magnet:?x" title="D"><span>Four</span></a></li>' +
    '</ul><script>ignored</script></div>';
  var checks = {
    commonOr: fba.parseDomForHtml(
      html, '#missing||#list&&.item,1&&a&&title'
    ) === 'B',
    range: JSON.parse(
      fba.parseDomForArray(html, '#list&&.item,1:3')
    ).length === 2,
    jsRule: fba.parseDomForHtml(
      html, '#list&&.item&&a&&href.js:"https://x/"+input'
    ) === 'https://x//a',
    attrNo: fba.parseDomForHtml(
      html, '#list&&.item&&a&&AttrNohref'
    ) === '/a',
    exclude: JSON.parse(
      fba.parseDomForArray(html, 'body--script&&#list&&.item')
    ).length === 4
  };
  var failed = Object.keys(checks).filter(function(key) {
    return !checks[key];
  });
  fba.playVideos(JSON.stringify([{
    title: failed.length ? failed.join(',') : 'webview-selector-ok',
    url: 'https://cdn.example.com/bridge-ok.mp4'
  }]));
}, 50);
''',
                    },
                  },
                ),
              ],
              onOpen: _noopItem,
              onInput: _noopInput,
              onLoadMore: _noop,
              onLongAction: _noopLongAction,
              onOpenUrl: _noopUrl,
              onWebPlayback: (value) async => playback = value,
              onWebRule: _noopPayload,
            ),
          ),
        ),
      );

      for (var attempt = 0; attempt < 100 && playback == null; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(playback, contains('webview-selector-ok'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

void _noop() {}

void _noopItem(HikerItem _) {}

void _noopInput(HikerItem _, String _) {}

void _noopLongAction(HikerItem _, Map<String, dynamic> _) {}

Future<void> _noopUrl(String _) async {}

Future<void> _noopPayload(String _) async {}
