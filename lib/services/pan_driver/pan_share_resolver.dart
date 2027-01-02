import 'package:yuanying/services/pan_driver/pan_account_repository.dart';
import 'package:yuanying/services/pan_driver/pan_account.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/services/pan_driver/pan_playback_session.dart';
import 'package:yuanying/modules/net_cloud/services/pan_driver_credential_bridge.dart';

class PanShareEntry {
  PanShareEntry({
    required this.provider,
    required this.share,
    required this.files,
    required this.accountId,
    required this.accountRevision,
    this.vaultBacked = false,
  });

  final String provider;
  final Map<String, dynamic> share;
  final List<Map<String, dynamic>> files;
  final String? accountId;
  int? accountRevision;
  final bool vaultBacked;
}

class PanShareResolver {
  PanShareResolver({
    PanDriverClient? client,
    PanDriverCredentialBridge? credentials,
  }) : client = client ?? PanDriverClient.instance,
       credentials = credentials ?? PanDriverCredentialBridge();

  final PanDriverClient client;
  final PanDriverCredentialBridge credentials;
  final PanAccountRepository _accounts = PanAccountRepository.instance;

  Future<PanShareEntry> resolve({
    required String provider,
    required String url,
    String password = '',
  }) async {
    final vaultAccount = credentials.snapshot(provider);
    final account = vaultAccount == null ? _accounts.activeOf(provider) : null;
    final usableAccount = account?.needsLogin == true ? null : account;
    final auth = vaultAccount?.auth ?? usableAccount?.auth;
    final accountId = vaultAccount?.accountId ?? usableAccount?.id;
    var accountRevision = vaultAccount?.revision ?? usableAccount?.revision;
    final data = await client.resolveShare(
      provider: provider,
      url: url,
      password: password,
      auth: auth,
    );
    accountRevision = await _applyPatch(
      provider: provider,
      accountId: accountId,
      accountRevision: accountRevision,
      data: data,
      vaultBacked: vaultAccount != null,
    );
    final rawShare = data['share'];
    final rawFiles = data['files'];
    final files = <Map<String, dynamic>>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        if (item is Map) {
          files.add(Map<String, dynamic>.from(item));
        }
      }
    }
    return PanShareEntry(
      provider: provider,
      share: rawShare is Map
          ? Map<String, dynamic>.from(rawShare)
          : const <String, dynamic>{},
      files: files,
      accountId: accountId,
      accountRevision: accountRevision,
      vaultBacked: vaultAccount != null,
    );
  }

  Future<List<Map<String, dynamic>>> list(
    PanShareEntry entry,
    String parentId,
  ) async {
    final auth = _authFor(entry);
    final data = await client.shareList(
      provider: entry.provider,
      share: entry.share,
      parent: parentId,
      auth: auth,
    );
    entry.accountRevision = await _applyPatch(
      provider: entry.provider,
      accountId: entry.accountId,
      accountRevision: entry.accountRevision,
      data: data,
      vaultBacked: entry.vaultBacked,
    );
    final raw = data['files'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<PanPlaybackSession> preparePlayback(
    PanShareEntry entry,
    Map<String, dynamic> file,
  ) async {
    final auth = _authFor(entry);
    try {
      final data = await client.shareFileUrl(
        provider: entry.provider,
        share: entry.share,
        file: file,
        auth: auth,
        forPlayback: true,
      );
      entry.accountRevision = await _applyPatch(
        provider: entry.provider,
        accountId: entry.accountId,
        accountRevision: entry.accountRevision,
        data: data,
        vaultBacked: entry.vaultBacked,
      );
      final source = PanMediaSource.fromJson(data);
      if (source.url.isEmpty) {
        throw const PanDriverException(
          code: 'invalid_response',
          message: '本地网盘驱动没有返回可用播放地址',
        );
      }
      return PanPlaybackSession.open(
        provider: entry.provider,
        share: entry.share,
        file: file,
        initial: source,
        cleanupToken: data['cleanupToken']?.toString(),
        accountId: entry.accountId,
        accountRevision: entry.accountRevision,
        client: client,
        vaultBacked: entry.vaultBacked,
        credentials: credentials,
      );
    } on PanDriverException catch (error) {
      if (error.code == 'login_required' && entry.accountId != null) {
        if (entry.vaultBacked && entry.accountRevision != null) {
          await credentials.markNeedsLogin(
            provider: entry.provider,
            accountId: entry.accountId!,
            expectedRevision: entry.accountRevision!,
          );
        } else if (!entry.vaultBacked) {
          await _accounts.markNeedsLogin(
            entry.accountId!,
            expectedRevision: entry.accountRevision,
          );
        }
      }
      rethrow;
    }
  }

  Map<String, dynamic>? _authFor(PanShareEntry entry) {
    if (!entry.vaultBacked) return _accountFor(entry)?.auth;
    final snapshot = credentials.snapshot(entry.provider);
    if (snapshot == null ||
        snapshot.accountId != entry.accountId ||
        (entry.accountRevision != null &&
            snapshot.revision != entry.accountRevision)) {
      throw const PanDriverException(
        code: 'account_changed',
        message: '账号已变化，请重新打开分享',
      );
    }
    return snapshot.auth;
  }

  PanAccount? _accountFor(PanShareEntry entry) {
    final id = entry.accountId;
    if (id == null) return null;
    final account = _accounts.find(id);
    if (account == null ||
        (entry.accountRevision != null &&
            account.revision != entry.accountRevision)) {
      throw const PanDriverException(
        code: 'account_changed',
        message: '账号已变化，请重新打开分享',
      );
    }
    return account;
  }

  Future<int?> _applyPatch({
    required String provider,
    required String? accountId,
    required int? accountRevision,
    required Map<String, dynamic> data,
    required bool vaultBacked,
  }) async {
    if (accountId == null || accountRevision == null) return accountRevision;
    final rawPatch = data['authPatch'];
    if (rawPatch is! Map || rawPatch.isEmpty) return accountRevision;
    final patch = Map<String, dynamic>.from(rawPatch);
    if (vaultBacked) {
      await credentials.mergeAuthPatch(
        provider: provider,
        accountId: accountId,
        expectedRevision: accountRevision,
        patch: patch,
      );
      return credentials.snapshot(provider)?.revision ?? accountRevision;
    }
    await _accounts.mergeAuthPatch(
      accountId: accountId,
      expectedRevision: accountRevision,
      patch: patch,
    );
    return accountRevision;
  }
}
