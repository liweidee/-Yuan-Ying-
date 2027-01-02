import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';
import 'package:yuanying/modules/net_cloud/upstream/domain/auth.dart';

import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/services/pan_driver/pan_account.dart';

/// 一次本地推送可使用的 Wenxi 账号快照。
class PanCloudCredentialSnapshot {
  const PanCloudCredentialSnapshot({
    required this.provider,
    required this.platform,
    required this.accountId,
    required this.revision,
    required this.auth,
    required this.displayName,
  });

  final String provider;
  final CloudPlatform platform;
  final String accountId;
  final int revision;
  final Map<String, dynamic> auth;
  final String displayName;
}

/// 把 Wenxi Vault 的当前账号转换为 pan-driver 的无状态 auth。
///
/// pan-driver 仍然不读取任何账号文件；每次请求由这里取得快照，驱动返回的
/// `authPatch` 再按 Wenxi 的 `updatedAt` revision 原子写回同一个账号。
class PanDriverCredentialBridge {
  PanDriverCredentialBridge({CloudDriveService? cloud})
    : _cloud = cloud ?? CloudDriveService.instance;

  final CloudDriveService _cloud;

  static const _platforms = <String, CloudPlatform>{
    'quark': CloudPlatform.quark,
    'uc': CloudPlatform.uc,
    'xunlei': CloudPlatform.xunlei,
    'baidu': CloudPlatform.baidu,
    '123': CloudPlatform.pan123,
    'c139': CloudPlatform.c139,
    'tianyi': CloudPlatform.tianyi,
    'guangya': CloudPlatform.guangya,
    'aliyun': CloudPlatform.aliyun,
    'lanzou': CloudPlatform.lanzou,
    'wopan': CloudPlatform.wopan,
    '115': CloudPlatform.pan115,
    'ctfile': CloudPlatform.ctfile,
    'ilanzou': CloudPlatform.ilanzou,
    'weiyun': CloudPlatform.weiyun,
    'feijipan': CloudPlatform.feijipan,
    'pikpak': CloudPlatform.pikpak,
  };

  static const _secretFields = <CloudPlatform, Map<String, String>>{
    CloudPlatform.baidu: {
      'baidu.installation_device': 'installationDevice',
    },
    CloudPlatform.pan123: {
      'pan123.login_uuid': 'loginUuid',
      'pan123.access_token': 'accessToken',
    },
    CloudPlatform.xunlei: {
      'xunlei.device_id': 'deviceId',
      'xunlei.peer_id': 'peerId',
      'xunlei.device_sign': 'deviceSign',
    },
  };

  static CloudPlatform? platformOf(String provider) => _platforms[provider];

  Future<void> ensureInitialized() async {
    if (!_cloud.isInitialized) await _cloud.initialize();
  }

  PanCloudCredentialSnapshot? snapshot(String provider) {
    if (!_cloud.isInitialized) return null;
    final platform = platformOf(provider);
    if (platform == null) return null;
    final vault = _cloud.vault;
    final accountId = vault.activeAccountId(platform);
    if (accountId == null) return null;
    final credential = vault.credentialFor(platform, accountId);
    if (credential == null ||
        !LoginCredentials.stored(platform, credential) ||
        credential.field('autoLoginBlocked') == '1') {
      return null;
    }
    final auth = <String, dynamic>{...credential.fields};
    final secrets = _secretFields[platform] ?? const <String, String>{};
    if (secrets.isNotEmpty) {
      vault.withAccount(platform, accountId, () {
        for (final entry in secrets.entries) {
          final value = vault.secret(entry.key);
          if (value != null && value.isNotEmpty) {
            auth.putIfAbsent(entry.value, () => value);
          }
        }
      });
    }
    return PanCloudCredentialSnapshot(
      provider: provider,
      platform: platform,
      accountId: accountId,
      revision: credential.updatedAt,
      auth: Map.unmodifiable(auth),
      displayName:
          vault
              .profiles(platform)
              .where((profile) => profile.id == accountId)
              .map((profile) => profile.name)
              .firstOrNull ??
          credential.label,
    );
  }

  Future<bool> mergeAuthPatch({
    required String provider,
    required String accountId,
    required int expectedRevision,
    required Map<String, dynamic> patch,
  }) async {
    if (!_cloud.isInitialized || patch.isEmpty) return true;
    final platform = platformOf(provider);
    if (platform == null) return false;
    final vault = _cloud.vault;
    return vault.withAccount(platform, accountId, () {
      final current = vault.credentialFor(platform, accountId);
      if (current == null || current.updatedAt != expectedRevision) {
        return false;
      }
      final fields = <String, String>{
        for (final entry in patch.entries)
          if (entry.value != null) entry.key: entry.value.toString(),
      };
      if (fields.isEmpty) return true;
      return vault.replaceCredential(
        platform,
        current,
        current.withFields(fields),
      );
    });
  }

  Future<bool> markNeedsLogin({
    required String provider,
    required String accountId,
    required int expectedRevision,
  }) async {
    if (!_cloud.isInitialized) return false;
    final platform = platformOf(provider);
    if (platform == null) return false;
    final vault = _cloud.vault;
    return vault.withAccount(platform, accountId, () {
      final current = vault.credentialFor(platform, accountId);
      if (current == null || current.updatedAt != expectedRevision) {
        return false;
      }
      return vault.replaceCredential(
        platform,
        current,
        current.withFields({'autoLoginBlocked': '1'}),
      );
    });
  }

  /// 供旧 pan-driver 账号页迁移使用的只读描述。
  PanAccount? legacyAccount(String provider) {
    final value = snapshot(provider);
    if (value == null) return null;
    return PanAccount(
      id: value.accountId,
      provider: provider,
      nickname: value.displayName,
      auth: value.auth,
      revision: value.revision,
      createdAt: DateTime.fromMillisecondsSinceEpoch(value.revision),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(value.revision),
    );
  }
}
