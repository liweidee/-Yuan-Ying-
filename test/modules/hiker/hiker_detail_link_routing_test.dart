import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';

class _DetailLinkRuntime extends HikerRuntimeService {
  _DetailLinkRuntime(super.store);

  int detailCalls = 0;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.home) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '根页入口',
              'url': 'https://example.com/home',
              'col_type': 'text_1',
            },
          ),
        ],
      );
    }
    if (context.type == HikerExecutionType.detail) {
      detailCalls++;
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '夸克网盘',
              'url': 'https://pan.quark.cn/s/example',
              'col_type': 'text_center_1',
            },
          ),
        ],
      );
    }
    return const HikerExecutionResult(items: []);
  }
}

class _TwoActionRuntime extends HikerRuntimeService {
  _TwoActionRuntime(super.store);

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.detail) {
      return const HikerExecutionResult(
        items: [
          HikerItem(
            raw: {
              'title': '夸克网盘',
              'url': 'https://pan.quark.cn/s/example',
              'col_type': 'text_center_1',
            },
          ),
          HikerItem(
            raw: {
              'title': '百度网盘',
              'url': 'https://pan.baidu.com/s/example',
              'col_type': 'text_center_1',
            },
          ),
        ],
      );
    }
    return const HikerExecutionResult(items: []);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late HikerRuleStore store;
  late HikerContentActivityStore activity;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_detail_link_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
    activity = await HikerContentActivityStore.open();
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('详情页中的普通网盘链接不再二次套用 detail_find_rule', () async {
    const rule = HikerRule(
      raw: {
        'title': '分享迷',
        'url': 'https://example.com/list',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    final runtime = _DetailLinkRuntime(store);
    final controller = HikerContentController(
      rule,
      store,
      runtime: runtime,
      activityStore: activity,
    );

    await controller.openUrl(
      'https://example.com/article/1',
      itemTitle: '文章详情',
    );
    expect(runtime.detailCalls, 1);
    expect(controller.items.single.url, 'https://pan.quark.cn/s/example');

    await controller.openItem(controller.items.single);

    expect(runtime.detailCalls, 1);
    expect(controller.currentUrl, 'https://example.com/article/1');
  });

  test('点击文字链接后只保留最后点击项为选中态', () async {
    const rule = HikerRule(
      raw: {
        'title': '分享迷',
        'url': 'https://example.com/list',
        'detail_find_rule': 'js:setResult([])',
      },
    );
    final controller = HikerContentController(
      rule,
      store,
      runtime: _TwoActionRuntime(store),
      activityStore: activity,
    );
    await controller.openUrl(
      'https://example.com/articles/1632.html',
      itemTitle: '文章详情',
    );
    expect(controller.items, hasLength(2));

    await controller.openItem(controller.items[0]);
    expect(controller.items[0].selected, isTrue);
    expect(controller.items[1].selected, isFalse);

    await controller.openItem(controller.items[1]);
    expect(controller.items[0].selected, isFalse);
    expect(controller.items[1].selected, isTrue);
  });

  test('小程序进入通用 WebView 时沿用规则 UA，未声明时默认移动端', () {
    const mobileRule = HikerRule(
      raw: {'title': '移动规则', 'url': 'https://example.com', 'ua': 'mobile'},
    );
    const pcRule = HikerRule(
      raw: {'title': '桌面规则', 'url': 'https://example.com', 'ua': 'pc'},
    );
    const defaultRule = HikerRule(
      raw: {'title': '默认规则', 'url': 'https://example.com'},
    );
    const customUa = 'CustomUA/1.0 Mozilla/5.0';
    const customRule = HikerRule(
      raw: {
        'title': '自定义规则',
        'url': 'https://example.com',
        'ua': customUa,
      },
    );

    expect(hikerWebViewUserAgent(mobileRule), HikerScriptBuilder.mobileUa);
    expect(hikerWebViewUserAgent(pcRule), HikerScriptBuilder.pcUa);
    expect(hikerWebViewUserAgent(defaultRule), HikerScriptBuilder.mobileUa);
    expect(hikerWebViewUserAgent(customRule), customUa);
  });

  test('hiker://page 子页属于二级页，返回根页后恢复主底栏条件', () async {
    const rule = HikerRule(
      raw: {
        'title': '子页底栏规则',
        'url': 'https://example.com/home',
        'find_rule': 'js:setResult([])',
        'pages': [
          {'name': '子页面', 'path': 'sub', 'rule': 'js:setResult([])'},
        ],
      },
    );
    final controller = HikerContentController(
      rule,
      store,
      runtime: _DetailLinkRuntime(store),
      activityStore: activity,
    );
    final items = controller.items;
    controller.onInit();
    for (var attempt = 0; attempt < 20 && items.isEmpty; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(items.single.title, '根页入口');

    await controller.openUrl('hiker://page/sub');
    expect(controller.pageRule?.path, 'sub');
    expect(controller.isSecondaryPage, isTrue);

    await controller.goBack();
    expect(controller.pageRule, isNull);
    expect(controller.isSecondaryPage, isFalse);
    expect(controller.items.single.title, '根页入口');
  });
}
