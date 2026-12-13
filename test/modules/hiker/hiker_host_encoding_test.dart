import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';

void main() {
  group('HikerHostStringCodec', () {
    test('UTF-8 百分号解码保留加号并兼容非法转义', () {
      expect(
        HikerHostStringCodec.decode(
          raw: '%E4%B8%AD%E6%96%87+a%2Bb',
          charset: 'utf-8',
        ),
        '中文+a+b',
      );
      expect(
        HikerHostStringCodec.decode(raw: 'bad%2Gvalue', charset: 'utf8'),
        'bad%2Gvalue',
      );
    });

    test('GBK/GB2312 编解码保持海阔协议', () {
      const encoded = '%D6%D0%CE%C4+A';
      final decoded = HikerHostStringCodec.decode(
        raw: encoded,
        charset: 'gbk',
      );
      expect(decoded, '中文+A');
      expect(
        HikerHostStringCodec.encode(raw: decoded, charset: 'gb18030'),
        '%D6%D0%CE%C4%2BA',
      );
    });

    test('UTF-8 编码模式保持原文，空格编码为加号', () {
      expect(
        HikerHostStringCodec.encode(raw: '原文 space', charset: '*'),
        '原文 space',
      );
      expect(
        HikerHostStringCodec.encode(raw: 'a b/中', charset: 'iso-8859-1'),
        'a+b%2F%E4%B8%AD',
      );
    });

    test('旧版 DR 地址迁移与首页标题解码保持兼容', () {
      expect(
        HikerHostStringCodec.migrateLegacyUrl(
          'https://gitcode.net/qq_32394351/dr/-/raw/master/lib/a.js',
        ),
        'https://dr.playdreamer.cn/lib/a.js',
      );
      expect(
        HikerHostStringCodec.migrateLegacyUrl('https://example.com/a.js'),
        'https://example.com/a.js',
      );
      expect(
        HikerHostStringCodec.decodeHomeTitle('%E4%B8%AD%E6%96%87'),
        '中文',
      );
      expect(
        HikerHostStringCodec.decodeHomeTitle('%E4'),
        '%E4',
      );
    });
  });
}
