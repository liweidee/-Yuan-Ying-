import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/t4/services/catvod_open_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('legacy CatVod supports CatLib imports and list responses', () async {
    final service = CatvodOpenService();
    const rule = '''
import { Crypto, _ } from 'assets://js/lib/cat.js';

export default {
  init(cfg) {
    throw new Error('optional init failure');
  },
  home(filter) {
    return JSON.stringify([
      {
        vod_name: typeof Crypto === 'object' ? '电影' : _.random(0, 0)
      }
    ]);
  }
};
''';

    try {
      final switchResult = await service.switchSiteSafe(
        rule,
        'test_site',
        ext: '{"from":"test"}',
      );
      expect(switchResult.success, isTrue, reason: switchResult.error);

      final home = await service.fetchHome();
      expect(
        home.containsKey('error'),
        isFalse,
        reason: home['error']?.toString(),
      );
      expect(home['list'], isA<List>());
      expect((home['list'] as List).length, 1);
    } finally {
      service.dispose();
    }
  });

  test('legacy CatVod exposes a working local proxy endpoint', () async {
    final service = CatvodOpenService();
    const rule = '''
export default {
  proxy(params) {
    return [
      200,
      'text/plain',
      'proxy-ok:' + params.flag,
      {'X-Cat-Proxy': '1'}
    ];
  }
};
''';

    Socket? socket;
    try {
      final switchResult = await service.switchSiteSafe(
        rule,
        'proxy_site',
        ext: '{}',
      );
      expect(switchResult.success, isTrue, reason: switchResult.error);

      final uri = Uri.parse(service.proxyUrl!);
      socket = await Socket.connect(uri.host, uri.port);
      socket.write(
        'GET /proxy?flag=basic HTTP/1.1\r\n'
        'Host: ${uri.host}:${uri.port}\r\n'
        'Connection: close\r\n\r\n',
      );
      await socket.flush();

      final response = await utf8.decoder.bind(socket).join();
      expect(response, contains('200 OK'));
      expect(response.toLowerCase(), contains('x-cat-proxy: 1'));
      expect(response, contains('proxy-ok:basic'));
    } finally {
      await socket?.close();
      service.dispose();
    }
  });

  test('normalizes nested JavaScriptCore promise responses', () async {
    final service = CatvodOpenService();
    const rule = '''
export default {
  home(filter) {
    return Promise.resolve({
      data: JSON.stringify({
        class: [
          {type_id: 'movie', type_name: '电影'}
        ]
      })
    });
  }
};
''';

    try {
      final switchResult = await service.switchSiteSafe(
        rule,
        'nested_home',
        ext: '{}',
      );
      expect(switchResult.success, isTrue, reason: switchResult.error);

      final home = await service.fetchHome();
      expect(home.containsKey('error'), isFalse);
      expect(home['class'], isA<List>());
      expect((home['class'] as List).first['type_name'], '电影');
    } finally {
      service.dispose();
    }
  });
}
