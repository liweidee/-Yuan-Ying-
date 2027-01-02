import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:yuanying/main.dart' show webViewEnvironment;
import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_share_resolver.dart';
import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/parser_rules/hub.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/auth.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/ctfile_captcha.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/links.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/browser_page.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/ctfile_verification_page.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/login_page.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/parser_site_picker.dart';

bool _resolvingShare = false;

/// 使用内置网盘直接解析分享，成功后进入文件列表。
///
/// 不打开解析表单；加载、登录、解析密码和安全验证仍复用网盘原有交互。
Future<void> openNetCloudSharePush({
  required BuildContext context,
  required String content,
}) async {
  if (_resolvingShare) return;
  _resolvingShare = true;
  SmartDialog.showLoading(msg: '正在解析网盘分享…');
  try {
    final service = CloudDriveService.instance;
    await service.initialize(
      webEnvironmentProvider: () async => webViewEnvironment,
    );
    await CloudDownloadManager.instance.initialize(service);
    if (!context.mounted) return;

    final link = _firstCloudShare(content);
    if (link == null) {
      throw const AppException('未识别到可解析的网盘分享链接');
    }
    final result = await _resolveWithPrompts(
      context: context,
      service: service,
      link: link,
    );
    if (!context.mounted) return;

    await SmartDialog.dismiss(status: SmartStatus.loading);
    if (!context.mounted) return;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BrowserPage(
            service.app,
            result.session,
            initialItems: result.files.files,
            initialCursor: result.files.nextCursor,
          ),
        ),
      ),
    );
  } finally {
    _resolvingShare = false;
    await SmartDialog.dismiss(status: SmartStatus.loading);
  }
}

ParsedLink? _firstCloudShare(String content) {
  for (final link in LinkParser.parse(content)) {
    if (link.kind == LinkKind.cloudShare && link.platform != null) {
      return link;
    }
  }
  return null;
}

Future<CloudShareResolution> _resolveWithPrompts({
  required BuildContext context,
  required CloudDriveService service,
  required ParsedLink link,
}) async {
  service.app.parserRules.start();
  String? parserPasswordGrant;
  CtfileCaptchaProof? ctfileProof;

  while (true) {
    try {
      SmartDialog.showLoading(msg: '正在解析网盘分享…');
      return await CloudShareResolver.resolve(
        services: service.app,
        link: link,
        parserPasswordGrant: parserPasswordGrant,
        ctfileProof: ctfileProof,
      );
    } on AccountLoginRequired {
      await SmartDialog.dismiss(status: SmartStatus.loading);
      final platform = link.platform!;
      if (!context.mounted) {
        throw const AppException('网盘登录页面已关闭');
      }
      await openLogin(context, service.app, platform);
      if (!LoginCredentials.stored(
        platform,
        service.app.vault.credential(platform),
      )) {
        throw AppException('${platform.label}尚未完成登录');
      }
    } on CtfileShareVerificationRequired catch (error) {
      await SmartDialog.dismiss(status: SmartStatus.loading);
      if (!context.mounted) {
        throw const AppException('城通安全验证页面已关闭');
      }
      final proof = await Navigator.of(context).push<CtfileCaptchaProof>(
        MaterialPageRoute(
          builder: (_) => CtfileVerificationPage(service.app, error.challenge),
        ),
      );
      if (proof == null) throw const AppException('已取消城通安全验证');
      ctfileProof = proof;
    } on ParserPasswordRequired catch (error) {
      await SmartDialog.dismiss(status: SmartStatus.loading);
      if (!context.mounted) {
        throw const AppException('解析密码窗口已关闭');
      }
      final grant = await showParserPasswordDialog(
        context,
        service.app.parserRules,
        error.siteId,
        resolveUcPassword: service.app.cloud.publicPasswords.fromUcCommand,
      );
      if (grant == null) throw const AppException('未提供解析密码');
      parserPasswordGrant = grant;
    }
  }
}
