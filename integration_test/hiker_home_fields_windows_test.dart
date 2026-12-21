import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_renderer.dart';
import 'package:yuanying/utils/storage_manager.dart';

import 'hiker_real_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('首页静态 @js 按钮显示文字并在同批上下文切换分组', (tester) async {
    final library = HikerRealTestEnvironment.resolve('HIKER_QJS_LIB');
    expect(library, isNotEmpty);
    expect(File(library).existsSync(), isTrue);
    final temp = await Directory.systemTemp.createTemp('hiker_home_field_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: temp);
    final activity = await HikerContentActivityStore.open();
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: library,
      activityStore: activity,
    );
    addTearDown(() async {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });
    const preprocess = HikerHomeModule(
      name: '预处理',
      pattern: 2,
      code:
          'var sharedValue=7; function batchHelper(){return sharedValue+1}; []',
    );
    const button = HikerHomeModule(
      name: '日常',
      pattern: 0,
      type: 'text_4',
      title:
          r'''@js:String(batchHelper()) + ':' + fastGrammarForText("<Tab>@['展开','折叠']","<Fold>@['搜索推荐']")''',
      url: '@js:fastGrammar("<Tab>@[\'搜索推荐\',\'开关\']",order)\u200B',
    );
    final theme =
        HikerHomeTheme.empty(
          id: 'fields',
          name: '字段解析主题',
        ).copyWith(
          modules: const [
            HikerHomeModule(
              name: '搜索推荐',
              pattern: 3,
              foldStatus: false,
            ),
            preprocess,
            button,
          ],
        );
    HikerHomeTheme? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HikerHomeRenderer(
            theme: theme,
            ruleStore: store,
            activityStore: activity,
            onOpenItem: (_) async {},
            onOpenUrl: (_) async {},
            onThemeChanged: (next) async => changed = next,
            runtime: runtime,
          ),
        ),
      ),
    );
    await _pumpUntil(tester, find.text('8:折叠'));
    expect(find.text('8:折叠'), findsOneWidget);
    expect(find.text('出错[日常]'), findsNothing);

    await tester.tap(find.text('8:折叠'));
    await tester.pump();
    expect(changed, isNotNull);
    expect(
      changed!.modules.firstWhere((module) => module.name == '搜索推荐').foldStatus,
      isTrue,
    );
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 80));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('等待界面元素超时：$finder');
}
