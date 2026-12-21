import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

class HikerHomeJumpTarget {
  const HikerHomeJumpTarget.rule(HikerRule value) : rule = value, url = null;

  const HikerHomeJumpTarget.url(String value) : rule = null, url = value;

  final HikerRule? rule;
  final String? url;
}

/// 解析 `hiker://home@规则A||规则B||https://...`。
///
/// 按顺序选择第一个存在的规则；全部规则都不存在时，才回退到 HTTP(S) 地址。
HikerHomeJumpTarget? resolveHikerHomeJumpTarget(
  String rawUrl,
  HikerRule? Function(String title) findRule,
) {
  const prefix = 'hiker://home@';
  if (!rawUrl.startsWith(prefix)) return null;
  final expression = rawUrl.split('#').first.substring(prefix.length);
  final candidates = expression
      .split('||')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .map((value) {
        try {
          return Uri.decodeComponent(value);
        } on ArgumentError {
          // 非法百分号编码按原始文本继续解析。
          return value;
        }
      })
      .toList(growable: false);
  for (final candidate in candidates) {
    final rule = findRule(candidate);
    if (rule != null) return HikerHomeJumpTarget.rule(rule);
  }
  for (final candidate in candidates) {
    final uri = Uri.tryParse(candidate);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.hasAuthority) {
      return HikerHomeJumpTarget.url(candidate);
    }
  }
  return null;
}
