import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_import_script_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late HikerRuleStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hiker_import_script_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    await store.writeRules(const [
      HikerRule(raw: {'title': '聚阅', 'url': 'hiker://empty'}),
    ]);
  });

  tearDown(() async {
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('@import=js 使用最后一行作为 input 并交接目标小程序页面', () async {
    const token =
        '云口令：聚阅接口￥XdfGQdw￥2k动漫(云6)'
        '@import=js:\$.require("hiker://page/import?rule=聚阅");';
    final runtime = _ImportPageRuntime(store);
    final outcome = await HikerImportScriptService(
      store,
      runtimeFactory: () => runtime,
    ).execute(token);

    expect(outcome.error, isNull);
    expect(runtime.context?.rule.title, '聚阅');
    expect(runtime.context?.input, '云口令：聚阅接口￥XdfGQdw￥2k动漫(云6)');
    expect(outcome.handoff?.ruleTitle, '聚阅');
    expect(
      outcome.handoff?.url,
      'hiker://page/importConfirm#immersiveTheme##noRecordHistory##noHistory#?rule=聚阅',
    );
  });

  test('云口令携带小程序名称并兼容反斜杠结尾与小程序信息行', () {
    final formatted = HikerCloudPasteService.formatSharedToken(
      '云6oooole/xxxxxx/oow789oioubjhrmr',
      title: '爱看剧场',
    );
    expect(
      formatted,
      '云6oooole/xxxxxx/oow789oioubjhrmr\n\n小程序：爱看剧场',
    );
    final entries = HikerCloudPasteService.extractEntries(
      '云6oooole/xxxxxx/oow789oioubjhrmr\\\\\n\n小程序：爱看剧场',
    );
    expect(entries.single.token, '云6oooole/xxxxxx/oow789oioubjhrmr');
    expect(entries.single.title, '爱看剧场');
  });
}

class _ImportPageRuntime extends HikerRuntimeService {
  _ImportPageRuntime(super.store);

  HikerExecutionContext? context;

  @override
  Future<HikerExecutionResult> execute(
    HikerExecutionContext context,
  ) async {
    this.context = context;
    return const HikerExecutionResult(
      actionUrl:
          'hiker://page/importConfirm#immersiveTheme##noRecordHistory##noHistory#?rule=聚阅',
    );
  }
}
