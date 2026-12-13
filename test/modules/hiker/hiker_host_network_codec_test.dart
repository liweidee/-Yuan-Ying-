import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';

void main() {
  group('HikerHostNetworkCodec', () {
    test('同站 Referer 只对有效 HTTP(S) 地址生成', () {
      expect(
        HikerHostNetworkCodec.sameOriginReferer(
          Uri.parse('https://example.com:8443/a/b?q=1'),
        ),
        'https://example.com:8443/',
      );
      expect(
        HikerHostNetworkCodec.sameOriginReferer(
          Uri.parse('hiker://home/test'),
        ),
        '',
      );
    });

    test('Header 和超时参数保持原转换规则', () {
      expect(
        HikerHostNetworkCodec.stringHeaders({
          'Referer': 'https://a',
          'ignored': null,
          1: 2,
        }),
        {'Referer': 'https://a', '1': '2'},
      );
      expect(
        HikerHostNetworkCodec.timeout({'timeout': 1200}),
        const Duration(milliseconds: 1200),
      );
      expect(
        HikerHostNetworkCodec.timeout({'timeout': '800'}),
        const Duration(milliseconds: 800),
      );
      expect(
        HikerHostNetworkCodec.timeout({'timeout': 0}),
        const Duration(seconds: 30),
      );
    });

    test('响应解码支持 BOM、GBK、Latin1 和 UTF-8 回退', () {
      expect(
        HikerHostNetworkCodec.decodeResponse(
          [0xEF, 0xBB, 0xBF, ...utf8.encode('中文')],
          null,
        ),
        '中文',
      );
      expect(
        HikerHostNetworkCodec.decodeResponse(
          [0xD6, 0xD0, 0xCE, 0xC4],
          'text/html; charset=gbk',
        ),
        '中文',
      );
      expect(
        HikerHostNetworkCodec.decodeResponse(
          [0x41, 0xE9],
          'text/plain; charset=latin1',
        ),
        'Aé',
      );
      expect(
        HikerHostNetworkCodec.decodeResponse(
          utf8.encode('多字节'),
          'text/plain',
        ),
        '多字节',
      );
    });

    test('TLS 握手错误识别覆盖嵌套异常和文本', () {
      final request = RequestOptions(path: 'https://example.com');
      expect(
        HikerHostNetworkCodec.isTlsHandshakeFailure(
          DioException(
            requestOptions: request,
            error: const HandshakeException('failed'),
          ),
        ),
        isTrue,
      );
      expect(
        HikerHostNetworkCodec.isTlsHandshakeFailure(
          DioException(
            requestOptions: request,
            error: 'connection terminated during handshake',
          ),
        ),
        isTrue,
      );
      expect(
        HikerHostNetworkCodec.isTlsHandshakeFailure(
          DioException(requestOptions: request, error: 'socket closed'),
        ),
        isFalse,
      );
    });
  });
}
