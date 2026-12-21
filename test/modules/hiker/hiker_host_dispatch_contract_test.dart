import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

void main() {
  test('Host Socket 派发保持状态、文件、Crypto 和动作契约', () async {
    final temp = await Directory.systemTemp.createTemp(
      'hiker_host_dispatch_',
    );
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    final bridge = await HikerHostBridge.open(
      store,
      'Host派发契约',
      dio: Dio(),
    );
    addTearDown(() async {
      await bridge.close();
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final state = await _call(bridge, 'setItem', ['contract-key', 'value']);
    expect(state['error'], isNull);
    expect(state['result'], isNull);
    expect(
      (await _call(bridge, 'getItem', [
        'contract-key',
        'fallback',
      ]))['result'],
      'value',
    );
    expect(
      (await _call(bridge, 'clearItem', ['contract-key']))['result'],
      isNull,
    );
    expect(
      (await _call(bridge, 'getItem', [
        'contract-key',
        'fallback',
      ]))['result'],
      'fallback',
    );

    final text = await _call(bridge, 'writeFile', ['data/contract.txt', '中文']);
    expect(text['error'], isNull);
    expect(
      (await _call(bridge, 'readFile', ['data/contract.txt']))['result'],
      '中文',
    );
    expect(
      (await _call(bridge, 'readFileBase64', [
        'data/contract.txt',
      ]))['result'],
      base64Encode(utf8.encode('中文')),
    );
    final fileInfo = await _call(bridge, 'fileInfo', ['data/contract.txt']);
    expect((fileInfo['result'] as Map)['exists'], isTrue);
    expect((fileInfo['result'] as Map)['file'], isTrue);

    final digest = await _call(bridge, 'digest', [
      'MD5',
      base64Encode(utf8.encode('abc')),
    ]);
    expect(digest['result'], 'kAFQmDzST7DWlj99KOF/cg==');

    final open = await _call(bridge, 'open', ['toast://contract-ok']);
    expect(open['error'], isNull);
    expect(open['result'], isNull);
    expect(bridge.actionUrl, 'toast://contract-ok');

    final unknown = await _call(bridge, 'contractUnknownMethod', []);
    expect(unknown['error'], isNull);
    expect(unknown['result'], isNull);
    expect(
      unknown['warnings'],
      contains('尚未实现的 Hiker API：contractUnknownMethod'),
    );

    final invalidToken = await _sendRequest(
      bridge.port,
      token: 'invalid',
      method: 'getRuleCount',
      args: const [],
    );
    expect(invalidToken['error'], contains('Hiker host token rejected'));
  });

  test('getResCode 预取合并规则入口头并保留目标头优先级', () async {
    final temp = await Directory.systemTemp.createTemp('hiker_prefetch_');
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? receivedUserAgent;
    String? receivedReferer;
    server.listen((request) async {
      receivedUserAgent = request.headers.value('user-agent');
      receivedReferer = request.headers.value('referer');
      request.response.write('<script>_ROUTER_DATA={}</script>');
      await request.response.close();
    });
    final bridge = await HikerHostBridge.open(store, '预取头契约', dio: Dio());
    addTearDown(() async {
      await bridge.close();
      await server.close(force: true);
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final origin = 'http://${server.address.host}:${server.port}';
    final result = await bridge.prefetch(
      '$origin/detail',
      defaultHeaders: const <String, String>{
        'referer': 'https://rule.example/',
        'User-Agent': 'Googlebot',
      },
    );

    expect(result.statusCode, 200);
    expect(result.body, contains('_ROUTER_DATA'));
    expect(result.needsHtmlFallback, isFalse);
    expect(receivedUserAgent, 'Googlebot');
    expect(receivedReferer, 'https://rule.example/');
    expect(result.headers['User-Agent'], 'Googlebot');
  });
}

Future<Map<String, dynamic>> _call(
  HikerHostBridge bridge,
  String method,
  List<dynamic> args,
) {
  return _sendRequest(
    bridge.port,
    token: bridge.token,
    method: method,
    args: args,
  );
}

Future<Map<String, dynamic>> _sendRequest(
  int port, {
  required String token,
  required String method,
  required List<dynamic> args,
}) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  final payload = utf8.encode(
    jsonEncode({'token': token, 'method': method, 'args': args}),
  );
  final header = ByteData(4)..setUint32(0, payload.length);
  socket.add([...header.buffer.asUint8List(), ...payload]);
  await socket.flush();
  final responseBytes = await socket.fold<List<int>>(
    <int>[],
    (buffer, chunk) => buffer..addAll(chunk),
  );
  await socket.close();
  expect(responseBytes.length, greaterThanOrEqualTo(4));
  final responseLength = ByteData.sublistView(
    Uint8List.fromList(responseBytes.sublist(0, 4)),
  ).getUint32(0);
  expect(responseBytes.length, greaterThanOrEqualTo(responseLength + 4));
  return (jsonDecode(
            utf8.decode(responseBytes.sublist(4, responseLength + 4)),
          )
          as Map)
      .cast<String, dynamic>();
}
