import 'dart:async';

import 'package:yuanying/modules/net_cloud/upstream/app_services.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/http.dart';
import 'package:yuanying/modules/net_cloud/upstream/diagnostics/app_log.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/auth.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/baidu_share_route.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/ctfile_captcha.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/public_share_route.dart';

class CloudShareResolution {
  const CloudShareResolution({
    required this.session,
    required this.files,
  });

  final BrowseSession session;
  final CloudFilePage files;
}

/// 网盘分享解析的共享业务入口。
///
/// 手动解析页与 iOS 推送都通过这里完成登录判断、解析规则选择、分享验证和
/// 首屏目录读取，避免两个入口各自维护一套协议流程。
abstract final class CloudShareResolver {
  static bool usesPublicRoute(
    AppServices services,
    CloudPlatform? platform,
  ) {
    return platform != null &&
        services.parserRules.publicParsingAllowed(platform) &&
        PublicShareRoute.platforms.contains(platform) &&
        (platform == CloudPlatform.baidu || services.parserRules.configured) &&
        services.parserRules.publicPreferred(platform);
  }

  static bool requiresLogin(
    AppServices services,
    CloudPlatform platform,
  ) {
    final publicRoute = usesPublicRoute(services, platform);
    return !publicRoute &&
        (platform.shareRequiresAccount ||
            platform == CloudPlatform.baidu && !publicRoute) &&
        !LoginCredentials.stored(
          platform,
          services.vault.credential(platform),
        );
  }

  static Future<CloudShareResolution> resolve({
    required AppServices services,
    required ParsedLink link,
    String? parserPasswordGrant,
    CtfileCaptchaProof? ctfileProof,
    RequestScope? scope,
    void Function(String stage)? onStage,
  }) async {
    final platform = link.platform;
    require(
      platform != null && link.kind == LinkKind.cloudShare,
      '请使用含分享编号的网盘链接',
    );
    require(platform!.supportsShareParsing, platform.shareUnavailableMessage);
    services.control.checkCloud(platform);

    final publicRoute = usesPublicRoute(services, platform);
    if (!publicRoute &&
        (platform.shareRequiresAccount ||
            platform == CloudPlatform.baidu && !publicRoute) &&
        !LoginCredentials.stored(
          platform,
          services.vault.credential(platform),
        )) {
      throw AccountLoginRequired('${platform.label}需要登录');
    }

    final revision = services.vault.credential(platform)?.updatedAt;
    final activeScope = scope ?? RequestScope();
    void checkpoint() {
      services.control.checkCloud(platform);
      require(!activeScope.token.isCancelled, '解析已取消');
      RequestScope.checkpoint();
      require(
        services.vault.credential(platform)?.updatedAt == revision,
        '账号已变化，请重新解析分享',
      );
    }

    final parserHub = services.parserRules;
    final parserSite = publicRoute && parserHub.configured
        ? await activeScope.run(
            () => RequestScope.cancellable(
              parserHub.forNewShare(platform: platform),
            ),
          )
        : null;
    checkpoint();
    onStage?.call('正在验证分享链接…');

    final result = await activeScope
        .run(() async {
          final session = await services.cloud.share(
            link,
            preferQuarkMobileTransfer: false,
            baiduRoute: publicRoute
                ? BaiduShareRoute.publicParser
                : BaiduShareRoute.account,
            parserSiteId: parserSite?.id,
            parserPasswordGrant: parserPasswordGrant,
            ctfileProof: ctfileProof,
          );
          checkpoint();
          onStage?.call('正在读取文件列表…');
          final files = await services.cloud.listPage(
            session,
            session.rootId,
          );
          checkpoint();
          return CloudShareResolution(session: session, files: files);
        })
        .timeout(
          parserSite?.rule.shareTimeout ?? const Duration(seconds: 90),
          onTimeout: () {
            activeScope.cancel();
            throw const AppException('解析超时，请检查网络后重试');
          },
        );
    checkpoint();
    DiagnosticLog.event(
      'parse.ready',
      fields: {
        'platform': platform.name,
        'count': result.files.files.length,
      },
    );
    services.rememberInBackground(
      link,
      title: result.session.title,
      itemCount: result.files.files.length,
    );
    checkpoint();
    return result;
  }
}
