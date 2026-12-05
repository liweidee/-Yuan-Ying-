import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/browser/models/search_engines.dart';

void main() {
  test('内置搜索引擎完整且模板合法', () {
    expect(SearchEngines.builtin.first.key, SearchEngines.baiduKey);
    for (final engine in SearchEngines.builtin) {
      expect(engine.template, contains('{q}'));
      final uri = Uri.tryParse(engine.template.replaceAll('{q}', 'x'));
      expect(uri, isNotNull);
      expect(uri!.scheme, anyOf('http', 'https'));
    }
  });

  test('地址栏输入优先 URL，否则进入搜索', () {
    expect(
      (resolveBrowserInput('https://example.com/a') as BrowserUrlInput).url,
      'https://example.com/a',
    );
    expect(
      (resolveBrowserInput('localhost:8080') as BrowserUrlInput).url,
      'http://localhost:8080',
    );
    expect(
      (resolveBrowserInput('天气 北京') as BrowserSearchInput).query,
      '天气 北京',
    );
  });

  test('非法自定义模板回落到百度', () {
    expect(
      SearchEngines.resolve(
        key: SearchEngines.customKey,
        customTemplate: 'example.com',
      ).key,
      SearchEngines.baiduKey,
    );
  });
}
