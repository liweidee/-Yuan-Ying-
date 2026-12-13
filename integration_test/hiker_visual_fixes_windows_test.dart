import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('热播 4K 标题颜色与 CMS HTML 搜索弹窗截图', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const HikerListRenderer(
                    items: [
                      HikerItem(
                        raw: {
                          'title':
                              '““””<big><b>🎬 小白规则 · 免费畅享</b></big>'
                              "<br><small><font color='#888888'>海量资源 · "
                              '随时畅看</font></small>',
                          'url': 'hiker://empty',
                          'col_type': 'text_1',
                          'extra': {'lineVisible': false},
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
                  TextButton(
                    onPressed: () => showHikerInputDialog(
                      context,
                      title:
                          '搜索关键字:““”” '
                          '<span style="color:#ab2415">斗罗</span>',
                    ),
                    child: const Text('打开 CMS 搜索弹窗'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _capture(boundaryKey, '23-hot4k-header-color');

    await tester.tap(find.text('打开 CMS 搜索弹窗'));
    await tester.pumpAndSettle();
    await _capture(boundaryKey, '24-cms-search-html-dialog');
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _capture(GlobalKey key, String name) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw StateError('截图边界不可用');
  final image = await boundary.toImage(pixelRatio: 1);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  if (bytes == null) throw StateError('截图编码失败');
  final directory = Directory(
    path.join(Directory.current.path, 'build', 'hiker-screenshots'),
  );
  await directory.create(recursive: true);
  await File(path.join(directory.path, '$name.png')).writeAsBytes(
    bytes.buffer.asUint8List(),
    flush: true,
  );
}

void _noop() {}

void _noopItem(HikerItem _) {}

void _noopInput(HikerItem _, String _) {}

void _noopLongAction(HikerItem _, Map<String, dynamic> _) {}

Future<void> _noopUrl(String _) async {}

Future<void> _noopPayload(String _) async {}
