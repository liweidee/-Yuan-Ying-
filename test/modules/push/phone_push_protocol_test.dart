import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_live_config.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_config.dart';

void main() {
  group('PhonePushProtocol', () {
    test('解析播放请求和模式', () {
      final result = PhonePushProtocol.parse({
        'do': 'push',
        'url': ' https://example.com/video.mp4 ',
        'mode': 'direct',
      });

      expect(result.isSuccess, isTrue);
      expect(result.command!.action, PhonePushActionKind.push);
      expect(result.command!.content, 'https://example.com/video.mp4');
      expect(result.command!.mode, PhonePushMode.direct);
    });

    test('保留远程输入空格并拒绝空输入', () {
      final nonEmpty = PhonePushProtocol.parse({
        'do': 'input',
        'text': '  hello ',
      });
      expect(nonEmpty.command!.content, '  hello ');

      final empty = PhonePushProtocol.parse({'do': 'input', 'text': ''});
      expect(empty.isSuccess, isFalse);
      expect(empty.errorCode, 'empty_input');
    });

    test('接口推送读取名称与地址', () {
      final result = PhonePushProtocol.parse({
        'do': 'setting',
        'name': '测试接口',
        'text': 'https://example.com/api.php/provide/vod',
      });

      expect(result.isSuccess, isTrue);
      expect(result.command!.name, '测试接口');
      expect(
        result.command!.content,
        'https://example.com/api.php/provide/vod',
      );
    });

    test('直播配置读取名称、地址和高级参数', () {
      final result = PhonePushProtocol.parse({
        'do': 'live',
        'name': '测试直播',
        'url': 'https://example.com/live.txt',
        'ua': 'TestUA',
        'epg': 'https://example.com/epg.xml',
        'logo': 'https://example.com/logo.png',
      });

      expect(result.isSuccess, isTrue);
      expect(result.command!.action, PhonePushActionKind.live);
      expect(result.command!.name, '测试直播');
      expect(result.command!.content, 'https://example.com/live.txt');
      expect(result.command!.ua, 'TestUA');
      expect(result.command!.epg, 'https://example.com/epg.xml');
      expect(result.command!.logo, 'https://example.com/logo.png');
    });

    test('直播配置拒绝空地址和非 HTTP 地址', () {
      final empty = PhonePushProtocol.parse({'do': 'live', 'url': ''});
      expect(empty.isSuccess, isFalse);
      expect(empty.errorCode, 'empty_live_url');

      final local = PhonePushProtocol.parse({
        'do': 'live',
        'url': 'file:///live.txt',
      });
      expect(local.isSuccess, isFalse);
      expect(local.errorCode, 'invalid_live_url');
    });

    test('未知动作返回明确错误', () {
      final result = PhonePushProtocol.parse({'do': 'unknown'});
      expect(result.isSuccess, isFalse);
      expect(result.errorCode, 'unsupported_action');
    });

    test('action 可作为 do 的兼容别名', () {
      final result = PhonePushProtocol.parse({
        'action': 'search',
        'word': '庆余年',
      });
      expect(result.isSuccess, isTrue);
      expect(result.command!.action, PhonePushActionKind.search);
      expect(result.command!.content, '庆余年');
    });

    test('接口预填数据只消费一次并可主动丢弃', () {
      PhonePushPendingConfig.put('测试接口', 'https://example.com/api');
      expect(PhonePushPendingConfig.peek()?.$1, '测试接口');
      expect(PhonePushPendingConfig.consume()?.$2, 'https://example.com/api');
      expect(PhonePushPendingConfig.peek(), isNull);

      PhonePushPendingConfig.put('另一个接口', 'https://example.com/other');
      PhonePushPendingConfig.discard();
      expect(PhonePushPendingConfig.peek(), isNull);
    });

    test('直播配置预填提供默认名称且只消费一次', () {
      PhonePushPendingLiveConfig.put(
        name: '',
        url: 'https://example.com/live.txt',
      );
      expect(PhonePushPendingLiveConfig.peek()?.name, '手机推送直播源');
      expect(
        PhonePushPendingLiveConfig.consume()?.url,
        'https://example.com/live.txt',
      );
      expect(PhonePushPendingLiveConfig.peek(), isNull);
    });
  });
}
