import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Java BigInteger 与 URLConnection 支持爱看剧场设备握手', () async {
    final temp = await Directory.systemTemp.createTemp('hiker_java_bigint_');
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    await StorageManager.init();
    HttpClientFactory.init();
    const rule = HikerRule(
      raw: {'title': '爱看兼容测试', 'url': 'hiker://empty'},
    );
    await store.writeRules(const [rule]);
    final runtime = HikerRuntimeService(
      store,
      runtimeEngineOverride: 'flutter_js',
    );
    final result = await runtime.execute(
      const HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.eval,
        scriptOverride: r'''
var BI = Packages.java.math.BigInteger;
var p = new BI("ffffffff00000001000000000000000000000000ffffffffffffffffffffffff", 16);
var a = new BI("123456789abcdef", 16);
var conn = new Packages.java.net.URL("https://example.com/").openConnection();
var bytes = new Packages.java.io.ByteArrayOutputStream();
bytes.write(123);
bytes.write(34);
conn.setDoOutput(true);
conn.getOutputStream().write(bytes.toByteArray());
var values = [
  p.toString(16),
  new BI("1", 16).mod(p).toString(16),
  new BI("5", 16).mod(p).toString(16),
  a.modInverse(p).toString(16),
  typeof conn.setInstanceFollowRedirects,
  typeof conn.getErrorStream,
  typeof conn.disconnect,
  bytes.toByteArray().join(","),
  conn.output.toByteArray().join(","),
  typeof Packages.java.util.Base64
];
setResult(values.map(function(value) {
  return {title: value, url: "hiker://empty"};
}));
''',
      ),
    );

    expect(result.error, isNull);
    expect(result.items.map((item) => item.title).toList(), [
      'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
      '1',
      '5',
      '2a811bd161b41c00a1d7144486c394425b7a1483089fae49aa2287051e531359',
      'function',
      'function',
      'function',
      '123,34',
      '123,34',
      // 海阔兼容层需要提供 java.util.Base64，供 hikerPop / 聚阅等依赖使用。
      'object',
    ]);

    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });
}
