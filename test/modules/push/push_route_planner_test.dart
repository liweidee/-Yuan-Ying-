import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/push_route_planner.dart';

void main() {
  const agentSite = <String, dynamic>{
    'key': 'push_agent',
    'name': 'push_agent',
    'type': 4,
    'api': 'http://example.com/api.php/provide/vod?pwd=secret',
  };

  group('PushRoutePlanner', () {
    test('明显媒体地址自动走直链详情', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'https://cdn.example.com/video.m3u8?token=1',
        mode: PhonePushMode.auto,
        controllerTag: 'tag-direct',
        pushAgentSite: agentSite,
      );

      expect(result.isSuccess, isTrue);
      expect(result.plan!.route, AppPages.detail);
      expect(result.plan!.arguments['isPush'], isTrue);
      expect(
        result.plan!.arguments['directUrl'],
        'https://cdn.example.com/video.m3u8?token=1',
      );
      expect(result.plan!.arguments['_controllerTag'], 'tag-direct');
    });

    test('非媒体 HTTP 地址自动交给 push_agent', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'https://pan.example.com/s/share-id',
        mode: PhonePushMode.auto,
        controllerTag: 'tag-agent',
        pushAgentSite: agentSite,
      );

      expect(result.isSuccess, isTrue);
      expect(
        result.plan!.arguments['vodId'],
        'https://pan.example.com/s/share-id',
      );
      expect(result.plan!.arguments['pwd'], 'secret');
      expect(result.plan!.arguments['phonePushAutoPlay'], isTrue);
      expect(result.plan!.arguments['_controllerTag'], 'tag-agent');
    });

    test('显式网盘模式缺少 push_agent 时返回明确错误', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'https://pan.example.com/s/share-id',
        mode: PhonePushMode.agent,
        controllerTag: 'tag-missing-agent',
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorCode, 'push_agent_missing');
    });

    test('磁力链接生成磁力详情参数', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'magnet:?xt=urn:btih:abcdef',
        mode: PhonePushMode.auto,
        controllerTag: 'tag-magnet',
      );

      expect(result.isSuccess, isTrue);
      expect(result.plan!.arguments['isMagnetMode'], isTrue);
      expect(
        result.plan!.arguments['magnetUrl'],
        'magnet:?xt=urn:btih:abcdef',
      );
      expect(result.plan!.arguments['magnetAutoPlay'], isTrue);
    });

    test('手机推送拒绝本机文件路径', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'file:///storage/emulated/0/video.mp4',
        mode: PhonePushMode.direct,
        controllerTag: 'tag-file',
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorCode, 'local_file_not_allowed');
    });

    test('显式直链模式拒绝磁力链接', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'magnet:?xt=urn:btih:abcdef',
        mode: PhonePushMode.direct,
        controllerTag: 'tag-direct-magnet',
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorCode, 'invalid_direct_url');
    });

    test('显式网盘模式拒绝磁力链接', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'magnet:?xt=urn:btih:abcdef',
        mode: PhonePushMode.agent,
        controllerTag: 'tag-agent-magnet',
        pushAgentSite: agentSite,
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorCode, 'invalid_agent_url');
    });

    test('多行内容只取第一个非空行', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: '\n  \nhttps://cdn.example.com/a.mp4\n第二行',
        mode: PhonePushMode.direct,
        controllerTag: 'tag-lines',
      );

      expect(
        result.plan!.arguments['directUrl'],
        'https://cdn.example.com/a.mp4',
      );
    });

    test('无 push_agent 时非媒体 HTTP 链接回退直链', () {
      final result = PushRoutePlanner.planPlayback(
        rawContent: 'https://cdn.example.com/live/stream',
        mode: PhonePushMode.auto,
        controllerTag: 'tag-fallback',
      );

      expect(result.isSuccess, isTrue);
      expect(result.plan!.arguments['isPush'], isTrue);
      expect(
        result.plan!.arguments['directUrl'],
        'https://cdn.example.com/live/stream',
      );
    });
  });
}
