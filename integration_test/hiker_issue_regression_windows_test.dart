import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment('HIKER_ACTUAL_HIVE_ROOT');
const String _dataRootDefine = String.fromEnvironment('HIKER_ACTUAL_DATA_ROOT');
const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

String get _hiveRoot => _hiveRootDefine.isNotEmpty
    ? _hiveRootDefine
    : Platform.environment['HIKER_ACTUAL_HIVE_ROOT'] ?? '';
String get _dataRoot => _dataRootDefine.isNotEmpty
    ? _dataRootDefine
    : Platform.environment['HIKER_ACTUAL_DATA_ROOT'] ?? '';
String get _qjsLibrary => _qjsLibraryDefine.isNotEmpty
    ? _qjsLibraryDefine
    : Platform.environment['HIKER_QJS_LIB'] ?? '';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows JSON 文件选择、数字图书馆与四条播放链路回归',
    (tester) async {
      expect(_hiveRoot, isNotEmpty);
      expect(_dataRoot, isNotEmpty);
      expect(_qjsLibrary, isNotEmpty);
      expect(File(_qjsLibrary).existsSync(), isTrue);

      final temp = await Directory.systemTemp.createTemp(
        'yuanying_hiker_issue_regression_',
      );
      final hiveCopy = Directory(path.join(temp.path, 'hive'));
      final dataCopy = Directory(path.join(temp.path, 'data'));
      await _copyHiveFiles(Directory(_hiveRoot), hiveCopy);
      await _copyDirectory(Directory(_dataRoot), dataCopy);

      Hive.init(hiveCopy.path);
      await StorageManager.init();
      HttpClientFactory.init();
      final store = await HikerRuleStore.open(root: dataCopy);
      Get.put<HikerRuleStore>(store, permanent: true);

      final selectedFile = File(path.join(temp.path, 'selected.json'));
      await selectedFile.writeAsString(
        '{"title":"文件选择成功","items":[1,2,3]}',
        flush: true,
      );
      final runtime = HikerRuntimeService(
        store,
        libraryPathOverride: _qjsLibrary,
        selectFileOverride: (fileType, pattern) async {
          return pattern == 1 ? temp.path : selectedFile.path;
        },
      );
      Map<String, dynamic>? playbackArguments;
      final capturedControllers =
          <({String name, HikerContentController controller})>[];
      try {
        await tester.pumpWidget(
          GetMaterialApp(
            home: const Scaffold(body: Text('HIKER_ISSUE_HOME')),
            builder: FlutterSmartDialog.init(),
            getPages: [
              GetPage(
                name: AppPages.detail,
                page: () {
                  playbackArguments = Get.arguments as Map<String, dynamic>?;
                  return const Scaffold(body: Text('HIKER_ISSUE_PLAYER'));
                },
              ),
              GetPage(
                name: AppPages.webview,
                page: () => const Scaffold(body: Text('HIKER_ISSUE_WEBVIEW')),
              ),
            ],
          ),
        );

        final jsonRule = store.rule('JSON编辑器重构版');
        expect(jsonRule, isNotNull);
        final jsonEditorRule = jsonRule!;
        final directHostPick = await runtime.execute(
          HikerExecutionContext(
            rule: jsonEditorRule,
            type: HikerExecutionType.eval,
            url: 'hiker://empty',
            scriptOverride: "return __hikerCallHost('selectFile',['',0]);",
          ),
        );
        debugPrint(
          '[HikerIssue] direct host pick raw=${directHostPick.rawResult} '
          'error=${directHostPick.error} warnings=${directHostPick.warnings}',
        );
        final directModulePick = await runtime.execute(
          HikerExecutionContext(
            rule: jsonEditorRule,
            type: HikerExecutionType.eval,
            url: 'hiker://empty',
            scriptOverride:
                "var f=\$.require('fileSelection');"
                "var r=f.fileSelection({callback:''});"
                "return JSON.stringify({keys:Object.keys(f),result:r,path:PATH});",
          ),
        );
        debugPrint(
          '[HikerIssue] direct module pick raw=${directModulePick.rawResult} '
          'action=${directModulePick.actionUrl} '
          'error=${directModulePick.error} '
          'warnings=${directModulePick.warnings}',
        );
        final jsonController = HikerContentController(
          jsonEditorRule,
          store,
          runtime: runtime,
        );
        await jsonController.refreshPage();
        final openFile = jsonController.items
            .where((item) => item.title == '打开文件')
            .first;
        final openingFile = jsonController.openItem(openFile);
        for (var attempt = 0; attempt < 100; attempt++) {
          if (find.text('确定').evaluate().isNotEmpty) break;
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (find.text('确定').evaluate().isNotEmpty) {
          await tester.tap(find.text('确定'));
          await tester.pump(const Duration(milliseconds: 200));
        }
        await openingFile;
        for (var attempt = 0; attempt < 300; attempt++) {
          if (jsonController.items.isNotEmpty ||
              jsonController.lastActionError.value.isNotEmpty) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 100));
        }
        debugPrint(
          '[HikerIssue] JSON editor action=${jsonController.lastActionTarget.value} '
          'actionError=${jsonController.lastActionError.value} '
          'pageError=${jsonController.error.value} '
          'items=${jsonController.items.map((item) => item.title).join(' | ')}',
        );
        expect(
          jsonController.error.value,
          isEmpty,
          reason: jsonController.error.value,
        );
        expect(
          jsonController.items.map((item) => item.title).join('\n'),
          contains('title'),
        );
        expect(
          jsonController.lastActionError.value,
          isEmpty,
          reason: jsonController.lastActionError.value,
        );
        final contentTitles = jsonController.items
            .map((item) => item.title)
            .toList(growable: false);
        await jsonController.goBack();
        debugPrint(
          '[HikerIssue] JSON editor back '
          'error=${jsonController.error.value} '
          'history=${jsonController.history.length} '
          'items=${jsonController.items.map((item) => item.title).join(' | ')}',
        );
        expect(
          jsonController.error.value,
          isEmpty,
          reason: jsonController.error.value,
        );
        expect(
          jsonController.items,
          isNotEmpty,
          reason: 'JSON 编辑器返回后不应回放到空文件选择页：$contentTitles',
        );
        final restoredRuntime = HikerRuntimeService(
          store,
          libraryPathOverride: _qjsLibrary,
        );
        final selectedUri = Uri.file(selectedFile.path).toString();
        final restoredRead = await restoredRuntime.execute(
          HikerExecutionContext(
            rule: jsonEditorRule,
            type: HikerExecutionType.eval,
            url: 'hiker://empty',
            scriptOverride: 'return readFile(${jsonEncode(selectedUri)});',
          ),
        );
        expect(restoredRead.error, isNull);
        expect(restoredRead.rawResult, contains('文件选择成功'));

        final libraryRule = store.rule('数字图书馆');
        expect(libraryRule, isNotNull);
        final libraryController = HikerContentController(
          libraryRule!,
          store,
          runtime: runtime,
        );
        await libraryController.refreshPage();
        expect(libraryController.error.value, isEmpty);
        final webItems = libraryController.items
            .where((item) => item.colType == 'x5_webview_single')
            .toList(growable: false);
        expect(webItems, isNotEmpty);
        expect(webItems.first.url, startsWith('https://'));
        expect(webItems.first.extra.js, contains('check0'));
        debugPrint(
          '[HikerIssue] Digital library web=${webItems.first.url} '
          'js=${webItems.first.extra.js.length}',
        );
        capturedControllers.add((
          name: '07-digital-library',
          controller: libraryController,
        ));

        final hdRule = store.rule('高清影视');
        expect(hdRule, isNotNull, reason: '缺少本地高清影视规则');
        final hdController = HikerContentController(
          hdRule!,
          store,
          runtime: runtime,
        );
        await hdController.refreshPage();
        expect(hdController.error.value, isEmpty, reason: '高清影视首页');
        final hdCards = hdController.items
            .where(
              (item) =>
                  item.colType.startsWith('movie_') &&
                  item.url.isNotEmpty &&
                  item.url != 'hiker://empty',
            )
            .toList(growable: false);
        expect(hdCards, isNotEmpty, reason: '高清影视首页没有影片卡片');
        await hdController.openItem(hdCards.first);
        expect(
          hdController.error.value,
          isEmpty,
          reason: '高清影视详情：${hdController.error.value}',
        );
        expect(hdController.items, isNotEmpty);
        expect(
          hdController.items.any(
            (item) =>
                item.colType == 'long_text' || item.colType == 'rich_text',
          ),
          isTrue,
          reason: '高清影视详情没有描述文本组件',
        );
        final expandable = hdController.items.firstWhere(
          (item) => item.title.contains('href='),
          orElse: () => const HikerItem(raw: {}),
        );
        final anchorStart = expandable.title.indexOf('<a');
        final anchorEnd = expandable.title.indexOf('</a', anchorStart + 2);
        final hrefStart = expandable.title.indexOf(
          "'",
          expandable.title.indexOf('href=', anchorStart),
        );
        final hrefEnd = anchorEnd < 0
            ? expandable.title.lastIndexOf("'")
            : expandable.title.lastIndexOf("'", anchorEnd - 1);
        final href = hrefStart >= 0 && hrefEnd > hrefStart
            ? expandable.title.substring(hrefStart + 1, hrefEnd)
            : null;
        expect(href, isNotNull, reason: '高清影视详情没有展开链接');
        if (href != null) {
          await hdController.openUrl(href, itemTitle: expandable.title);
          expect(
            hdController.lastActionError.value,
            isEmpty,
            reason: '高清影视展开失败',
          );
          expect(hdController.lastActionTarget.value, 'hiker-refresh://');
        }
        capturedControllers.add((
          name: '10-high-definition-detail',
          controller: hdController,
        ));

        for (final title in const ['橘汁APP精简版', 'JYS影院', '华缘社']) {
          final rule = store.rule(title);
          expect(rule, isNotNull, reason: '缺少本地规则：$title');
          final controller = HikerContentController(
            rule!,
            store,
            runtime: runtime,
          );
          await controller.refreshPage();
          expect(controller.error.value, isEmpty, reason: '$title 首页');
          debugPrint(
            '[HikerIssue] $title home error=${controller.error.value}\n'
            '${controller.items.map((item) => '${item.colType} | '
                '${item.title} | ${item.url}').join('\n')}',
          );
          if (title == '橘汁APP精简版' || title == 'JYS影院') {
            expect(
              controller.items.where(
                (item) => item.extra.nativeCarousel != null,
              ),
              isNotEmpty,
              reason: '$title 首页缺少轮播组件数据',
            );
          }
          final specialItems = controller.items.where(
            (item) =>
                item.title.trim().isEmpty ||
                item.colType == 'text_center_1' ||
                item.colType == 'x5_webview_single',
          );
          for (final item in specialItems) {
            debugPrint('[HikerIssue] $title raw=${jsonEncode(item.raw)}');
          }
          final firstCard = controller.items
              .where(
                (item) =>
                    item.colType.startsWith('movie_') &&
                    item.url.isNotEmpty &&
                    item.url != 'hiker://empty',
              )
              .firstOrNull;
          if (firstCard != null && title != '华缘社') {
            await controller.openItem(firstCard);
            debugPrint(
              '[HikerIssue] $title detail=${firstCard.title} '
              'error=${controller.error.value}\n'
              '${controller.items.map((item) => '${item.colType} | '
                  '${item.title} | ${item.url}').join('\n')}',
            );
            if (title == 'JYS影院') {
              expect(
                controller.items.where(
                  (item) => item.extra.nativeView?.kind == 'movieDetailHeader',
                ),
                isNotEmpty,
                reason: 'JYS 详情头部未渲染',
              );
              expect(
                controller.items.where(
                  (item) => item.extra.nativeView?.kind == 'expandableIntro',
                ),
                isNotEmpty,
                reason: 'JYS 剧情简介未渲染',
              );
            }
            capturedControllers.add((
              name:
                  '${title == 'JYS影院' ? '12' : '11'}-'
                  '${_safeName(title)}-detail',
              controller: controller,
            ));
          }
          if (title == '华缘社' && controller.items.isNotEmpty) {
            final webItem = controller.items.first;
            final intercepted = await controller.evaluateWebUrlInterceptor(
              webItem,
              webItem.url,
            );
            expect(
              controller.lastActionError.value,
              isEmpty,
              reason: controller.lastActionError.value,
            );
            expect(
              intercepted,
              isNull,
              reason: '网页桥字符串不应被当作 URL 打开',
            );
          }
        }

        final xsjRule = store.rule('新视觉影院');
        expect(xsjRule, isNotNull, reason: '缺少新视觉影院规则');
        final xsjController = HikerContentController(
          xsjRule!,
          store,
          runtime: runtime,
        );
        await xsjController.refreshPage();
        expect(
          xsjController.error.value,
          isEmpty,
          reason: xsjController.error.value,
        );
        final xsjCards = xsjController.items
            .where(
              (item) =>
                  item.colType.startsWith('movie_') &&
                  item.url.startsWith('http'),
            )
            .toList(growable: false);
        expect(xsjCards, isNotEmpty, reason: '新视觉影院没有可点击影片');
        expect(
          xsjCards.first.url,
          startsWith('https://www.sypfjy.com/voddetail/'),
          reason: '相对详情链接没有按当前站点补全',
        );
        capturedControllers.add((
          name: '18-新视觉影院-home',
          controller: xsjController,
        ));

        final category = xsjController.items
            .where(
              (item) =>
                  item.colType == 'scroll_button' && item.title.contains('电影'),
            )
            .firstOrNull;
        if (category != null) {
          await xsjController.openItem(category);
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            xsjController.error.value,
            isEmpty,
            reason: xsjController.error.value,
          );
          capturedControllers.add((
            name: '19-新视觉影院-selected-category',
            controller: xsjController,
          ));
        }

        final xsjCard = xsjController.items
            .where(
              (item) =>
                  item.colType.startsWith('movie_') &&
                  item.url.startsWith('http'),
            )
            .firstOrNull;
        expect(xsjCard, isNotNull, reason: '新视觉影院切换分类后没有影片');
        await xsjController.openItem(xsjCard!);
        expect(
          xsjController.error.value,
          isEmpty,
          reason: xsjController.error.value,
        );
        expect(xsjController.items, isNotEmpty, reason: '新视觉影院详情为空');
        capturedControllers.add((
          name: '20-新视觉影院-detail',
          controller: xsjController,
        ));

        const pagingRule = HikerRule(
          raw: {
            'title': '分页结束状态自检',
            'url': 'https://example.com/list?page=fypage',
            'find_rule':
                "js:setResult([{title:'分页项目',"
                "url:'hiker://empty',col_type:'text_1'}]);",
          },
        );
        final paginationBoundary = GlobalKey();
        final paginationPageKey = GlobalKey();
        await tester.pumpWidget(
          GetMaterialApp(
            home: RepaintBoundary(
              key: paginationBoundary,
              child: HikerContentPage(
                key: paginationPageKey,
                rule: pagingRule,
                runtime: runtime,
              ),
            ),
            builder: FlutterSmartDialog.init(),
          ),
        );
        await tester.pump();
        final pagingController =
            (paginationPageKey.currentState as dynamic).controller
                as HikerContentController;
        await pagingController.refreshPage();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('分页项目'), findsOneWidget);
        expect(pagingController.noMore.value, isFalse);
        await pagingController.loadNextPage();
        await tester.pump(const Duration(milliseconds: 200));
        expect(pagingController.noMore.value, isTrue);
        expect(find.text('没有更多了'), findsOneWidget);
        expect(find.textContaining('与上一页相同的数据'), findsNothing);
        await _captureBoundary(
          paginationBoundary,
          '13-pagination-no-more',
        );
        if (Platform.environment['HIKER_FOCUS_RULES'] == '1') {
          for (final entry in capturedControllers) {
            await _captureController(tester, entry.name, entry.controller);
          }
          return;
        }

        for (final title in const ['热播4K', '片帝4k']) {
          final rule = store.rule(title);
          expect(rule, isNotNull, reason: title);
          final controller = HikerContentController(
            rule!,
            store,
            runtime: runtime,
          );
          await controller.refreshPage();
          expect(controller.error.value, isEmpty, reason: '$title 首页');
          final cards = controller.items
              .where(
                (item) =>
                    item.colType.startsWith('movie_') &&
                    item.url.isNotEmpty &&
                    item.url != 'hiker://empty',
              )
              .take(8)
              .toList(growable: false);
          expect(cards, isNotEmpty, reason: '$title 首页无卡片');

          var found = false;
          for (final card in cards) {
            await controller.openItem(card);
            if (controller.error.value.isNotEmpty) continue;
            debugPrint(
              '[HikerIssue] $title detail=${card.title}\n'
              '${controller.items.map((item) => '${item.colType} | '
                  '${item.title} | ${item.url}').join('\n')}',
            );
            final lines = controller.items
                .where(
                  (item) =>
                      item.colType == 'scroll_button' &&
                      item.url.contains('rg_line::'),
                )
                .toList(growable: false);
            var selectedLineTitle = lines.isEmpty ? '-' : lines.first.title;
            if (lines.length > 1) {
              final alternative = lines.firstWhere(
                (item) => !item.title.contains('🟢'),
                orElse: () => lines.last,
              );
              selectedLineTitle = alternative.title;
              await controller.openItem(alternative);
              await tester.pump(const Duration(milliseconds: 300));
              expect(
                controller.items.where(
                  (item) =>
                      item.colType == 'scroll_button' &&
                      item.title.contains('🟢') &&
                      item.title.contains(alternative.title),
                ),
                isNotEmpty,
                reason: '$title 线路未切换：$selectedLineTitle',
              );
            }
            final episodes = controller.items
                .where(
                  (item) =>
                      item.url.isNotEmpty &&
                      item.url != 'hiker://empty' &&
                      !item.title.contains('线路') &&
                      !item.title.contains('网页') &&
                      !item.title.contains('收藏') &&
                      (item.colType == 'text_5' ||
                          item.colType == 'text_4' ||
                          item.colType == 'text_3' ||
                          item.colType == 'flex_button' ||
                          item.colType == 'video'),
                )
                .toList(growable: false);
            if (episodes.isEmpty) {
              await controller.goBack();
              continue;
            }
            final episode = episodes.first;
            playbackArguments = null;
            final open = controller.openItem(episode);
            for (var attempt = 0; attempt < 500; attempt++) {
              if (playbackArguments != null ||
                  controller.lastActionError.value.isNotEmpty) {
                break;
              }
              await tester.pump(const Duration(milliseconds: 100));
            }
            debugPrint(
              '[HikerIssue] $title line=$selectedLineTitle '
              'episode=${episode.title} target=${controller.lastActionTarget.value} '
              'error=${controller.lastActionError.value}',
            );
            expect(
              controller.lastActionError.value,
              isEmpty,
              reason: '$title ${episode.title}',
            );
            expect(
              playbackArguments,
              isNotNull,
              reason: '$title ${episode.title} 未进入播放器',
            );
            expect(
              playbackArguments?['directUrl']?.toString() ?? '',
              isNotEmpty,
            );
            found = true;
            Get.back();
            await tester.pumpAndSettle();
            await open;
            capturedControllers.add((
              name:
                  '${title == '片帝4k' ? '09' : '08'}-'
                  '${_safeName(title)}-detail',
              controller: controller,
            ));
            break;
          }
          expect(found, isTrue, reason: '$title 没有完成线路和选集播放');
        }
        for (final entry in capturedControllers) {
          await _captureController(tester, entry.name, entry.controller);
        }
      } finally {
        await SmartDialog.dismiss();
        Get.reset();
        await Hive.close();
        if (temp.existsSync()) await temp.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}

Future<void> _captureController(
  WidgetTester tester,
  String name,
  HikerContentController controller,
) async {
  final boundaryKey = GlobalKey();
  final renderItems = [
    for (final item in controller.items)
      if (item.colType == 'x5_webview_single')
        item.copyWith({
          'title': '[内嵌网页] ${item.title}'.trim(),
          'desc': '',
          'col_type': 'text_1',
        })
      else
        item,
  ];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RepaintBoundary(
          key: boundaryKey,
          child: SizedBox(
            width: 1200,
            height: 1800,
            child: SingleChildScrollView(
              child: HikerListRenderer(
                items: renderItems,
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
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw StateError('截图边界不可用：$name');
  final image = await boundary.toImage(pixelRatio: 0.75);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  if (bytes == null) throw StateError('截图编码失败：$name');
  final directory = Directory(
    path.join(Directory.current.path, 'build', 'hiker-screenshots'),
  );
  await directory.create(recursive: true);
  await File(path.join(directory.path, '$name.png')).writeAsBytes(
    bytes.buffer.asUint8List(),
    flush: true,
  );
}

Future<void> _captureBoundary(GlobalKey boundaryKey, String name) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw StateError('截图边界不可用：$name');
  final image = await boundary.toImage(pixelRatio: 1);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  if (bytes == null) throw StateError('截图编码失败：$name');
  final directory = Directory(
    path.join(Directory.current.path, 'build', 'hiker-screenshots'),
  );
  await directory.create(recursive: true);
  await File(path.join(directory.path, '$name.png')).writeAsBytes(
    bytes.buffer.asUint8List(),
    flush: true,
  );
}

Future<void> _copyHiveFiles(Directory source, Directory target) async {
  await target.create(recursive: true);
  if (!source.existsSync()) return;
  await for (final entity in source.list(followLinks: false)) {
    if (entity is! File) continue;
    final name = path.basename(entity.path);
    if (name.startsWith('hiker_rules')) {
      await entity.copy(path.join(target.path, name));
    }
  }
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  if (!source.existsSync()) return;
  await for (final entity in source.list(
    recursive: true,
    followLinks: false,
  )) {
    final relative = path.relative(entity.path, from: source.path);
    final destination = path.join(target.path, relative);
    if (entity is Directory) {
      await Directory(destination).create(recursive: true);
    } else if (entity is File) {
      await File(destination).parent.create(recursive: true);
      await entity.copy(destination);
    }
  }
}

String _safeName(String value) {
  return value.replaceAll(RegExp(r'[^\w\u4e00-\u9fa5-]+'), '_');
}
