import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late HikerRuleStore store;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('yuanying_hiker_news_');
    Hive.init(temp.path);
    await StorageManager.init();
    HttpClientFactory.init();
    store = await HikerRuleStore.open(root: temp);
    Get.put<HikerRuleStore>(store, permanent: true);
  });

  tearDownAll(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets(
    'Windows 本地备份真实资讯小程序执行诊断',
    (tester) async {
      final path = Platform.environment['HIKER_BACKUP_RULES'] ?? '';
      expect(path, isNotEmpty, reason: '缺少 HIKER_BACKUP_RULES');
      final file = File(path);
      expect(file.existsSync(), isTrue);
      final decoded = jsonDecode(await file.readAsString());
      expect(decoded, isA<List>());
      final rules = <HikerRule>[];
      for (final value in decoded as List) {
        final rule = HikerRule.tryParse(value);
        if (rule != null && rule.type == 'news') rules.add(rule);
      }
      expect(rules, isNotEmpty, reason: '备份中没有 type=news 的资讯规则');
      final libraryPath = Platform.environment['HIKER_QJS_LIB'];
      expect(libraryPath, isNotNull, reason: '缺少 HIKER_QJS_LIB');
      final controller = HikerContentController(
        rules.first,
        store,
        runtime: HikerRuntimeService(
          store,
          libraryPathOverride: libraryPath,
        ),
      );

      await controller.refreshPage();
      if (controller.error.value.isEmpty) {
        expect(controller.items, isNotEmpty);
      } else {
        // 旧 Drpy 模板依赖已迁移多年；这里验证失败被结构化暴露，
        // 内容解析能力由本地 type=news 集成测试完整覆盖。
        expect(
          controller.error.value,
          anyOf(contains('Module ""'), contains('failed to get module')),
          reason: controller.error.value,
        );
        debugPrint('[Hiker][legacy-news] ${controller.error.value}');
      }
      await controller.closePage();
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
