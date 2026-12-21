import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_playback_target.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';

void main() {
  late Directory temp;
  late HikerRuleStore store;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('hiker_lazy_media_');
    Hive.init(temp.path);
    store = await HikerRuleStore.open(root: temp);
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('解析 lazyRule 的 isVideo 标记与紧凑请求头', () {
    final entry = HikerPlaybackTarget.parseMediaEntry(
      'https://cdn.example.com/stream?id=7#isVideo=true#;'
      '{User-Agent@Mozilla/5.0&&Referer@https://example.com/}',
    );
    expect(entry, isNotNull);
    expect(entry!.url, 'https://cdn.example.com/stream?id=7');
    expect(entry.headers['User-Agent'], 'Mozilla/5.0');
    expect(entry.headers['Referer'], 'https://example.com/');
  });

  testWidgets('lazyRule 返回 isVideo 地址时交给通用视频详情页', (tester) async {
    const directUrl = 'https://cdn.example.com/stream?id=7';
    const rule = HikerRule(
      raw: {
        'title': 'lazy 播放接管',
        'url': 'hiker://empty',
        'find_rule': 'js:setResult([])',
        'detail_find_rule': 'js:returnTarget()',
      },
    );
    final runtime = _LazyPlaybackRuntime(
      store,
      target: '$directUrl#isVideo=true#',
    );
    final controller = HikerContentController(rule, store, runtime: runtime);
    Map<String, dynamic>? routeArguments;
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('播放测试首页')),
        getPages: [
          GetPage(
            name: AppPages.detail,
            page: () {
              routeArguments = Map<String, dynamic>.from(
                Get.arguments as Map,
              );
              return const Scaffold(body: Text('通用视频详情页'));
            },
          ),
        ],
      ),
    );
    await tester.pump();

    unawaited(
      controller.openItem(
        const HikerItem(
          raw: {
            'title': '第1集',
            'url':
                '#noLoading#@lazyRule=.js:(() => {'
                'return "$directUrl#isVideo=true#";'
                '})()',
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(runtime.evalCount, 1);
    expect(
      runtime.lastEvalScript,
      contains('$directUrl#isVideo=true#'),
    );
    expect(routeArguments, isNotNull);
    expect(routeArguments!['directUrl'], directUrl);
    expect(routeArguments!['directTitle'], '第1集');
    expect(routeArguments!['isDirectPushMode'], isTrue);
    expect(routeArguments!['directSourceKind'], 'hiker');
  });
}

class _LazyPlaybackRuntime extends HikerRuntimeService {
  _LazyPlaybackRuntime(super.store, {required this.target});

  final String target;
  int evalCount = 0;
  String? lastEvalScript;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    if (context.type == HikerExecutionType.eval) {
      evalCount++;
      lastEvalScript = context.scriptOverride;
      return HikerExecutionResult(actionUrl: target);
    }
    return const HikerExecutionResult();
  }
}
