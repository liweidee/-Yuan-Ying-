import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/models/live_channel.dart';

void main() {
  group('LiveChannel 多线路', () {
    test('过滤空地址并保持线路顺序', () {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1.m3u8', ' ', 'http://b/1.m3u8'],
      );

      expect(channel.urls, ['http://a/1.m3u8', 'http://b/1.m3u8']);
      expect(channel.currentUrl, 'http://a/1.m3u8');
      expect(channel.url, channel.currentUrl);
    });

    test('向前轮换且末条不回头', () {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1.m3u8', 'http://b/1.m3u8'],
      );

      expect(channel.rotateUrl(), isTrue);
      expect(channel.currentUrl, 'http://b/1.m3u8');
      expect(channel.rotateUrl(), isFalse);
      expect(channel.currentUrl, 'http://b/1.m3u8');
    });

    test('越界索引读取时夹到合法范围', () {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1.m3u8', 'http://b/1.m3u8'],
        currentUrlIndex: 99,
      );

      expect(channel.currentUrl, 'http://b/1.m3u8');
    });

    test('旧 url 格式可反序列化', () {
      final channel = LiveChannel.fromJson({
        'name': 'CCTV1',
        'url': 'http://a/1.m3u8',
        'group': '央视',
      });

      expect(channel.urls, ['http://a/1.m3u8']);
      expect(channel.group, '央视');
    });

    test('新 urls 格式往返不丢失线路', () {
      final channel = LiveChannel(
        name: 'CCTV1',
        urls: ['http://a/1.m3u8', 'http://b/1.m3u8?token=x'],
        group: '央视',
        logo: 'http://logo',
        tvgId: 'cctv1',
        tvgName: 'CCTV-1',
      );

      final restored = LiveChannel.fromJson(channel.toJson());
      expect(restored.urls, channel.urls);
      expect(restored.group, channel.group);
      expect(restored.logo, channel.logo);
      expect(restored.tvgId, channel.tvgId);
      expect(restored.tvgName, channel.tvgName);
    });

    test('空线路频道 currentUrl 为空', () {
      final channel = LiveChannel(name: '空频道', urls: const []);

      expect(channel.currentUrl, isEmpty);
      expect(channel.rotateUrl(), isFalse);
    });
  });
}
