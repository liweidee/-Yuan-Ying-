class PanCloudLink {
  const PanCloudLink({
    required this.provider,
    required this.url,
    required this.password,
  });

  final String provider;
  final String url;
  final String password;
}

abstract final class PanLinkParser {
  static final RegExp _urlPattern = RegExp(
    r'https?://[^\s<>"'
    "'"
    r'，。；！、【】《》「」“”‘’]+',
    caseSensitive: false,
  );
  static final RegExp _codePattern = RegExp(
    r'(?:提取码|访问码|密码|口令|\bpwd)\s*(?:为|是)?\s*[:：=]?\s*'
    r'[【\[(（]?\s*([A-Za-z0-9]{1,12})',
    caseSensitive: false,
  );
  static final RegExp _lanzouHost = RegExp(
    r'^(?:[a-z0-9-]+\.)*(?:lanzou[a-z0-9-]*|lan[zs]o[ux])\.'
    r'(?:com|net|org|cn)$',
  );
  static final RegExp _pan123Host = RegExp(
    r'^(?:[a-z0-9-]+\.)*123\d+\.(?:com|cn)$',
  );

  static String decodePush(String input) {
    final value = input.trim();
    if (!value.toLowerCase().startsWith('push://')) return value;
    final encoded = value.substring(7);
    String decoded;
    try {
      decoded = Uri.decodeComponent(encoded);
    } catch (_) {
      decoded = encoded;
    }
    if (decoded.trimLeft().toLowerCase().startsWith('push://')) {
      throw const FormatException('不支持嵌套的推送链接');
    }
    return decoded.trim();
  }

  static PanCloudLink? parse(String input, {String? provider}) {
    final content = decodePush(input);
    final urlMatch = _urlPattern.firstMatch(content);
    if (urlMatch == null) return null;
    final url = urlMatch
        .group(0)!
        .replaceFirst(
          RegExp(r'[.,;!?)\]}>]+$'),
          '',
        );
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final resolvedProvider =
        _canonical(provider) ?? _providerForHost(uri.host.toLowerCase());
    if (resolvedProvider == null) return null;
    final queryCode =
        [
              'pwd',
              'pass',
              'passcode',
              'password',
            ]
            .map((key) => uri.queryParameters[key] ?? '')
            .firstWhere(
              (value) => value.trim().isNotEmpty,
              orElse: () => '',
            );
    final textCode = _codePattern.firstMatch(content)?.group(1) ?? '';
    final password = queryCode.isNotEmpty ? queryCode : textCode;
    return PanCloudLink(
      provider: resolvedProvider,
      url: url,
      password: password.trim(),
    );
  }

  static String? _canonical(String? value) {
    final key = (value ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
    return const {
      'quark': 'quark',
      'uc': 'uc',
      'aliyun': 'aliyun',
      'ali': 'aliyun',
      'baidu': 'baidu',
      'xunlei': 'xunlei',
      '123': '123',
      'pan123': '123',
      '115': '115',
      'pan115': '115',
      'tianyi': 'tianyi',
      'c139': 'c139',
      'mobile': 'c139',
      '139': 'c139',
      'yidong': 'c139',
      'guangya': 'guangya',
      'pikpak': 'pikpak',
      'weiyun': 'weiyun',
      'feijipan': 'feijipan',
      'wopan': 'wopan',
      'lanzou': 'lanzou',
      'lanzous': 'lanzou',
      'ilanzou': 'ilanzou',
      'ctfile': 'ctfile',
    }[key];
  }

  static String? _providerForHost(String host) {
    if (_lanzouHost.hasMatch(host)) return 'lanzou';
    if (_pan123Host.hasMatch(host)) return '123';
    bool any(String suffix) => host == suffix || host.endsWith('.$suffix');
    if (any('quark.cn')) return 'quark';
    if (any('uc.cn')) return 'uc';
    if (any('aliyundrive.com') || any('alipan.com')) return 'aliyun';
    if (any('baidu.com')) return 'baidu';
    if (any('xunlei.com')) return 'xunlei';
    if (any('115.com') || any('115cdn.com')) return '115';
    if (any('guangyapan.com')) return 'guangya';
    if (any('yun.139.com') || any('caiyun.139.com')) return 'c139';
    if (any('189.cn')) return 'tianyi';
    if (any('ilanzou.com')) return 'ilanzou';
    if (any('weiyun.com')) return 'weiyun';
    if (any('pan.wo.cn') || any('panservice.mail.wo.cn')) return 'wopan';
    if (any('ctfile.com') ||
        any('ctfile.cn') ||
        any('400gb.com') ||
        any('545c.com') ||
        any('pipipan.com')) {
      return 'ctfile';
    }
    if (any('feijipan.com')) return 'feijipan';
    if (any('mypikpak.com') || any('mypikpak.net')) return 'pikpak';
    return null;
  }
}
