import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/models/push_route_plan.dart';
import 'package:yuanying/services/magnet/magnet_models.dart';

/// 将手机推送内容转换为详情页路由参数。
///
/// 该层刻意保持同步、无网络、无 UI 状态和无可变全局状态，便于单元测试，
/// 也避免手机推送服务反过来依赖首页推送弹窗或播放器实现。
class PushRoutePlanner {
  PushRoutePlanner._();

  static final RegExp _mediaSuffix = RegExp(
    r'\.(m3u8|mp4|flv|mpd|mkv|mov|m4v|ts|webm|strm)(\?|#|$)',
    caseSensitive: false,
  );

  static PushPlanResult planPlayback({
    required String rawContent,
    required PhonePushMode mode,
    required String controllerTag,
    Map<String, dynamic>? pushAgentSite,
    bool allowLocalFile = false,
  }) {
    final content = _normalizeContent(rawContent);
    if (content.isEmpty) {
      return const PushPlanResult.failure(
        'empty_content',
        '推送内容不能为空',
      );
    }
    if (!allowLocalFile && _looksLikeLocalFile(content)) {
      return const PushPlanResult.failure(
        'local_file_not_allowed',
        '手机推送不支持本机文件路径',
      );
    }

    final isMagnet = MagnetUri.isMagnet(content);
    final isHttp = _isHttpUrl(content);
    if (!isMagnet && !isHttp) {
      return const PushPlanResult.failure(
        'unsupported_scheme',
        '仅支持 HTTP(S) 链接和 magnet 链接',
      );
    }

    final resolvedMode = switch (mode) {
      PhonePushMode.auto when isMagnet => PhonePushMode.magnet,
      PhonePushMode.auto when _looksLikeMediaUrl(content) =>
        PhonePushMode.direct,
      PhonePushMode.auto when pushAgentSite != null => PhonePushMode.agent,
      PhonePushMode.auto => PhonePushMode.direct,
      _ => mode,
    };
    if (resolvedMode == PhonePushMode.direct && !isHttp) {
      return const PushPlanResult.failure(
        'invalid_direct_url',
        '直链播放仅支持 HTTP(S) 地址',
      );
    }
    if (resolvedMode == PhonePushMode.agent && !isHttp) {
      return const PushPlanResult.failure(
        'invalid_agent_url',
        '网盘或页面解析仅支持 HTTP(S) 地址',
      );
    }

    return switch (resolvedMode) {
      PhonePushMode.direct => _planDirect(
        content,
        controllerTag,
        allowLocalFile: allowLocalFile,
      ),
      PhonePushMode.agent => _planAgent(
        content,
        controllerTag,
        pushAgentSite,
      ),
      PhonePushMode.magnet => _planMagnet(content, controllerTag),
      PhonePushMode.auto => const PushPlanResult.failure(
        'invalid_mode',
        '无法确定推送方式',
      ),
    };
  }

  static String _normalizeContent(String raw) {
    for (final line in raw.split('\n')) {
      final value = line.trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static bool _looksLikeMediaUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return false;
    return _mediaSuffix.hasMatch(uri.path);
  }

  static bool _looksLikeLocalFile(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('file:') ||
        value.startsWith('/') ||
        value.startsWith(r'\\') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value);
  }

  static String _normalizeLocalFile(String value) {
    if (value.startsWith('file://')) return value;
    return Uri.file(value).toString();
  }

  static PushPlanResult _planDirect(
    String content,
    String controllerTag, {
    required bool allowLocalFile,
  }) {
    final directUrl = allowLocalFile && _looksLikeLocalFile(content)
        ? _normalizeLocalFile(content)
        : content;
    return PushPlanResult.success(
      PushRoutePlan(
        route: AppPages.detail,
        arguments: {
          'isPush': true,
          'directUrl': directUrl,
          'directTitle': '手机推送',
          '_controllerTag': controllerTag,
        },
      ),
    );
  }

  static PushPlanResult _planAgent(
    String content,
    String controllerTag,
    Map<String, dynamic>? pushAgentSite,
  ) {
    if (pushAgentSite == null) {
      return const PushPlanResult.failure(
        'push_agent_missing',
        '需要先配置 push_agent 线路',
      );
    }
    final api = pushAgentSite['api']?.toString().trim() ?? '';
    final uri = Uri.tryParse(api);
    if (api.isEmpty || uri == null || uri.host.isEmpty) {
      return const PushPlanResult.failure(
        'push_agent_invalid',
        'push_agent 线路配置无效',
      );
    }
    final pwd = uri.queryParameters['pwd'] ?? 'tinydust';
    return PushPlanResult.success(
      PushRoutePlan(
        route: AppPages.detail,
        arguments: {
          'vodId': content,
          'site': Map<String, dynamic>.from(pushAgentSite),
          'pwd': pwd,
          '_controllerTag': controllerTag,
          'phonePushAutoPlay': true,
        },
      ),
    );
  }

  static PushPlanResult _planMagnet(
    String content,
    String controllerTag,
  ) {
    if (!MagnetUri.isMagnet(content)) {
      return const PushPlanResult.failure(
        'invalid_magnet',
        '请输入 magnet: 开头的磁力链接',
      );
    }
    return PushPlanResult.success(
      PushRoutePlan(
        route: AppPages.detail,
        arguments: {
          'isMagnetMode': true,
          'magnetUrl': content,
          'magnetAutoPlay': true,
          'directTitle': MagnetUri.displayNameFromMagnet(content) ?? '磁力播放',
          'sourceName': '磁力',
          '_controllerTag': controllerTag,
        },
      ),
    );
  }
}
