import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_variables.dart';

void main() {
  group('HikerHostStateStore', () {
    late Directory temp;
    late HikerHostStateStore state;

    setUp(() async {
      HikerRuntimeVariables.clearAll();
      temp = await Directory.systemTemp.createTemp('hiker_host_state_');
      Hive.init(temp.path);
      final box = await Hive.openBox<dynamic>('hiker_state_test');
      state = HikerHostStateStore(settingsBox: box);
    });

    tearDown(() async {
      HikerRuntimeVariables.clearAll();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    test('持久 Item 支持读写、空值删除和默认回退', () async {
      expect(state.getStored('item_missing', 'fallback'), 'fallback');
      await state.setStored('item_value', '中文');
      expect(state.getStored('item_value', ''), '中文');
      await state.setStored('item_value', null);
      expect(state.getStored('item_value', 'deleted'), 'deleted');
    });

    test('临时变量按规则隔离并序列化对象', () {
      const rule = '状态测试';
      state
        ..putVariable('hiker.var.my.$rule@text', 'a')
        ..putVariable('hiker.var.my.$rule@json', {'a': 1})
        ..putVariable('hiker.var.global.other', 'b');

      expect(
        state.getVariable('hiker.var.my.$rule@text', ''),
        'a',
      );
      expect(
        state.getVariable('hiker.var.my.$rule@json', ''),
        '{"a":1}',
      );
      expect(state.listMyVarKeys(rule), containsAll(['text', 'json']));
      expect(
        state.listMyVarKeys(rule).where((key) => key.contains('global')),
        isEmpty,
      );

      state.clearVariable('hiker.var.my.$rule@text');
      expect(state.getVariable('hiker.var.my.$rule@text', 'gone'), 'gone');
      state
        ..clearVariable('hiker.var.my.$rule@json')
        ..clearVariable('hiker.var.global.other');
    });

    test('全局 Map 与 Cookie 保持海阔行为', () {
      expect(state.hasGlobal('missing-global'), isFalse);
      expect(state.putGlobal('global-a', 1), 1);
      expect(state.hasGlobal('global-a'), isTrue);
      expect(state.getGlobal('global-a'), 1);
      expect(
        state.globalEntries(),
        contains(equals({'key': 'global-a', 'value': 1})),
      );
      expect(state.removeGlobal('global-a'), 1);

      state
        ..storeCookie('example.test', 'a=1; Path=/')
        ..storeCookie('example.test', 'b=2')
        ..storeCookie('example.test', 'invalid');
      expect(state.cookieHeader('example.test'), 'a=1; b=2');
    });

    test('WebView 与 JS 宿主共享同一份临时变量', () {
      state.putVariable('hiker.var.global.shi_kind', 'detail');

      expect(HikerRuntimeVariables.getGlobal('shi_kind'), 'detail');
      expect(
        HikerRuntimeVariables.globalSnapshot(),
        containsPair('shi_kind', 'detail'),
      );

      HikerRuntimeVariables.putGlobal('shi_pid', 'poem-42');
      expect(
        state.getVariable('hiker.var.global.shi_pid', ''),
        'poem-42',
      );

      HikerRuntimeVariables.clearGlobal('shi_kind');
      expect(
        state.getVariable('hiker.var.global.shi_kind', 'missing'),
        'missing',
      );
    });
  });
}
