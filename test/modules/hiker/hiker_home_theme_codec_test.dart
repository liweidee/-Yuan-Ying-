import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_theme_codec.dart';

void main() {
  test('默认主题包含个人入口、源影快捷入口和常用小程序', () {
    final theme = HikerHomeTheme.builtInDefault();
    final urls = theme.modules.map((item) => item.url).toSet();
    expect(
      urls,
      containsAll(<String>['hiker://collection', 'hiker://history']),
    );
    expect(
      theme.modules.where(
        (item) =>
            item.url == 'hiker://hksetting' ||
            (item.type == 'icon_5' && item.url == 'hiker://home'),
      ),
      isEmpty,
    );
    expect(
      theme.modules
          .where((item) => item.type == 'icon_5')
          .map((item) => item.title),
      orderedEquals(<String>['收藏', '历史', '下载', '主题']),
    );
    expect(theme.modules.any((item) => item.usesRecentRules), isTrue);
    expect(theme.settings['topPic'], 'hiker://images/home_pic2');
    expect(theme.settings['hitokotoSwitch'], isTrue);
    expect(theme.settings['maxHomeCount'], 12);
    expect(
      theme.modules.map((item) => item.name),
      containsAll(<String>[
        '下载',
        '收藏卡片',
        '小程序卡片',
        '影视首页',
        '浏览',
        '直播',
        '本地文件',
      ]),
    );
    final appEntries = theme.modules
        .where((item) => item.url.startsWith('hiker://app@'))
        .toList(growable: false);
    expect(
      appEntries.map((item) => item.url),
      orderedEquals(<String>[
        'hiker://app@home',
        'hiker://app@localFile',
        'hiker://app@live',
        'hiker://app@browser',
      ]),
    );
    expect(
      appEntries.map((item) => item.type),
      orderedEquals(<String>[
        'card_pic_2_2',
        'card_pic_2',
        'card_pic_2_2_left',
        'card_pic_2_2_left',
      ]),
    );
    expect(urls, isNot(contains('https://haikuoshijie.cn')));
    expect(urls, isNot(contains('https://rebang.today/')));
  });

  test('按钮点击脚本内部引用 getLastRules 不会被误判为最近访问栏', () {
    const recent = HikerHomeModule(
      name: '常用小程序',
      pattern: 2,
      code: 'var rules=getLastRules(12); rules',
    );
    const commonButton = HikerHomeModule(
      name: '常用',
      pattern: 2,
      code: '''
function openManager() {
  var rules = getLastRules(16);
  return rules;
}
return [{title: '常用', col_type: 'icon_4_card', url: 'hiker://home'}];
''',
    );
    const direct = HikerHomeModule(
      name: '最近',
      pattern: 2,
      code: 'getLastRules(8)',
    );
    expect(recent.usesRecentRules, isTrue);
    expect(direct.usesRecentRules, isTrue);
    expect(commonButton.usesRecentRules, isFalse);
  });

  test('解析海阔 my_home_theme 分享口令并保留模块与设置', () {
    final data = <String, dynamic>{
      'Date': '2026-01-01 12:00:00',
      'Name': '海阔测试主题',
      'BookmarksList': <Map<String, dynamic>>[
        <String, dynamic>{
          'name': '收藏',
          'title': '收藏',
          'url': 'hiker://collection',
          'icon': 'hiker://images/home_collection',
          'type': 'icon_5',
        },
        <String, dynamic>{
          'name': '自定义',
          'pattern': 2,
          'code': 'getLastRules(12)',
        },
      ],
      'SettingConfig': <String, dynamic>{'homeTitle': '我的首页'},
    };
    final encoded = base64Encode(utf8.encode(jsonEncode(data)));
    final text = '海阔视界，我的主页「海阔测试主题」主题￥my_home_theme￥$encoded';
    final themes = HikerHomeThemeCodec.decode(text);
    expect(themes, hasLength(1));
    expect(themes.single.name, '海阔测试主题');
    expect(themes.single.modules, hasLength(2));
    expect(themes.single.modules.first.url, 'hiker://collection');
    expect(themes.single.modules.last.usesRecentRules, isTrue);
    expect(themes.single.settings['homeTitle'], '我的首页');
  });

  test('支持 NewPlanConfigFile themeList 且兼容字符串字段', () {
    final data = <String, dynamic>{
      'apply': 0,
      'version': 2,
      'themeList': <Map<String, dynamic>>[
        <String, dynamic>{
          'name': '主题一',
          'BookmarksList': jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'name': '历史',
              'title': '历史',
              'url': 'hiker://history',
              'type': 'icon_5',
            },
          ]),
          'SettingConfig': '{"homeTitle":"我的首页"}',
        },
      ],
    };
    final themes = HikerHomeThemeCodec.decode(jsonEncode(data));
    expect(themes.single.name, '主题一');
    expect(themes.single.modules.single.url, 'hiker://history');
    expect(themes.single.settings['homeTitle'], '我的首页');
  });

  test('导出格式可被源码重新导入', () {
    final source = HikerHomeTheme.builtInDefault();
    final text = source.toHikerShareText();
    expect(text, contains(HikerHomeThemeCodec.themeMarker));
    final imported = HikerHomeThemeCodec.decode(text).single;
    expect(imported.modules.length, source.modules.length);
    expect(imported.modules.first.url, source.modules.first.url);
  });

  test('导出结构与 883 home.js 一致并省略默认值', () {
    final source = HikerHomeTheme.builtInDefault().copyWith(
      modules: [
        ...HikerHomeTheme.builtInDefault().modules,
        const HikerHomeModule(
          name: '关闭项',
          title: '不导出',
          status: false,
        ),
      ],
    );
    final text = source.toHikerShareText();
    final encoded = text.split(HikerHomeThemeCodec.themeMarker).last;
    final data =
        jsonDecode(utf8.decode(base64Decode(encoded))) as Map<String, dynamic>;
    final modules = data['BookmarksList'] as List<dynamic>;

    expect(
      data.keys,
      containsAll(['Date', 'Name', 'BookmarksList', 'SettingConfig']),
    );
    expect(data['Name'], source.name);
    final settings = data['SettingConfig'] as Map<String, dynamic>;
    expect(settings['topPic'], 'hiker://images/home_pic2');
    expect(settings['maxHomeCount'], 12);
    expect(settings.containsKey('homeTitle'), isFalse);
    expect(settings.containsKey('recentCount'), isFalse);
    expect(modules, hasLength(source.modules.length));
    for (final module in modules.cast<Map<String, dynamic>>()) {
      if (module['pattern'] == 0) expect(module['pattern'], isNot(0));
      expect(module['status'], isNot(true));
      expect(module['type'], isNot('icon_small_4'));
    }

    final filtered = HikerHomeThemeCodec.encodeTheme(source, enabledOnly: true);
    final filteredData =
        jsonDecode(
              utf8.decode(
                base64Decode(
                  filtered.split(HikerHomeThemeCodec.themeMarker).last,
                ),
              ),
            )
            as Map<String, dynamic>;
    expect(
      (filteredData['BookmarksList'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .any((item) => item['name'] == '关闭项'),
      isFalse,
    );
  });

  test('单项元素口令保持分组字段并可单独导入', () {
    const group = HikerHomeModule(
      name: '首页分组',
      pattern: 3,
      foldStatus: false,
      mark: '首页',
      children: [
        HikerHomeModule(name: '收藏子项', title: '收藏', url: 'hiker://collection'),
      ],
    );
    final token = HikerHomeThemeCodec.encodeModule(group);
    expect(token, contains(HikerHomeThemeCodec.singleMarker));
    expect(HikerHomeThemeCodec.isSingleShare(token), isTrue);

    final decoded = HikerHomeThemeCodec.decodeSingleModule(token);
    expect(decoded.pattern, 3);
    expect(decoded.foldStatus, isFalse);
    expect(decoded.mark, '首页');
    expect(decoded.children.single.name, '收藏子项');
  });

  test('海阔导入补齐模式默认值、规范化变量类型并校验模块 ID', () {
    final source = <String, dynamic>{
      'Date': '2026-12-16 12:00:00',
      'Name': '类型测试',
      'BookmarksList': [
        {'name': '代码', 'pattern': 2, 'code': '[]'},
        {'name': '书签组', 'pattern': 3, 'list': <dynamic>[]},
      ],
      'SettingConfig': {
        'maxHomeCount': '18',
        'hitokotoSwitch': 'false',
        'topPic': 'https://example.com/logo.png',
      },
    };
    final token =
        '海阔视界，我的主页「类型测试」主题${HikerHomeThemeCodec.themeMarker}'
        '${base64Encode(utf8.encode(jsonEncode(source)))}';
    final theme = HikerHomeThemeCodec.decode(token).single;

    expect(theme.modules.first.title, '');
    expect(theme.modules.first.status, isTrue);
    expect(theme.modules.last.foldStatus, isTrue);
    expect(theme.settings['maxHomeCount'], 18);
    expect(theme.settings['hitokotoSwitch'], isFalse);
    expect(theme.settings['avatarPic'], '');
    expect(
      HikerHomeTheme.validateModuleName('非法 名称', roots: theme.modules),
      isNotNull,
    );
    expect(
      HikerHomeTheme.validateModuleName(
        '重复',
        roots: const [
          HikerHomeModule(name: '重复'),
        ],
      ),
      isNotNull,
    );
    expect(
      HikerHomeTheme.validateModuleName('中文_2', roots: theme.modules),
      isNull,
    );
  });

  test('无法展开的云端口令给出明确错误', () {
    expect(
      () => HikerHomeThemeCodec.decode('主题￥sharePaste￥https://example.com'),
      throwsA(isA<HikerHomeThemeImportException>()),
    );
  });
}
