import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:yuanying/modules/hiker/services/hiker_paths.dart';

/// 修复历史版本或规则自身在共享 `hiker://files` 中留下的可确定损坏文件。
abstract final class HikerLegacyFileRepair {
  static const String _duanNianParseSuffix = '/rules/duannian/myparse.json';
  static String sanitizeText(String resolvedPath, String content) {
    final normalized = resolvedPath.replaceAll('\\', '/').toLowerCase();
    if (!normalized.endsWith(_duanNianParseSuffix)) return content;
    final trimmed = content.trimRight();
    final match = RegExp(
      r'^([\s\S]*\})\r?\n[ \t]*x1[ \t]*$',
    ).firstMatch(trimmed);
    return match == null ? content : match.group(1)!;
  }

  static Future<void> repair(HikerPaths paths) async {
    final parseFile = File(
      path.join(paths.rules.path, 'DuanNian', 'MyParse.json'),
    );
    if (parseFile.existsSync()) {
      final source = parseFile.readAsStringSync();
      final repaired = sanitizeText(parseFile.path, source);
      if (repaired != source) {
        await parseFile.writeAsString(repaired, flush: true);
      }
    }
    await _repairLyricsThemeManifests(paths);
    await _repairHomeThemeCalendarCache(paths);
    await _repairZetalphaCarousel(paths);
  }

  /// 熊猫DJAPP 等规则把轮播交给 zetalpha 的 SlideX 网页组件。
  /// 分享口令只包含小程序 JSON，不携带 hiker://files 下的网页依赖；
  /// 官方导入脚本又只写 SlideX.html，漏掉相对路径下的 jQuery/Slick。
  /// 这里补齐 MIT 许可的完整运行文件，已有文件始终不覆盖。
  static Future<void> _repairZetalphaCarousel(HikerPaths paths) async {
    const assets = <String, String>{
      'SlideX.html': 'assets/hiker/components/zetalpha/SlideX.html',
      'src/js/jquery.min.js':
          'assets/hiker/components/zetalpha/src/js/jquery.min.js',
      'src/js/slick.min.js':
          'assets/hiker/components/zetalpha/src/js/slick.min.js',
      'src/css/slick.min.css':
          'assets/hiker/components/zetalpha/src/css/slick.min.css',
      'src/css/slick-theme.min.css':
          'assets/hiker/components/zetalpha/src/css/slick-theme.min.css',
    };
    final root = path.join(paths.rules.path, 'zetalpha');
    for (final entry in assets.entries) {
      final target = File(path.join(root, entry.key));
      if (target.existsSync()) {
        // 仅升级此前由源影写入的原版 SlideX。用户自行修改的网页不改；
        // 原版只监听 touch，Windows 鼠标 click 无响应，需要补桌面事件。
        if (entry.key != 'SlideX.html') continue;
        final existing = target.readAsStringSync();
        const originalSlideXSha256 =
            '4c701151f0907210f1c4f02bdcc468e294a6bfe13f4e36cbd1812ad29738899d';
        final digest = sha256.convert(utf8.encode(existing)).toString();
        if (existing.contains('yuan_ying_pointer_compat_v1') ||
            digest != originalSlideXSha256) {
          continue;
        }
      }
      await target.parent.create(recursive: true);
      await target.writeAsString(
        await rootBundle.loadString(entry.value),
        flush: true,
      );
    }
  }

  /// “自用个性主题”的“一言日历”在首次冷启动时会先读取
  /// `hiker://files/Jm/file/日历.json`，缺失时才访问已下线的道长仓库。
  /// 海阔迁移包通常只带主题脚本和图标，未带这个数据文件，导致整个日历
  /// 模块显示网络错误。仅在主题的 Jm 资源目录已存在时补齐兼容缓存；
  /// 已存在的用户文件绝不覆盖。
  static Future<void> _repairHomeThemeCalendarCache(HikerPaths paths) async {
    final themeAssets = Directory(path.join(paths.root.path, 'Jm'));
    if (!themeAssets.existsSync()) return;
    final cache = File(path.join(themeAssets.path, 'file', '日历.json'));
    if (cache.existsSync()) return;
    await cache.parent.create(recursive: true);
    // 道长接口的历史形态包含 date 字段；空字符串比伪造农历日期更安全，
    // 页面仍会显示公历与星期，且不会触发已失效的远程请求。
    await cache.writeAsString('{"date":""}', flush: true);
  }

  static Future<void> _repairLyricsThemeManifests(HikerPaths paths) async {
    final themeRoot = Directory(
      path.join(
        paths.rules.path,
        'Thomas',
        'gcsp1999',
        'theme',
      ),
    );
    if (!themeRoot.existsSync()) return;
    final manifests = themeRoot
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => path.basename(file.path) == 'install.json')
        .toList(growable: false);
    for (final manifest in manifests) {
      String? themeName;
      try {
        final decoded = jsonDecode(manifest.readAsStringSync());
        if (decoded is Map) {
          final current = decoded['this']?.toString().trim() ?? '';
          final names = decoded['name'];
          final first = names is List && names.isNotEmpty
              ? names.first.toString().trim()
              : '';
          themeName = current.isNotEmpty ? current : first;
        }
      } on Object {
        themeName = null;
      }
      if (themeName == null || themeName.isEmpty) continue;
      final digest = md5.convert(utf8.encode(themeName)).toString();
      final dataFile = File(
        path.join(path.dirname(manifest.path), '$digest.json'),
      );
      if (!dataFile.existsSync()) {
        await manifest.delete();
      }
    }
  }
}
