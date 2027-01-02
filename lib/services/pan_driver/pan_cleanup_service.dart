import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:synchronized/synchronized.dart';

import 'package:yuanying/core/constants/pan_driver_storage_keys.dart';
import 'package:yuanying/services/pan_driver/pan_account_repository.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/modules/net_cloud/services/pan_driver_credential_bridge.dart';

class PanCleanupJob {
  const PanCleanupJob({
    required this.token,
    required this.provider,
    required this.accountId,
    required this.accountRevision,
    required this.createdAt,
    this.vaultBacked = false,
  });

  final String token;
  final String provider;
  final String? accountId;
  final int? accountRevision;
  final int createdAt;
  final bool vaultBacked;

  factory PanCleanupJob.fromJson(Map<dynamic, dynamic> json) => PanCleanupJob(
    token: json['token']?.toString() ?? '',
    provider: json['provider']?.toString() ?? '',
    accountId: json['accountId']?.toString(),
    accountRevision: json['accountRevision'] is num
        ? (json['accountRevision'] as num).toInt()
        : null,
    createdAt: json['createdAt'] is num
        ? (json['createdAt'] as num).toInt()
        : 0,
    vaultBacked: json['vaultBacked'] == true,
  );

  Map<String, dynamic> toJson() => {
    'token': token,
    'provider': provider,
    'accountId': accountId,
    'accountRevision': accountRevision,
    'createdAt': createdAt,
    'vaultBacked': vaultBacked,
  };
}

class PanCleanupService extends GetxService {
  PanCleanupService._();
  static final PanCleanupService instance = PanCleanupService._();

  final Lock _lock = Lock();
  final RxInt count = 0.obs;

  Box get _box => Hive.box(PanDriverStorageKeys.box);

  List<PanCleanupJob> get jobs {
    final raw = _box.get(PanDriverStorageKeys.cleanupJobs);
    if (raw is! List) return const [];
    final result = <PanCleanupJob>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final job = PanCleanupJob.fromJson(item);
      if (job.token.isNotEmpty) result.add(job);
    }
    return result;
  }

  bool hasJobsForAccount(String accountId) =>
      jobs.any((job) => job.accountId == accountId);

  Future<void> stage(PanCleanupJob job) => _lock.synchronized(() async {
    if (job.token.isEmpty) return;
    final current = jobs;
    if (current.any((item) => item.token == job.token)) return;
    await _write([...current, job]);
  });

  Future<void> _write(List<PanCleanupJob> values) async {
    await _box.put(
      PanDriverStorageKeys.cleanupJobs,
      values.map((job) => job.toJson()).toList(),
    );
    count.value = values.length;
  }

  Future<void> drain() => _lock.synchronized(() async {
    final remaining = <PanCleanupJob>[];
    for (final job in jobs) {
      Map<String, dynamic>? auth;
      if (job.vaultBacked) {
        if (job.accountId == null) {
          auth = const <String, dynamic>{};
        } else {
          final snapshot = PanDriverCredentialBridge().snapshot(job.provider);
          if (snapshot != null && snapshot.accountId == job.accountId) {
            auth = snapshot.auth;
          }
        }
      } else {
        final account = job.accountId == null
            ? null
            : PanAccountRepository.instance.find(job.accountId!);
        final revisionMatches =
            job.accountRevision == null ||
            account?.revision == job.accountRevision;
        if (account != null && revisionMatches) {
          auth = account.auth;
        }
      }
      if (auth != null) {
        try {
          await PanDriverClient.instance.cleanup(
            job.token,
            auth: auth.isEmpty ? null : auth,
          );
          continue;
        } on PanDriverException {
          remaining.add(job);
          continue;
        }
      }
      remaining.add(job);
    }
    await _write(remaining);
  });

  Future<void> purgeToken(String token) => _lock.synchronized(() async {
    await _write(jobs.where((job) => job.token != token).toList());
  });
}
