import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/utils/storage_manager.dart';

const String _hiveRootDefine = String.fromEnvironment(
  'HIKER_ACTUAL_HIVE_ROOT',
);
const String _dataRootDefine = String.fromEnvironment(
  'HIKER_ACTUAL_DATA_ROOT',
);
const String _qjsLibraryDefine = String.fromEnvironment('HIKER_QJS_LIB');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('红果短剧详情与海阔一致，新视觉封面可加载', (tester) async {
    final hiveRoot = _hiveRootDefine.isNotEmpty
        ? _hiveRootDefine
        : Platform.environment['HIKER_ACTUAL_HIVE_ROOT'] ?? '';
    final dataRoot = _dataRootDefine.isNotEmpty
        ? _dataRootDefine
        : Platform.environment['HIKER_ACTUAL_DATA_ROOT'] ?? '';
    final qjsLibrary = _qjsLibraryDefine.isNotEmpty
        ? _qjsLibraryDefine
        : Platform.environment['HIKER_QJS_LIB'] ?? '';
    expect(hiveRoot, isNotEmpty);
    expect(dataRoot, isNotEmpty);
    expect(File(qjsLibrary).existsSync(), isTrue, reason: qjsLibrary);

    final temp = await Directory.systemTemp.createTemp('hiker_ui_diff_');
    final hiveCopy = Directory(path.join(temp.path, 'hive'));
    final dataCopy = Directory(path.join(temp.path, 'data'));
    await hiveCopy.create(recursive: true);
    await dataCopy.create(recursive: true);
    final rulesFile = File(path.join(hiveRoot, 'hiker_rules.hive'));
    expect(rulesFile.existsSync(), isTrue);
    await rulesFile.copy(path.join(hiveCopy.path, 'hiker_rules.hive'));
    Hive.init(hiveCopy.path);
    await StorageManager.init();
    HttpClientFactory.init();
    final store = await HikerRuleStore.open(root: dataCopy);
    final runtime = HikerRuntimeService(
      store,
      libraryPathOverride: qjsLibrary,
    );
    addTearDown(() async {
      await Hive.close();
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    final redFruit = store.allRules.firstWhere(
      (rule) => rule.title == '红果短剧',
    );
    final detailPage = redFruit.pageList.firstWhere(
      (page) => page.path == 'ep',
    );
    const detailUrl =
        'https://hongguoduanju.com/detail?series_id=7716027118269778969';
    final expectedCount = await _fetchVidCount(detailUrl);
    final responseProbe = await runtime.execute(
      HikerExecutionContext(
        rule: redFruit,
        page: detailPage,
        type: HikerExecutionType.detail,
        url: detailUrl,
        scriptOverride: r'''
js:
var source=String(getResCode()||'');
var match=source.match(/"vid_list":\[(.*?)\]/);
var count=0;
if(match){
  var ids=match[1].match(/"v1_[^"]+"/g);
  count=ids?ids.length:0;
}
setResult([{title:String(count),desc:String(source.length),col_type:'text_1'}]);
''',
      ),
    );
    expect(responseProbe.error, isNull, reason: responseProbe.error);
    debugPrint(
      '[HikerUiDiff] prefetch count=${responseProbe.items.single.title} '
      'bytes=${responseProbe.items.single.desc} expected=$expectedCount',
    );
    expect(responseProbe.items.single.title, '$expectedCount');
    final detail = await runtime.execute(
      HikerExecutionContext(
        rule: redFruit,
        page: detailPage,
        type: HikerExecutionType.detail,
        url: detailUrl,
      ),
    );
    expect(detail.error, isNull, reason: detail.error);
    expect(
      detail.items.take(2).map((item) => item.colType),
      orderedEquals(['pic_1', 'flex_button']),
    );
    expect(
      detail.items.any(
        (item) => item.title.contains('全部选集 · 共 $expectedCount 集'),
      ),
      isTrue,
      reason: detail.items.map((item) => item.title).join(' | '),
    );
    expect(
      detail.items
          .where(
            (item) =>
                item.colType == 'text_5' &&
                RegExp(r'^\d+$').hasMatch(item.title),
          )
          .length,
      expectedCount,
    );

    const webViewFallbackDetailUrl =
        'https://hongguoduanju.com/detail?series_id=7714345386122431512';
    final fallbackDetail = await runtime.execute(
      HikerExecutionContext(
        rule: redFruit,
        page: detailPage,
        type: HikerExecutionType.detail,
        url: webViewFallbackDetailUrl,
      ),
    );
    expect(fallbackDetail.error, isNull, reason: fallbackDetail.error);
    expect(
      fallbackDetail.items.length,
      greaterThan(1),
      reason:
          '详情预取被站点 HTTP 客户端拦截时，应由同源 WebView 取回 SSR 内容；'
          '当前条目：${fallbackDetail.items.map((item) => item.title).join(' | ')}',
    );
    expect(fallbackDetail.items.first.title, contains('与君朝朝赴明月'));

    final newVisual = store.allRules.firstWhere(
      (rule) => rule.title == '新视觉影院',
    );
    final home = await runtime.execute(
      HikerExecutionContext(
        rule: newVisual,
        type: HikerExecutionType.home,
        url: newVisual.url,
      ),
    );
    expect(home.error, isNull, reason: home.error);
    expect(
      home.items.any((item) => item.colType == 'input' && item.title == '🔍'),
      isTrue,
    );
    final movie = home.items.firstWhere(
      (item) => item.colType == 'movie_3' && item.pic.isNotEmpty,
    );
    debugPrint('[HikerUiDiff] movie raw=${movie.raw}');
    final image = HikerImageSpec.parse(
      movie.pic,
      fallbackReferer: movie.url,
    );
    expect(await _fetchImage(image), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<int> _fetchVidCount(String pageUrl) async {
  final uri = Uri.parse(pageUrl);
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    request.headers
      ..set(HttpHeaders.userAgentHeader, 'Googlebot')
      ..set(HttpHeaders.refererHeader, 'https://${uri.authority}/');
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    final match = RegExp(r'"vid_list":\[(.*?)\]').firstMatch(body);
    if (match == null) {
      throw StateError('详情页没有 vid_list');
    }
    return RegExp(r'"v1_[^"]+"').allMatches(match.group(1)!).length;
  } finally {
    client.close(force: true);
  }
}

Future<bool> _fetchImage(HikerImageSpec image) async {
  final resolved = image.url.startsWith('//')
      ? 'https:${image.url}'
      : image.url;
  final uri = Uri.tryParse(resolved);
  if (uri == null || !uri.hasAuthority) return false;
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    for (final header in image.headers.entries) {
      request.headers.set(header.key, header.value);
    }
    final response = await request.close();
    final bytes = await response.fold<int>(
      0,
      (sum, chunk) => sum + chunk.length,
    );
    debugPrint(
      '[HikerUiDiff] image url=${image.url} headers=${image.headers} '
      'status=${response.statusCode} bytes=$bytes',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return false;
    return bytes > 0;
  } finally {
    client.close(force: true);
  }
}
