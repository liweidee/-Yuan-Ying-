import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/music/models/direct_music_playlist.dart';
import 'package:yuanying/modules/video/controllers/intro_controller.dart';
import 'package:yuanying/t4/models/video_detail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Hiker 音频播放列表接入外部收藏回调且不记录原生历史', () {
    var favorite = true;
    Future<bool> toggle() async {
      favorite = !favorite;
      return favorite;
    }

    final playlist = DirectMusicPlaylist.fromArguments({
      'directSourceKind': 'hiker',
      'directSupportsFavorite': false,
      'directSupportsHistory': false,
      'directFavoriteInitial': true,
      'directFavoriteToggler': toggle,
      'directTitle': '测试音频',
      'directPlaylist': [
        {'title': '第一集', 'url': 'https://example.com/audio.mp3'},
      ],
    });

    expect(playlist, isNotNull);
    expect(playlist!.supportsFavorite, isTrue);
    expect(playlist.supportsHistory, isFalse);
    expect(playlist.favoriteInitial, isTrue);
    expect(playlist.favoriteToggler, same(toggle));
  });

  testWidgets('Hiker 视频详情收藏走外部小程序收藏回调', (tester) async {
    var favorite = true;
    var calls = 0;
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(),
      ),
    );
    final controller = IntroController()
      ..setPlaybackCapabilities(
        supportsFavorite: false,
        supportsHistory: false,
        favoriteToggler: () async {
          calls++;
          favorite = !favorite;
          return favorite;
        },
        externalFavoriteInitial: favorite,
      )
      ..setVideoDetail(
        VideoDetail(
          vodId: 'hiker_video',
          vodName: '测试视频',
          vodPic: '',
        ),
      );

    expect(controller.supportsFavorite, isTrue);
    expect(controller.usesExternalFavorite, isTrue);
    expect(controller.supportsHistory, isFalse);
    expect(controller.isFavorite.value, isTrue);

    await controller.toggleFavorite();
    await tester.pump();
    expect(calls, 1);
    expect(controller.isFavorite.value, isFalse);
    controller.setVideoDetail(
      VideoDetail(
        vodId: 'hiker_video',
        vodName: '测试视频',
        vodPic: '',
      ),
    );
    expect(
      controller.isFavorite.value,
      isFalse,
      reason: '切集/重载详情不应把外部收藏状态恢复成初始化时的旧值',
    );

    SmartDialog.dismiss();
    await tester.pump(const Duration(seconds: 3));
  });

  group('详情页媒体收藏桥接', () {
    late Directory temp;
    late HikerRuleStore ruleStore;
    late HikerContentActivityStore activityStore;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('hiker_favorite_bridge_');
      Hive.init(temp.path);
      ruleStore = await HikerRuleStore.open(root: temp);
      activityStore = await HikerContentActivityStore.open();
    });

    tearDown(() async {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    Future<void> verifyBridge(
      WidgetTester tester, {
      required String routeName,
      required String routeText,
      required Map<String, dynamic> itemRaw,
      bool expectDirectFlags = true,
    }) async {
      addTearDown(Get.reset);
      Map<String, dynamic>? routeArguments;
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('HIKER_HOME')),
          getPages: [
            GetPage(
              name: routeName,
              page: () {
                routeArguments = Map<String, dynamic>.from(
                  Get.arguments as Map,
                );
                return Scaffold(body: Text(routeText));
              },
            ),
          ],
        ),
      );
      const rule = HikerRule(
        raw: {
          'title': '媒体收藏桥接',
          'url': 'https://example.com/home',
          'detail_find_rule': 'js:setResult([])',
        },
      );
      final item = HikerItem(raw: itemRaw);
      final controller = HikerContentController(
        rule,
        ruleStore,
        runtime: _StaticItemsRuntime(ruleStore, [item]),
        activityStore: activityStore,
      );
      await tester.runAsync(
        () => controller.openUrl(
          'https://example.com/detail/1',
          itemTitle: '测试详情',
        ),
      );
      expect(controller.hasCurrentContent.value, isTrue);
      expect(activityStore.history, hasLength(1));

      final openRoute = controller.openItem(item);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(routeText), findsOneWidget);
      if (expectDirectFlags) {
        expect(routeArguments?['directSupportsFavorite'], isFalse);
        expect(routeArguments?['directSupportsHistory'], isFalse);
      }
      final toggler =
          routeArguments?['directFavoriteToggler'] as Future<bool> Function()?;
      expect(toggler, isNotNull);
      expect(routeArguments?['directFavoriteInitial'], isFalse);

      final collected = await tester.runAsync(() => toggler!());
      expect(collected, isTrue);
      expect(controller.isCurrentContentCollected.value, isTrue);
      expect(activityStore.collections, hasLength(1));
      expect(
        activityStore.collections.single.url,
        'https://example.com/detail/1',
      );
      expect(activityStore.history, hasLength(1));
      expect(controller.isCurrentContentCollected.value, isTrue);

      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await openRoute;
      await tester.pumpWidget(const SizedBox.shrink());
    }

    testWidgets('视频详情页收藏写回小程序内容收藏', (tester) async {
      await verifyBridge(
        tester,
        routeName: AppPages.detail,
        routeText: 'HIKER_VIDEO',
        itemRaw: {
          'title': '测试视频',
          'url': 'https://cdn.example.com/video.mp4',
          'pic': 'https://img.example/video.jpg',
          'col_type': 'movie_1',
        },
      );
    });

    testWidgets('音频播放页收藏写回小程序内容收藏', (tester) async {
      await verifyBridge(
        tester,
        routeName: AppPages.musicPlayer,
        routeText: 'HIKER_AUDIO',
        itemRaw: {
          'title': '测试音频',
          'url': 'https://cdn.example.com/audio.mp3',
          'pic': 'https://img.example/audio.jpg',
          'col_type': 'movie_1',
        },
      );
    });

    testWidgets('漫画阅读页收藏写回小程序内容收藏', (tester) async {
      await verifyBridge(
        tester,
        routeName: AppPages.mangaReader,
        routeText: 'HIKER_MANGA',
        expectDirectFlags: false,
        itemRaw: {
          'title': '测试漫画',
          'url': 'pics://https://img.example/1.jpg&&https://img.example/2.jpg',
          'col_type': 'movie_1',
        },
      );
    });
  });
}

class _StaticItemsRuntime extends HikerRuntimeService {
  _StaticItemsRuntime(super.store, this.items);

  final List<HikerItem> items;

  @override
  Future<HikerExecutionResult> execute(HikerExecutionContext context) async {
    return HikerExecutionResult(
      rawResult: {
        'data': [for (final item in items) item.raw],
      },
      items: items,
    );
  }
}
