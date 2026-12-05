import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/live/services/live_parser_service.dart';

void main() {
  group('TXT 多线路解析', () {
    test('标准分组、单线路与同行多线路', () {
      final channels = LiveParserService.parse('''
央视,#genre#
CCTV1,http://a/1.m3u8
CCTV5,http://a/5.m3u8,http://b/5.m3u8
卫视,#genre#
湖南卫视,http://c/hn.flv
''');

      expect(channels.map((channel) => channel.name), [
        'CCTV1',
        'CCTV5',
        '湖南卫视',
      ]);
      expect(channels[0].group, '央视');
      expect(channels[0].urls, ['http://a/1.m3u8']);
      expect(channels[1].urls, ['http://a/5.m3u8', 'http://b/5.m3u8']);
      expect(channels[2].group, '卫视');
    });

    test('中文逗号分隔线路', () {
      final channels = LiveParserService.parse(
        '测试台,http://a/1.m3u8，http://b/1.m3u8',
      );

      expect(channels.single.urls, ['http://a/1.m3u8', 'http://b/1.m3u8']);
      expect(channels.single.group, '默认分组');
    });

    test('同组同名合并并保持首次 URL 顺序', () {
      final channels = LiveParserService.parse('''
通用,#genre#
CCTV1,http://a/1.m3u8
CCTV1,http://b/1.m3u8,http://a/1.m3u8
''');

      expect(channels, hasLength(1));
      expect(channels.single.urls, ['http://a/1.m3u8', 'http://b/1.m3u8']);
    });

    test('跨组同名按组内合并后再合并', () {
      final channels = LiveParserService.parse('''
A,#genre#
CCTV1,http://a/1.m3u8
B,#genre#
CCTV1,http://b/1.m3u8
A,#genre#
CCTV1,http://c/1.m3u8
''');

      expect(channels, hasLength(1));
      expect(channels.single.group, 'A');
      expect(channels.single.urls, [
        'http://a/1.m3u8',
        'http://c/1.m3u8',
        'http://b/1.m3u8',
      ]);
    });

    test('兼容旧分组格式与注释', () {
      final channels = LiveParserService.parse('''
// 注释
#genre#旧分组
CCTV1,http://a/1.m3u8
''');

      expect(channels.single.group, '旧分组');
    });

    test('保留查询参数并过滤非法 URL', () {
      final channels = LiveParserService.parse('''
CCTV1,http://a/1.m3u8?token=x&pwd=y,不是地址
''');

      expect(channels.single.urls, ['http://a/1.m3u8?token=x&pwd=y']);
    });

    test('放行 ffmpeg 系地址与显式嗅探地址', () {
      final channels = LiveParserService.parse('''
RTP,rtp://live/1
RTMP,rtmp://live/2
RTSP,rtsp://live/3
SRT,srt://live/4
UDP,udp://live/5
网页,video://example.com/live
WebView,webview://http://example.com/live
''');

      expect(channels.map((channel) => channel.name), [
        'RTP',
        'RTMP',
        'RTSP',
        'SRT',
        'UDP',
        '网页',
        'WebView',
      ]);
    });
  });

  group('M3U 多线路解析', () {
    test('元数据、同名合并与默认分组', () {
      final channels = LiveParserService.parse('''
#EXTM3U
#EXTINF:-1 tvg-id="cctv1" tvg-name="CCTV-1" tvg-logo="http://logo" group-title="央视",CCTV1
http://a/1.m3u8
#EXTINF:-1 tvg-id="other" group-title="央视",CCTV1
http://b/1.m3u8
#EXTINF:-1,无分组
http://c/plain.flv
''');

      expect(channels.map((channel) => channel.name), ['CCTV1', '无分组']);
      expect(channels[0].urls, ['http://a/1.m3u8', 'http://b/1.m3u8']);
      expect(channels[0].group, '央视');
      expect(channels[0].logo, 'http://logo');
      expect(channels[0].tvgId, 'cctv1');
      expect(channels[0].tvgName, 'CCTV-1');
      expect(channels[1].group, '默认分组');
    });

    test('显式嗅探前缀与 rtmp 地址不会丢失', () {
      final channels = LiveParserService.parse('''
#EXTM3U
#EXTINF:-1,网页
video://example.com/live
#EXTINF:-1,RMTP
rtmp://live/stream
''');

      expect(channels[0].urls, ['video://example.com/live']);
      expect(channels[1].urls, ['rtmp://live/stream']);
    });
  });

  group('JSON 多线路解析', () {
    test('数组、lives、data 与默认分组', () {
      final array = LiveParserService.parse('''
[
  {"name": "CCTV1", "urls": ["http://a/1", "http://b/1"], "group": "央视"},
  {"name": "湖南卫视", "urls": ["http://c/hn"]}
]''');
      final lives = LiveParserService.parse(
        '{"lives":[{"name":"CCTV1","urls":["http://a/1"],"group":"央视"}]}',
      );
      final data = LiveParserService.parse(
        '{"data":[{"name":"CCTV1","urls":["http://a/1"],"group":"央视"}]}',
      );

      expect(array.map((channel) => channel.group), ['央视', '默认分组']);
      expect(array.first.urls, ['http://a/1', 'http://b/1']);
      expect(lives.single.name, 'CCTV1');
      expect(data.single.name, 'CCTV1');
    });

    test('同名 JSON 频道合并', () {
      final channels = LiveParserService.parse('''
[
  {"name": "CCTV1", "urls": ["http://a/1"], "group": "A"},
  {"name": "CCTV1", "urls": ["http://b/1"], "group": "B"}
]''');

      expect(channels.single.group, 'A');
      expect(channels.single.urls, ['http://a/1', 'http://b/1']);
    });

    test('坏 JSON、缺 urls 与非数组根节点返回空', () {
      expect(LiveParserService.parse('{"lives":['), isEmpty);
      expect(LiveParserService.parse('[{"name":"无地址"}]'), isEmpty);
      expect(LiveParserService.parse('{"lives":{"name":"x"}}'), isEmpty);
    });
  });

  test('显式嗅探前缀剥离与裸域名补 https', () {
    expect(
      LiveParserService.stripSniffScheme('video://example.com/live'),
      'https://example.com/live',
    );
    expect(
      LiveParserService.stripSniffScheme('webview://https://example.com/live'),
      'https://example.com/live',
    );
    expect(
      LiveParserService.stripSniffScheme('http://example.com/live'),
      'http://example.com/live',
    );
  });
}
