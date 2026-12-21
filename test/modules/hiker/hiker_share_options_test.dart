import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_export_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/views/hiker_page.dart';

void main() {
  late Directory temp;
  late HikerRuleStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_share_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('快捷口令、明文口令、两种文件和小程序包均可往返导入', () async {
    const rule = HikerRule(
      raw: {
        'title': '分享往返测试',
        'url': 'https://example.com',
        'group': '测试',
        'find_rule': 'js:setResult([])',
      },
    );
    await store.writeRules([rule]);
    final exporter = HikerExportService(store);
    final importer = HikerImportService(store);

    final token = exporter.exportToken(rule);
    expect(
      token,
      startsWith('海阔视界规则分享，当前分享的是：小程序￥home_rule_v2￥'),
    );
    expect(token, contains('base64://@分享往返测试@'));
    expect((await importer.previewText(token)).rules.single.title, rule.title);

    final plainToken = exporter.exportPlainToken(rule);
    expect(
      plainToken,
      startsWith('海阔视界规则分享，当前分享的是：小程序￥home_rule￥'),
    );
    expect(plainToken, isNot(contains('base64://')));
    expect(plainToken, isNot(equals(token)));
    final plainJson =
        jsonDecode(plainToken.split('￥').sublist(2).join('￥'))
            as Map<String, dynamic>;
    expect(plainJson['title'], rule.title);
    expect(
      (await importer.previewText(plainToken)).rules.single.title,
      rule.title,
    );

    expect(
      exporter.shareTokenFileName(rule, HikerShareTokenFile.text),
      '分享往返测试.txt',
    );
    expect(
      exporter.shareTokenFileName(rule, HikerShareTokenFile.hiker),
      '分享往返测试.hiker',
    );
    expect(
      exporter.shareTokenFileName(rule, HikerShareTokenFile.hiker),
      isNot(endsWith('.hiker.txt')),
    );

    for (final filename in [
      '分享往返测试.txt',
      '分享往返测试.hiker',
    ]) {
      final result = await importer.importBytes(
        Uint8List.fromList(utf8.encode(token)),
        sourceName: filename,
      );
      expect(result.success, isTrue, reason: result.error);
      expect(result.imported + result.overwritten, 1);
    }
    final plainFileResult = await importer.importBytes(
      Uint8List.fromList(utf8.encode(plainToken)),
      sourceName: '分享往返测试.hiker',
    );
    expect(plainFileResult.success, isTrue, reason: plainFileResult.error);
    expect(plainFileResult.imported + plainFileResult.overwritten, 1);

    final rawHikerResult = await importer.importBytes(
      Uint8List.fromList(utf8.encode(jsonEncode(rule.toShareJson()))),
      sourceName: '分享往返测试.hiker',
    );
    expect(rawHikerResult.success, isTrue, reason: rawHikerResult.error);

    final json = exporter.exportRuleJson(rule);
    expect(jsonDecode(json), isA<Map<String, dynamic>>());
    expect((await importer.previewText(json)).rules.single.title, rule.title);
    final jsonFileResult = await importer.importBytes(
      Uint8List.fromList(utf8.encode(json)),
      sourceName: '分享往返测试.json',
    );
    expect(jsonFileResult.success, isTrue, reason: jsonFileResult.error);

    final package = exporter.exportPackage(rule);
    for (final filename in [
      '分享往返测试.hk小程序.zip',
      '分享往返测试.hk小程序.hkzip',
    ]) {
      final result = await importer.importBytes(
        package,
        sourceName: filename,
      );
      expect(result.success, isTrue, reason: result.error);
      expect(result.imported + result.overwritten, 1);
    }
  });

  testWidgets('小程序管理分享弹窗提供全部受支持入口', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(
      () => store.writeRules(
        const [
          HikerRule(
            raw: {
              'title': '规则A',
              'group': '组A',
              'url': 'hiker://empty',
              'find_rule': 'js:setResult([])',
            },
          ),
        ],
      ),
    );
    Get.put<HikerController>(HikerController(store), permanent: true);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showHikerManagerPanel(context),
                child: const Text('打开小程序管理'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开小程序管理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final managerSheet = tester.widget<BottomSheet>(
      find.byType(BottomSheet),
    );
    expect(
      (managerSheet.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );

    await tester.longPress(find.text('规则A').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('分享此小程序：复制口令'), findsOneWidget);
    expect(find.text('更多分享方式'), findsOneWidget);
    await tester.tap(find.text('更多分享方式'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(
      (dialog.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );
    final optionGrid = tester.widget<GridView>(find.byType(GridView));
    final optionDelegate =
        optionGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(optionDelegate.crossAxisCount, 2);
    expect(optionDelegate.mainAxisExtent, 40);
    for (final option in const [
      'token',
      'file1',
      'file2',
      'package1',
      'package2',
      'cloud6',
      'cloud2',
      'cloud5',
    ]) {
      expect(
        find.byKey(ValueKey('hiker-share-option-$option')),
        findsOneWidget,
        reason: option,
      );
    }
    for (final label in const [
      '明文口令',
      '文件形式1',
      '文件形式2',
      '小程序包1',
      '小程序包2',
      '云剪贴板6',
      '云剪贴板2',
      '云剪贴板5',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
      final labelText = tester.widget<Text>(find.text(label));
      expect(labelText.maxLines, 1, reason: label);
      expect(labelText.overflow, TextOverflow.ellipsis, reason: label);
    }

    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.tap(
      find.byKey(const ValueKey('hiker-share-option-token')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(copied, isNotNull);
    expect(copied, contains('￥home_rule￥'));
    expect(copied, isNot(contains('￥home_rule_v2￥')));
    expect(copied, isNot(contains('base64://')));
    expect(jsonDecode(copied!.split('￥').sublist(2).join('￥')), isA<Map>());
    SmartDialog.dismiss(status: SmartStatus.toast);
    await tester.pump(const Duration(seconds: 3));
  });
}
