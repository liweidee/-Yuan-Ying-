import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:synchronized/synchronized.dart';

import 'package:yuanying/core/constants/pan_driver_storage_keys.dart';
import 'package:yuanying/services/pan_driver/pan_account.dart';

/// 同一网盘支持多账号；每个网盘各自维护一个当前账号。
class PanAccountRepository extends GetxController {
  PanAccountRepository._();
  static final PanAccountRepository instance = PanAccountRepository._();

  final Lock _lock = Lock();
  final RxInt revision = 0.obs;

  Box get _box => Hive.box(PanDriverStorageKeys.box);

  List<PanAccount> _readAccounts() {
    final raw = _box.get(PanDriverStorageKeys.accounts);
    if (raw is! List) return [];
    final result = <PanAccount>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final account = PanAccount.fromJson(item);
      if (account.id.isEmpty || account.provider.isEmpty) continue;
      result.add(account);
    }
    return result;
  }

  Map<String, String> _readActive() {
    final raw = _box.get(PanDriverStorageKeys.activeAccounts);
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.value?.toString().isNotEmpty == true)
          entry.key.toString(): entry.value.toString(),
    };
  }

  List<PanAccount> get accounts => List.unmodifiable(_readAccounts());

  List<PanAccount> accountsOf(String provider) =>
      _readAccounts().where((account) => account.provider == provider).toList();

  PanAccount? find(String id) {
    for (final account in _readAccounts()) {
      if (account.id == id) return account;
    }
    return null;
  }

  String? activeIdOf(String provider) {
    final active = _readActive()[provider];
    return active != null && find(active) != null ? active : null;
  }

  PanAccount? activeOf(String provider) {
    final id = activeIdOf(provider);
    return id == null ? null : find(id);
  }

  Future<void> _write(List<PanAccount> accounts) async {
    await _box.put(
      PanDriverStorageKeys.accounts,
      accounts.map((account) => account.toJson()).toList(),
    );
    revision.value++;
  }

  Future<PanAccount> saveLogin({
    String? accountId,
    required String provider,
    required Map<String, dynamic> auth,
    String nickname = '',
    bool activate = true,
  }) => _lock.synchronized(() async {
    final now = DateTime.now();
    final accounts = _readAccounts();
    final index = accountId == null
        ? -1
        : accounts.indexWhere((account) => account.id == accountId);
    if (index >= 0 && accounts[index].provider != provider) {
      throw StateError('登录账号与所选网盘不一致');
    }
    final previous = index >= 0 ? accounts[index] : null;
    final saved = PanAccount(
      id: previous?.id ?? newPanAccountId(),
      provider: provider,
      customName: previous?.customName ?? '',
      nickname: nickname.trim().isNotEmpty
          ? nickname.trim()
          : previous?.nickname ?? '',
      auth: Map.unmodifiable(Map<String, dynamic>.from(auth)),
      revision: (previous?.revision ?? 0) + 1,
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
      needsLogin: false,
    );
    if (index >= 0) {
      accounts[index] = saved;
    } else {
      accounts.add(saved);
    }
    await _write(accounts);
    if (activate || activeIdOf(provider) == null) {
      await _setActiveUnlocked(saved);
    }
    return saved;
  });

  Future<bool> mergeAuthPatch({
    required String accountId,
    required int expectedRevision,
    required Map<String, dynamic> patch,
  }) => _lock.synchronized(() async {
    if (patch.isEmpty) return true;
    final accounts = _readAccounts();
    final index = accounts.indexWhere((account) => account.id == accountId);
    if (index < 0 || accounts[index].revision != expectedRevision) return false;
    final previous = accounts[index];
    accounts[index] = previous.copyWith(
      auth: Map.unmodifiable({...previous.auth, ...patch}),
      updatedAt: DateTime.now(),
    );
    await _write(accounts);
    return true;
  });

  Future<void> setActive(String provider, String accountId) =>
      _lock.synchronized(() async {
        final account = find(accountId);
        if (account == null || account.provider != provider) {
          throw StateError('账号不存在');
        }
        await _setActiveUnlocked(account);
      });

  Future<void> _setActiveUnlocked(PanAccount account) async {
    final active = _readActive()..[account.provider] = account.id;
    await _box.put(PanDriverStorageKeys.activeAccounts, active);
    revision.value++;
  }

  Future<void> rename(String accountId, String name) =>
      _lock.synchronized(() async {
        final accounts = _readAccounts();
        final index = accounts.indexWhere((account) => account.id == accountId);
        if (index < 0) return;
        accounts[index] = accounts[index].copyWith(
          customName: name.trim(),
          updatedAt: DateTime.now(),
        );
        await _write(accounts);
      });

  Future<void> markNeedsLogin(
    String accountId, {
    int? expectedRevision,
  }) => _lock.synchronized(() async {
    final accounts = _readAccounts();
    final index = accounts.indexWhere((account) => account.id == accountId);
    if (index < 0) return;
    if (expectedRevision != null &&
        accounts[index].revision != expectedRevision) {
      return;
    }
    if (accounts[index].needsLogin) return;
    accounts[index] = accounts[index].copyWith(needsLogin: true);
    await _write(accounts);
  });

  Future<bool> markVerified({
    required String accountId,
    required int expectedRevision,
    String nickname = '',
    Map<String, dynamic> authPatch = const {},
  }) => _lock.synchronized(() async {
    final accounts = _readAccounts();
    final index = accounts.indexWhere((account) => account.id == accountId);
    if (index < 0 || accounts[index].revision != expectedRevision) return false;
    final previous = accounts[index];
    accounts[index] = previous.copyWith(
      nickname: nickname.trim().isEmpty ? previous.nickname : nickname.trim(),
      auth: authPatch.isEmpty
          ? previous.auth
          : Map.unmodifiable({...previous.auth, ...authPatch}),
      needsLogin: false,
      updatedAt: DateTime.now(),
    );
    await _write(accounts);
    return true;
  });

  Future<void> remove(String accountId) => _lock.synchronized(() async {
    final accounts = _readAccounts();
    final removed = accounts
        .where((account) => account.id == accountId)
        .firstOrNull;
    if (removed == null) return;
    accounts.removeWhere((account) => account.id == accountId);
    await _write(accounts);
    final active = _readActive();
    if (active[removed.provider] == accountId) {
      final next = accounts
          .where((account) => account.provider == removed.provider)
          .firstOrNull;
      if (next == null) {
        active.remove(removed.provider);
        await _box.put(PanDriverStorageKeys.activeAccounts, active);
      } else {
        await _setActiveUnlocked(next);
      }
    }
  });
}
