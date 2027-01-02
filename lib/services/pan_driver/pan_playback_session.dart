import 'package:yuanying/services/pan_driver/pan_account_repository.dart';
import 'package:yuanying/services/pan_driver/pan_cleanup_service.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/modules/net_cloud/services/pan_driver_credential_bridge.dart';

class PanMediaSource {
  const PanMediaSource({
    required this.url,
    required this.headers,
    this.fileName,
    this.expectedSize,
    this.checksumType,
    this.checksumValue,
    this.expiresAt,
    this.guestDownload = false,
  });

  final String url;
  final Map<String, String> headers;
  final String? fileName;
  final int? expectedSize;
  final String? checksumType;
  final String? checksumValue;
  final int? expiresAt;
  final bool guestDownload;

  factory PanMediaSource.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        if (entry.value != null) {
          headers[entry.key.toString()] = entry.value.toString();
        }
      }
    }
    return PanMediaSource(
      url: json['url']?.toString() ?? '',
      headers: Map.unmodifiable(headers),
      fileName: json['fileName']?.toString(),
      expectedSize: json['expectedSize'] is num
          ? (json['expectedSize'] as num).toInt()
          : null,
      checksumType: json['checksumType']?.toString(),
      checksumValue: json['checksumValue']?.toString(),
      expiresAt: json['expiresAt'] is num
          ? (json['expiresAt'] as num).toInt()
          : null,
      guestDownload: json['guestDownload'] == true,
    );
  }
}

/// 一个已解析播放来源的生命周期。刷新保持原分享、文件与账号版本；
/// 最后一个使用者释放后才执行临时转存清理。
class PanPlaybackSession {
  PanPlaybackSession._(
    this._client,
    this.provider,
    this.share,
    this.file,
    this.accountId,
    this.accountRevision,
    this._media,
    this._cleanupToken,
    this._vaultBacked,
    this._credentials,
  );

  final PanDriverClient _client;
  final String provider;
  final Map<String, dynamic> share;
  final Map<String, dynamic> file;
  final String? accountId;
  int? accountRevision;
  String? _cleanupToken;
  PanMediaSource _media;
  final bool _vaultBacked;
  final PanDriverCredentialBridge _credentials;
  int _holders = 1;
  bool _released = false;

  PanMediaSource get media => _media;
  String? get cleanupToken => _cleanupToken;

  static Future<PanPlaybackSession> open({
    required String provider,
    required Map<String, dynamic> share,
    required Map<String, dynamic> file,
    required PanMediaSource initial,
    String? cleanupToken,
    String? accountId,
    int? accountRevision,
    PanDriverClient? client,
    bool vaultBacked = false,
    PanDriverCredentialBridge? credentials,
  }) async {
    final driver = client ?? PanDriverClient.instance;
    if (cleanupToken != null && cleanupToken.isNotEmpty) {
      await PanCleanupService.instance.stage(
        PanCleanupJob(
          token: cleanupToken,
          provider: provider,
          accountId: accountId,
          accountRevision: accountRevision,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          vaultBacked: vaultBacked,
        ),
      );
    }
    return PanPlaybackSession._(
      driver,
      provider,
      Map.unmodifiable(share),
      Map.unmodifiable(file),
      accountId,
      accountRevision,
      initial,
      cleanupToken,
      vaultBacked,
      credentials ?? PanDriverCredentialBridge(),
    );
  }

  Future<bool> _accountStillCurrent() async {
    final id = accountId;
    if (id == null) return true;
    if (_vaultBacked) {
      final snapshot = _credentials.snapshot(provider);
      return snapshot != null && snapshot.accountId == id;
    }
    final account = PanAccountRepository.instance.find(id);
    return account != null &&
        (accountRevision == null || account.revision == accountRevision);
  }

  Future<PanMediaSource> _resolve({required bool playback}) async {
    if (!await _accountStillCurrent()) {
      throw const PanDriverException(
        code: 'account_changed',
        message: '账号已变化，请重新打开文件',
      );
    }
    final vaultAccount = _vaultBacked ? _credentials.snapshot(provider) : null;
    final account = _vaultBacked || accountId == null
        ? null
        : PanAccountRepository.instance.find(accountId!);
    final auth = _vaultBacked ? vaultAccount?.auth : account?.auth;
    try {
      final data = await _client.shareFileUrl(
        provider: provider,
        share: share,
        file: file,
        auth: auth,
        forPlayback: playback,
      );
      final patch = data['authPatch'];
      if (_vaultBacked &&
          accountId != null &&
          accountRevision != null &&
          patch is Map &&
          patch.isNotEmpty) {
        await _credentials.mergeAuthPatch(
          provider: provider,
          accountId: accountId!,
          expectedRevision: vaultAccount?.revision ?? accountRevision!,
          patch: Map<String, dynamic>.from(patch),
        );
        accountRevision =
            _credentials.snapshot(provider)?.revision ?? accountRevision;
      } else if (account != null && patch is Map && patch.isNotEmpty) {
        await PanAccountRepository.instance.mergeAuthPatch(
          accountId: account.id,
          expectedRevision: account.revision,
          patch: Map<String, dynamic>.from(patch),
        );
      }
      final nextToken = data['cleanupToken']?.toString();
      if (nextToken != null && nextToken.isNotEmpty) {
        _cleanupToken ??= nextToken;
        await PanCleanupService.instance.stage(
          PanCleanupJob(
            token: nextToken,
            provider: provider,
            accountId: accountId,
            accountRevision: accountRevision,
            createdAt: DateTime.now().millisecondsSinceEpoch,
            vaultBacked: _vaultBacked,
          ),
        );
      }
      final source = PanMediaSource.fromJson(data);
      if (source.url.isEmpty) {
        throw const PanDriverException(
          code: 'invalid_response',
          message: '本地网盘驱动没有返回可用播放地址',
        );
      }
      _media = source;
      return source;
    } on PanDriverException catch (error) {
      if (error.code == 'login_required' && accountId != null) {
        if (_vaultBacked && accountRevision != null) {
          await _credentials.markNeedsLogin(
            provider: provider,
            accountId: accountId!,
            expectedRevision: accountRevision!,
          );
        } else {
          await PanAccountRepository.instance.markNeedsLogin(
            accountId!,
            expectedRevision: accountRevision,
          );
        }
      }
      rethrow;
    }
  }

  Future<PanMediaSource> refresh() => _resolve(playback: true);

  void retain() {
    if (_released) throw StateError('播放来源已经释放');
    _holders++;
  }

  Future<void> release() async {
    if (_released || _holders <= 0) return;
    _holders--;
    if (_holders > 0) return;
    _released = true;
    final token = _cleanupToken;
    if (token == null || token.isEmpty) return;
    final vaultAccount = _vaultBacked ? _credentials.snapshot(provider) : null;
    final account = _vaultBacked || accountId == null
        ? null
        : PanAccountRepository.instance.find(accountId!);
    final cleanupAuth = _vaultBacked ? vaultAccount?.auth : account?.auth;
    final revisionMatches =
        accountId == null ||
        (_vaultBacked
            ? vaultAccount != null && vaultAccount.accountId == accountId
            : account != null &&
                  (accountRevision == null ||
                      account.revision == accountRevision));
    if (!revisionMatches) return;
    try {
      await _client.cleanup(token, auth: cleanupAuth);
      await PanCleanupService.instance.purgeToken(token);
    } on PanDriverException {
      // 持久任务已经存在，后续由启动或下一次 drain 重试。
    }
  }
}
