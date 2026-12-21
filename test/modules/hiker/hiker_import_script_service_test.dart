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

  test('@import=js 使用无 MY_RULE 的 eval 入口并交接目标小程序页面', () async {
    const token =
        r'云口令：聚阅接口￥XdfGQdw+1AZe6ajgwIxRJVgwishMfsgsQ1n0jNVgqndZKGLy9eJwlbW7FN/8uJ9a￥2k动漫(云6)'
        '@import=js:\$.require("hiker://page/import?rule=聚阅");';
    final runtime = _ImportPageRuntime(store);
    final outcome = await HikerImportScriptService(
      store,
      runtimeFactory: () => runtime,
    ).execute(token);

    expect(outcome.error, isNull);
    // 883 AutoImportHelper 走 JSEngine.evalJS(script, input)，规则对象为
    // null。它不会挂载“聚阅”的 preRule；页面由 require 自己按 rule 加载。
    expect(runtime.context?.type, HikerExecutionType.eval);
    expect(runtime.context?.rule.title, isEmpty);
    expect(runtime.context?.rule.preRule, isEmpty);
    expect(runtime.context?.url, 'hiker://empty');
    expect(
      runtime.context?.input,
      r'云口令：聚阅接口￥XdfGQdw+1AZe6ajgwIxRJVgwishMfsgsQ1n0jNVgqndZKGLy9eJwlbW7FN/8uJ9a￥2k动漫(云6)',
    );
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
