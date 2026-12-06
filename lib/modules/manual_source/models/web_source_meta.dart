// lib/modules/manual_source/models/web_source_meta.dart
import 'dart:convert';

/// `.web.json` 元信息
class WebSourceMeta {
  final String name;
  final String homePage;
  final String? ext;
  final Map<String, dynamic> raw;

  WebSourceMeta({
    required this.name,
    required this.homePage,
    this.ext,
    this.raw = const {},
  });

  /// 解析内容，失败返回 null
  static WebSourceMeta? parse(String content) {
    try {
      final j = jsonDecode(content);
      if (j is! Map) return null;

      final site = Map<String, dynamic>.from(j);
      final api = site['api']?.toString() ?? '';
      final configuredHome =
          [
                site['homePage'],
                site['home_page'],
                site['webHome'],
                site['web_home'],
                api,
              ]
              .map((e) => e?.toString().trim() ?? '')
              .firstWhere(
                (e) => e.isNotEmpty,
                orElse: () => '',
              );
      var homePage = configuredHome;
      if (homePage.toLowerCase().startsWith('web://')) {
        homePage = homePage.substring(6); // 'web://'.length == 6
      }
      if (homePage.isEmpty) return null;

      return WebSourceMeta(
        name: site['name']?.toString() ?? 'Web 源',
        homePage: homePage,
        ext: site['ext']?.toString(),
        raw: {
          ...site,
          'api': homePage,
          'homePage': homePage,
        },
      );
    } catch (_) {
      return null;
    }
  }
}
