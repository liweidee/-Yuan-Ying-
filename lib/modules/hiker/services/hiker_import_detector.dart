import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

enum HikerImportKind {
  rule,
  ruleCollection,
  shareToken,
  externalUrl,
  unsupported,
}

class HikerImportCandidate {
  const HikerImportCandidate({
    required this.kind,
    this.rules = const [],
    this.externalUrl,
    this.tokenType,
    this.title,
    this.warnings = const [],
  });

  final HikerImportKind kind;
  final List<HikerRule> rules;
  final String? externalUrl;
  final String? tokenType;
  final String? title;
  final List<String> warnings;

  bool get isImportable =>
      kind != HikerImportKind.unsupported &&
      (rules.isNotEmpty || externalUrl?.isNotEmpty == true);
}

abstract final class HikerImportDetector {
  static const _tokenTypes = <String>{
    'home_rule',
    'home_rule_v2',
    'home_rule_url',
    'home_sub',
  };

  static HikerImportCandidate detect(String input) {
    var text = input.replaceFirst('\uFEFF', '').trim();
    if (text.isEmpty) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
      );
    }

    if (text.toLowerCase().startsWith('rule://')) {
      final decoded = _decodeBase64(text.substring('rule://'.length));
      if (decoded == null || decoded.trim().isEmpty) {
        return const HikerImportCandidate(
          kind: HikerImportKind.unsupported,
          warnings: ['rule:// 内容不是有效的 Base64 口令'],
        );
      }
      return detect(decoded);
    }

    if (text.toLowerCase().startsWith('code://')) {
      text = text.substring('code://'.length).trim();
    }

    final direct = _detectJson(text);
    if (direct != null) return direct;

    final token = _detectDelimitedToken(text);
    if (token != null) return token;

    return const HikerImportCandidate(
      kind: HikerImportKind.unsupported,
    );
  }

  static HikerImportCandidate? _detectJson(String text) {
    final first = text.isEmpty ? '' : text[0];
    if (first != '{' && first != '[') return null;
    final rules = HikerRule.parseJsonRules(text);
    if (rules.isEmpty) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
        warnings: ['JSON 不是有效的小程序规则或规则数组'],
      );
    }
    return HikerImportCandidate(
      kind: rules.length == 1
          ? HikerImportKind.rule
          : HikerImportKind.ruleCollection,
      rules: rules,
    );
  }

  static HikerImportCandidate? _detectDelimitedToken(String text) {
    final segments = text.contains('￥')
        ? text.split('￥')
        : (text.contains(r'$') ? text.split(r'$') : const <String>[]);
    if (segments.length < 3) return null;

    var typeIndex = -1;
    for (var i = 0; i < segments.length; i++) {
      if (_tokenTypes.contains(segments[i].trim())) {
        typeIndex = i;
        break;
      }
    }
    if (typeIndex < 0 || typeIndex + 1 >= segments.length) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
        warnings: ['未识别的小程序口令类型'],
      );
    }

    final type = segments[typeIndex].trim();
    final content = segments
        .sublist(typeIndex + 1)
        .join(
          segments.contains('￥') ? '￥' : r'$',
        );
    switch (type) {
      case 'home_rule':
        final rules = HikerRule.parseJsonRules(content.trim());
        if (rules.isEmpty) {
          return const HikerImportCandidate(
            kind: HikerImportKind.unsupported,
            tokenType: 'home_rule',
            warnings: ['home_rule 内容不是有效规则 JSON'],
          );
        }
        return HikerImportCandidate(
          kind: HikerImportKind.shareToken,
          tokenType: type,
          rules: rules,
        );
      case 'home_rule_v2':
        return _decodeRuleV2(content.trim());
      case 'home_rule_url':
      case 'home_sub':
        final url = content.trim();
        if (url.isEmpty) {
          return HikerImportCandidate(
            kind: HikerImportKind.unsupported,
            tokenType: type,
            warnings: const ['小程序链接为空'],
          );
        }
        return HikerImportCandidate(
          kind: HikerImportKind.externalUrl,
          tokenType: type,
          externalUrl: url,
        );
    }
    return null;
  }

  static HikerImportCandidate _decodeRuleV2(String content) {
    if (!content.startsWith('base64://@')) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
        tokenType: 'home_rule_v2',
        warnings: ['home_rule_v2 缺少 base64://@ 前缀'],
      );
    }
    final segments = content.split('@');
    if (segments.length < 3) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
        tokenType: 'home_rule_v2',
        warnings: ['home_rule_v2 结构不完整'],
      );
    }
    final title = segments[1].trim();
    final decoded = _decodeBase64(segments.sublist(2).join('@'));
    final rule = decoded == null ? null : HikerRule.tryParseJsonText(decoded);
    if (rule == null) {
      return const HikerImportCandidate(
        kind: HikerImportKind.unsupported,
        tokenType: 'home_rule_v2',
        warnings: ['home_rule_v2 中的规则数据无效'],
      );
    }
    return HikerImportCandidate(
      kind: HikerImportKind.shareToken,
      tokenType: 'home_rule_v2',
      title: title.isEmpty ? null : title,
      rules: [rule],
    );
  }

  static String? _decodeBase64(String value) {
    final normalized = value.replaceAll(RegExp(r'\s+'), '');
    if (normalized.isEmpty) return null;
    try {
      return utf8.decode(base64Decode(base64.normalize(normalized)));
    } on FormatException {
      return null;
    }
  }
}
