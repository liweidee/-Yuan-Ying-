import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/phone_push_inbox.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_live_config.dart';

void main() {
  testWidgets('手机直链推送能够进入详情路由并传递预期参数', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
            name: '/',
            page: () => const Scaffold(body: Text('home')),
          ),
          GetPage(
            name: AppPages.detail,
            page: () => const _DetailProbe(),
          ),
          GetPage(
            name: AppPages.liveConfig,
            page: () => const _LiveConfigProbe(),
          ),
        ],
      ),
    );

    final result = await PhonePushInbox.instance.handle(
      const PhonePushCommand(
        action: PhonePushActionKind.push,
        content: 'https://cdn.example.com/video.m3u8',
        mode: PhonePushMode.direct,
      ),
    );
    await tester.pumpAndSettle();

    expect(result.statusCode, 200);
    expect(find.text('detail-route'), findsOneWidget);
    final args = Get.arguments as Map;
    expect(args['isPush'], isTrue);
    expect(args['directUrl'], 'https://cdn.example.com/video.m3u8');
    expect(args['_controllerTag'], startsWith('phone_push_'));

    Get.back<void>();
    await tester.pumpAndSettle();

    final liveResult = await PhonePushInbox.instance.handle(
      const PhonePushCommand(
        action: PhonePushActionKind.live,
        content: 'https://example.com/live.txt',
        name: '手机直播',
        ua: 'TestUA',
      ),
    );
    await tester.pumpAndSettle();

    expect(liveResult.statusCode, 200);
    expect(find.text('live-config-route'), findsOneWidget);
    final pending = PhonePushPendingLiveConfig.peek();
    expect(pending?.name, '手机直播');
    expect(pending?.url, 'https://example.com/live.txt');
    expect(pending?.ua, 'TestUA');
  });
}

class _DetailProbe extends StatelessWidget {
  const _DetailProbe();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Text('detail-route'));
  }
}

class _LiveConfigProbe extends StatelessWidget {
  const _LiveConfigProbe();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Text('live-config-route'));
  }
}
