import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';

void main() {
  test('网络服务保持请求头、Cookie、响应封装和二进制契约', () async {
    final temp = await Directory.systemTemp.createTemp(
      'hiker_host_network_service_',
    );
    Hive.init(temp.path);
    final store = await HikerRuleStore.open(root: temp);
    final pathResolver = HikerHostPathResolver(
      paths: store.paths,
      ruleTitle: '网络服务契约',
      approvedExternalPaths: <String>{},
    );
    final fileService = HikerHostFileService(pathResolver: pathResolver);
    final stateStore = HikerHostStateStore(settingsBox: store.settingsBox);
    final responseBodies = <String>[];
    final service = HikerHostNetworkService(
      dio: Dio(),
      store: store,
      ruleTitle: '网络服务契约',
      fileService: fileService,
      stateStore: stateStore,
      onResponseBody: responseBodies.add,
    );
    final requests = <HttpRequest>[];
    final requestBodies = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request);
      requestBodies.add(await utf8.decoder.bind(request).join());
      if (request.uri.path == '/binary') {
        request.response
          ..headers.contentType = ContentType.binary
          ..add(const [1, 2, 255]);
      } else if (request.uri.path == '/post') {
        request.response
          ..headers.contentType = ContentType.text
          ..write('posted');
      } else {
        request.response
          ..headers.contentType = ContentType.text
          ..headers.add('set-cookie', 'server=1; Path=/')
          ..write('hello');
      }
      await request.response.close();
    });
    addTearDown(() async {
      await server.close(force: true);
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final origin = 'http://${server.address.host}:${server.port}';
    stateStore.storeCookie(server.address.host, 'session=abc; Path=/');
    final response = await service.handle('fetch', [
      '$origin/text',
      {
        'headers': {'X-Test': 'yes'},
        'withHeaders': true,
        'withStatusCode': true,
      },
    ]);
    final envelope = jsonDecode(response as String) as Map<String, dynamic>;
    expect(envelope['body'], 'hello');
    expect(envelope['statusCode'], 200);
    expect((envelope['headers'] as Map)['set-cookie'], contains('server=1'));
    expect(envelope['url'], '$origin/text');
    expect(requests.first.headers.value('x-test'), 'yes');
    expect(requests.first.headers.value('user-agent'), isNotEmpty);
    expect(requests.first.headers.value('cookie'), contains('session=abc'));
    expect(responseBodies, ['hello']);

    await service.handle('fetch', ['$origin/text']);
    expect(requests.last.headers.value('cookie'), contains('server=1'));

    final binary = await service.handle('fetch', [
      '$origin/binary',
      {'buffer': true},
    ]);
    expect(binary, base64Encode(const [1, 2, 255]));
    final hex = await service.handle('fetch', [
      '$origin/binary',
      {'toHex': true},
    ]);
    expect(hex, '0102ff');

    await fileService.writeText(
      'hiker://files/data/network.txt',
      '本地内容',
    );
    expect(
      await service.handle('fetch', ['hiker://files/data/network.txt']),
      '本地内容',
    );
    expect(await service.handle('fetch', ['hiker://bookmark']), '{}');

    final posted = await service.handle('post', [
      '$origin/post',
      {
        'body': {'a': 1},
      },
    ]);
    expect(posted, 'posted');
    expect(requests.last.method, 'POST');
    expect(requestBodies.last, isNotEmpty);
    expect(
      requests.last.headers.contentType?.mimeType,
      'application/x-www-form-urlencoded',
    );
  });
}
