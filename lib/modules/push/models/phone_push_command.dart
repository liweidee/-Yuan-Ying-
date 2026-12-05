enum PhonePushActionKind { push, search, setting, live, input }

enum PhonePushMode { auto, direct, agent, magnet }

class PhonePushCommand {
  const PhonePushCommand({
    required this.action,
    this.content = '',
    this.mode = PhonePushMode.auto,
    this.name = '',
    this.ua = '',
    this.epg = '',
    this.logo = '',
  });

  final PhonePushActionKind action;
  final String content;
  final PhonePushMode mode;
  final String name;
  final String ua;
  final String epg;
  final String logo;
}

class PhonePushParseResult {
  const PhonePushParseResult._({
    this.command,
    this.errorCode,
    this.errorMessage,
  });

  const PhonePushParseResult.success(PhonePushCommand command)
    : this._(command: command);

  const PhonePushParseResult.failure(String code, String message)
    : this._(errorCode: code, errorMessage: message);

  final PhonePushCommand? command;
  final String? errorCode;
  final String? errorMessage;

  bool get isSuccess => command != null;
}

class PhonePushProtocol {
  PhonePushProtocol._();

  static PhonePushMode parseMode(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'direct' => PhonePushMode.direct,
      'agent' => PhonePushMode.agent,
      'magnet' => PhonePushMode.magnet,
      _ => PhonePushMode.auto,
    };
  }

  static PhonePushParseResult parse(Map<String, String> params) {
    final action = (params['do'] ?? params['action'] ?? '').trim();
    if (action.isEmpty) {
      return const PhonePushParseResult.failure(
        'missing_action',
        '缺少 do 参数',
      );
    }

    final mode = parseMode(params['mode']);
    switch (action) {
      case 'push':
        final content = (params['url'] ?? params['text'] ?? '').trim();
        if (content.isEmpty) {
          return const PhonePushParseResult.failure(
            'empty_content',
            '推送内容不能为空',
          );
        }
        return PhonePushParseResult.success(
          PhonePushCommand(
            action: PhonePushActionKind.push,
            content: content,
            mode: mode,
          ),
        );
      case 'search':
        final word = (params['word'] ?? params['text'] ?? '').trim();
        if (word.isEmpty) {
          return const PhonePushParseResult.failure(
            'empty_keyword',
            '搜索关键词不能为空',
          );
        }
        return PhonePushParseResult.success(
          PhonePushCommand(
            action: PhonePushActionKind.search,
            content: word,
          ),
        );
      case 'setting':
        final url = (params['text'] ?? params['url'] ?? '').trim();
        if (url.isEmpty) {
          return const PhonePushParseResult.failure(
            'empty_interface_url',
            '接口地址不能为空',
          );
        }
        return PhonePushParseResult.success(
          PhonePushCommand(
            action: PhonePushActionKind.setting,
            content: url,
            name: (params['name'] ?? '').trim(),
          ),
        );
      case 'live':
      case 'live_setting':
        final url = (params['url'] ?? params['text'] ?? '').trim();
        final uri = Uri.tryParse(url);
        if (url.isEmpty) {
          return const PhonePushParseResult.failure(
            'empty_live_url',
            '直播源地址不能为空',
          );
        }
        if (uri == null ||
            (uri.scheme != 'http' && uri.scheme != 'https') ||
            uri.host.isEmpty) {
          return const PhonePushParseResult.failure(
            'invalid_live_url',
            '直播源必须是 HTTP(S) 地址',
          );
        }
        return PhonePushParseResult.success(
          PhonePushCommand(
            action: PhonePushActionKind.live,
            content: url,
            name: (params['name'] ?? '').trim(),
            ua: (params['ua'] ?? '').trim(),
            epg: (params['epg'] ?? '').trim(),
            logo: (params['logo'] ?? '').trim(),
          ),
        );
      case 'input':
        final text = params['text'] ?? '';
        if (text.isEmpty) {
          return const PhonePushParseResult.failure(
            'empty_input',
            '输入内容不能为空',
          );
        }
        return PhonePushParseResult.success(
          PhonePushCommand(
            action: PhonePushActionKind.input,
            content: text,
          ),
        );
      default:
        return PhonePushParseResult.failure(
          'unsupported_action',
          '暂不支持 do=$action',
        );
    }
  }
}
