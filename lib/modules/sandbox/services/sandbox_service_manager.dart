// lib/modules/sandbox/services/sandbox_service_manager.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:synchronized/synchronized.dart';

import 'package:yuanying/modules/sandbox/models/sandbox_service.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_service_state.dart';
import 'package:yuanying/modules/sandbox/services/proot_launcher.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_paths.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_service_store.dart';
import 'package:yuanying/modules/sandbox/services/service_host_bridge.dart';

/// 沙盒服务管理器
class SandboxServiceManager extends GetxService {
  SandboxServiceManager._();
  static final SandboxServiceManager instance = SandboxServiceManager._();

  final Map<String, SandboxServiceState> _states = {};
  final Map<String, SandboxService> _configs = {};
  final Map<String, Timer> _healthTimers = {};
  final Map<String, int> _restartCounts = {};
  final Map<String, Lock> _startLocks = {};
  final Map<int, String> _portOwners = {};
  final Lock _portLock = Lock();

  bool _isShuttingDown = false;

  final RxInt revision = 0.obs;

  Lock _startLockFor(String id) => _startLocks.putIfAbsent(id, () => Lock());

  SandboxServiceState stateOf(String id) =>
      _states.putIfAbsent(id, () => SandboxServiceState());

  SandboxServiceStatus statusOf(String id) =>
      _states[id]?.status ?? SandboxServiceStatus.stopped;

  bool isRunning(String id) => statusOf(id) == SandboxServiceStatus.running;

  int get runningCount => _states.values
      .where((s) => s.status == SandboxServiceStatus.running)
      .length;

  void _notify() {
    revision.value++;
    _syncHostService();
  }

  // ============================================================
  // 端口锁
  // ============================================================
  Future<bool> _claimPort(int port, String serviceId) async {
    return await _portLock.synchronized(() {
      _portOwners.removeWhere((p, owner) => owner == serviceId && p != port);
      final owner = _portOwners[port];
      if (owner != null && owner != serviceId) {
        final ownerStatus = statusOf(owner);
        if (ownerStatus == SandboxServiceStatus.running ||
            ownerStatus == SandboxServiceStatus.starting) {
          return false;
        }
      }
      _portOwners[port] = serviceId;
      return true;
    });
  }

  Future<void> _releasePort(String serviceId) async {
    await _portLock.synchronized(() {
      _portOwners.removeWhere((port, owner) => owner == serviceId);
    });
  }

  String? getPortOwner(int port) => _portOwners[port];

  // ============================================================
  // 前台服务同步
  // ============================================================
  void _syncHostService() {
    if (_isShuttingDown) return;
    final pids = <int>[];
    int running = 0;
    for (final entry in _states.entries) {
      final st = entry.value;
      final config = _configs[entry.key];
      if (config?.keepAlive == false) continue;
      if (st.status == SandboxServiceStatus.running ||
          st.status == SandboxServiceStatus.starting) {
        if (st.pid != null) pids.add(st.pid!);
        if (st.status == SandboxServiceStatus.running) running++;
      }
    }
    // 沙盒清空只更新沙盒 PID；前台服务可能仍被猫影视 Node 使用。
    ServiceHostBridge.instance.sync(pids: pids, serviceCount: running);
  }

  // ============================================================
  // 启动
  // ============================================================
  Future<void> start(
    SandboxService service, {
    required String distroId,
    SandboxHealthType healthType = SandboxHealthType.process,
    String healthPath = '/',
    int maxRestart = 1,
  }) async {
    await _startLockFor(service.id).synchronized(() async {
      await _startInternal(
        service,
        distroId: distroId,
        healthType: healthType,
        healthPath: healthPath,
        maxRestart: maxRestart,
      );
    });
  }

  Future<void> _startInternal(
    SandboxService service, {
    required String distroId,
    required SandboxHealthType healthType,
    required String healthPath,
    required int maxRestart,
  }) async {
    final st = stateOf(service.id);
    _configs[service.id] = service;
    if (st.status == SandboxServiceStatus.running ||
        st.status == SandboxServiceStatus.starting) {
      return;
    }
    if (await _tryAdoptExisting(service)) {
      return;
    }

    if (service.port != null && service.port! > 0) {
      if (service.port! < 1024) {
        final msg = '端口 ${service.port} 低于 1024，Android 应用无法直接绑定';
        st.status = SandboxServiceStatus.error;
        st.lastError = msg;
        st.appendLog('[error] $msg');
        _notify();
        throw Exception(msg);
      }
      if (!await _canBindPort(service.port!)) {
        final msg = '端口 ${service.port} 已被其他进程占用';
        st.status = SandboxServiceStatus.error;
        st.lastError = msg;
        st.appendLog('[error] $msg');
        _notify();
        throw Exception(msg);
      }
      final claimed = await _claimPort(service.port!, service.id);
      if (!claimed) {
        final owner = getPortOwner(service.port!);
        final msg = owner != null
            ? '端口 ${service.port} 已被服务「$owner」占用'
            : '端口 ${service.port} 已被占用';
        st.status = SandboxServiceStatus.error;
        st.lastError = msg;
        st.appendLog('[error] $msg');
        _notify();
        throw Exception(msg);
      }
    }

    st.status = SandboxServiceStatus.starting;
    st.lastError = null;
    st.appendLog('[start] ${service.command}');
    _notify();

    try {
      final env = await ProotLauncher.resolve(distroId);
      if (env == null) {
        throw Exception('PRoot 插件未安装或已损坏');
      }

      final process = await Process.start(
        env.prootExec,
        ProotLauncher.buildArgs(env, ['/bin/sh', '-c', service.command]),
        environment: ProotLauncher.buildEnv(env),
        includeParentEnvironment: false,
      );

      st.process = process;
      st.pid = process.pid;
      st.startedAtMs = DateTime.now().millisecondsSinceEpoch;
      st.appendLog('[proc] pid=${process.pid}');
      await _writePidFile(service.id, process.pid);
      _notify();

      const decoder = Utf8Decoder(allowMalformed: true);
      process.stdout.transform(decoder).transform(const LineSplitter()).listen((
        line,
      ) {
        st.appendLog(line);
        _notify();
      });
      process.stderr.transform(decoder).transform(const LineSplitter()).listen((
        line,
      ) {
        st.appendLog('[err] $line');
        _notify();
      });

      final startedProcess = process;
      startedProcess.exitCode.then((code) {
        if (st.process != startedProcess) return;
        st.appendLog('[proc] exited ($code)');
        st.process = null;
        st.pid = null;
        st.status = SandboxServiceStatus.stopped;
        _stopHealthCheck(service.id);
        _releasePort(service.id);
        unawaited(_deletePidFile(service.id));
        _notify();

        if (_isShuttingDown) return;
        final rc = _restartCounts[service.id] ?? 0;
        if (rc >= maxRestart) {
          st.appendLog('[state] 已达重启上限，不再重启');
          st.status = SandboxServiceStatus.error;
          st.lastError = '进程异常退出（code=$code）';
          _notify();
          return;
        }
        _restartCounts[service.id] = rc + 1;
        st.appendLog('[restart] 第 ${rc + 1} 次重启');
        Future.delayed(const Duration(seconds: 2), () {
          if (_isShuttingDown) return;
          start(
            service,
            distroId: distroId,
            healthType: healthType,
            healthPath: healthPath,
            maxRestart: maxRestart,
          ).catchError(
            (e) => debugPrint('[SandboxServiceManager] restart: $e'),
          );
        });
      });

      await _waitForReady(
        service,
        st,
        process,
        healthType: healthType,
        healthPath: healthPath,
      );

      st.status = SandboxServiceStatus.running;
      st.appendLog('[health] ready');
      _startHealthCheck(
        service,
        distroId,
        healthType: healthType,
        healthPath: healthPath,
      );
      _notify();
    } catch (e) {
      final runningProcess = st.process;
      final runningPid = st.pid;
      st
        ..process = null
        ..pid = null;
      if (runningProcess != null) {
        await _terminateProcess(runningProcess);
      }
      if (runningPid != null && _pidAlive(runningPid)) {
        for (var i = 0; i < 4 && _pidAlive(runningPid); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      final stillAlive = runningPid != null && _pidAlive(runningPid);
      if (!stillAlive) {
        await _deletePidFile(service.id);
      } else {
        st.pid = runningPid;
      }
      st.status = SandboxServiceStatus.error;
      st.lastError = stillAlive ? '启动失败且进程 $runningPid 未退出：$e' : e.toString();
      st.appendLog('[error] $e');
      _releasePort(service.id);
      _notify();
      rethrow;
    }
  }

  Future<void> _waitForReady(
    SandboxService service,
    SandboxServiceState st,
    Process process, {
    required SandboxHealthType healthType,
    required String healthPath,
  }) async {
    for (int i = 0; i < 30; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (st.process == null) {
        throw Exception('进程已退出');
      }
      bool ok = false;
      switch (healthType) {
        case SandboxHealthType.process:
          ok = st.process != null;
          break;
        case SandboxHealthType.tcp:
          if (service.port != null) {
            ok = await _probeTcp(service.port!);
          }
          break;
        case SandboxHealthType.http:
          if (service.port != null) {
            ok = await _probeHttp(service.port!, healthPath);
          }
          break;
      }
      if (ok) return;
    }
    throw Exception('探活超时（15 秒）');
  }

  void _startHealthCheck(
    SandboxService service,
    String distroId, {
    required SandboxHealthType healthType,
    required String healthPath,
  }) {
    _stopHealthCheck(service.id);
    _healthTimers[service.id] = Timer.periodic(
      const Duration(seconds: 5),
      (t) async {
        final st = _states[service.id];
        if (st == null || st.status != SandboxServiceStatus.running) {
          t.cancel();
          return;
        }
        bool ok = false;
        switch (healthType) {
          case SandboxHealthType.process:
            ok = st.process != null || (st.pid != null && _pidAlive(st.pid!));
            break;
          case SandboxHealthType.tcp:
            if (service.port != null) ok = await _probeTcp(service.port!);
            break;
          case SandboxHealthType.http:
            if (service.port != null) {
              ok = await _probeHttp(service.port!, healthPath);
            }
            break;
        }
        if (!ok) {
          st.appendLog('[health] 探活失败');
          t.cancel();
          final process = st.process;
          final pid = st.pid;
          st
            ..process = null
            ..pid = null
            ..status = SandboxServiceStatus.error
            ..lastError = '探活失败';
          await _releasePort(service.id);
          if (process != null) {
            await _terminateProcess(process);
          }
          if (pid != null && _pidAlive(pid)) {
            for (var i = 0; i < 4 && _pidAlive(pid); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 500));
            }
          }
          if (pid != null && _pidAlive(pid)) {
            st
              ..pid = pid
              ..lastError = '探活失败且进程 $pid 未退出';
          } else {
            await _deletePidFile(service.id);
          }
          _notify();
        }
      },
    );
  }

  void _stopHealthCheck(String id) {
    _healthTimers[id]?.cancel();
    _healthTimers.remove(id);
  }

  Future<bool> _probeTcp(int port) async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 800),
      );
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _canBindPort(int port) async {
    try {
      final socket = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        port,
        shared: false,
      );
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _probeHttp(int port, String path) async {
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(milliseconds: 800);
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port$path'));
      final resp = await req.close();
      client.close(force: true);
      return resp.statusCode >= 200 && resp.statusCode < 400;
    } catch (_) {
      return false;
    }
  }

  // ============================================================
  // 停止
  // ============================================================
  Future<void> stop(String id) async {
    _stopHealthCheck(id);
    final st = _states[id];
    if (st == null) return;
    final proc = st.process;
    final pid = st.pid;
    if (proc == null && pid != null) {
      if (!_isManagedProcess(pid)) {
        st
          ..pid = null
          ..status = SandboxServiceStatus.stopped;
        await _deletePidFile(id);
        await _releasePort(id);
        _notify();
        return;
      }
      st.appendLog('[stop] kill pid=$pid');
      try {
        Process.killPid(pid, ProcessSignal.sigterm);
      } catch (_) {}
      for (var i = 0; i < 6 && _pidAlive(pid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (_pidAlive(pid)) {
        try {
          Process.killPid(pid, ProcessSignal.sigkill);
        } catch (_) {}
        for (var i = 0; i < 4 && _pidAlive(pid); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (_pidAlive(pid)) {
          st
            ..status = SandboxServiceStatus.error
            ..lastError = '停止超时：进程 $pid 仍未退出';
          st.appendLog('[error] ${st.lastError}');
          _notify();
          return;
        }
      }
      st
        ..pid = null
        ..status = SandboxServiceStatus.stopped;
      await _deletePidFile(id);
      await _releasePort(id);
      _notify();
      return;
    }
    if (proc == null) {
      st.status = SandboxServiceStatus.stopped;
      await _deletePidFile(id);
      await _releasePort(id);
      _notify();
      return;
    }
    st.appendLog('[stop] sigterm pid=${st.pid}');
    final trackedPid = st.pid;
    await _terminateProcess(proc);
    if (trackedPid != null) {
      for (var i = 0; i < 4 && _pidAlive(trackedPid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (_pidAlive(trackedPid)) {
        st
          ..status = SandboxServiceStatus.error
          ..lastError = '停止超时：进程 $trackedPid 仍未退出';
        st.appendLog('[error] ${st.lastError}');
        _notify();
        return;
      }
    }
    st.process = null;
    st.pid = null;
    st.status = SandboxServiceStatus.stopped;
    await _deletePidFile(id);
    await _releasePort(id);
    _notify();
  }

  Future<void> _terminateProcess(Process process) async {
    try {
      process.kill(ProcessSignal.sigterm);
    } catch (_) {}
    try {
      await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          try {
            process.kill(ProcessSignal.sigkill);
          } catch (_) {}
          return -1;
        },
      );
    } catch (_) {
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {}
    }
  }

  Future<bool> _tryAdoptExisting(SandboxService service) async {
    final file = await SandboxPaths.servicePid(service.id);
    if (!file.existsSync()) return false;
    final pid = int.tryParse(file.readAsStringSync().trim());
    if (pid == null || pid <= 0 || !_isManagedProcess(pid)) {
      await _deletePidFile(service.id);
      return false;
    }
    if (!service.keepAlive) {
      try {
        Process.killPid(pid, ProcessSignal.sigkill);
      } catch (_) {}
      for (var i = 0; i < 4 && _pidAlive(pid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (_pidAlive(pid)) {
        throw StateError('旧进程 $pid 无法终止');
      }
      await _deletePidFile(service.id);
      return false;
    }
    final st = stateOf(service.id);
    if (service.port != null && service.port! > 0) {
      final claimed = await _claimPort(service.port!, service.id);
      if (!claimed) {
        throw StateError('收养服务失败：端口 ${service.port} 已被其他服务占用');
      }
    }
    st
      ..process = null
      ..pid = pid
      ..status = SandboxServiceStatus.running
      ..lastError = null;
    st.appendLog('[adopt] pid=$pid 复验存活，收养旧进程');
    _startHealthCheck(
      service,
      service.distroId ?? '',
      healthType: service.port != null && service.port! > 0
          ? SandboxHealthType.tcp
          : SandboxHealthType.process,
      healthPath: '/',
    );
    _notify();
    return true;
  }

  Future<void> _writePidFile(String serviceId, int pid) async {
    try {
      final file = await SandboxPaths.servicePid(serviceId);
      await file.writeAsString('$pid', flush: true);
    } catch (error) {
      debugPrint('[SandboxServiceManager] write pid failed: $error');
    }
  }

  Future<void> _deletePidFile(String serviceId) async {
    try {
      final file = await SandboxPaths.servicePid(serviceId);
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }

  bool _pidAlive(int pid) {
    if (!Platform.isAndroid && !Platform.isLinux) return false;
    return Directory('/proc/$pid').existsSync();
  }

  bool _isManagedProcess(int pid) {
    if (!_pidAlive(pid)) return false;
    try {
      final commandLine = File(
        '/proc/$pid/cmdline',
      ).readAsStringSync().replaceAll('\u0000', ' ');
      return commandLine.contains('libproot_exec.so') &&
          commandLine.contains('com.example.yuanying');
    } catch (_) {
      return false;
    }
  }

  Future<void> stopAll() async {
    final ids = _states.keys.toList();
    for (final id in ids) {
      await stop(id);
    }
  }

  Future<void> remove(String id) async {
    await stop(id);
    _states.remove(id);
    _configs.remove(id);
    _restartCounts.remove(id);
    _startLocks.remove(id);
    await _deletePidFile(id);
    _notify();
  }

  Future<void> autoStartAll(String distroId) async {
    final services = SandboxServiceStore.getAll();
    for (final svc in services) {
      if (!svc.autostart) continue;
      if (isRunning(svc.id)) continue;
      try {
        final healthType = (svc.port != null && svc.port! > 0)
            ? SandboxHealthType.tcp
            : SandboxHealthType.process;
        await start(
          svc,
          distroId: svc.distroId ?? distroId,
          healthType: healthType,
          healthPath: '/',
          maxRestart: 1,
        );
      } catch (e) {
        debugPrint('[SandboxServiceManager] autostart ${svc.id} failed: $e');
      }
    }
  }

  Future<void> shutdown({bool includeKeepAlive = true}) async {
    _isShuttingDown = true;
    final ids = _states.keys.toList();
    for (final id in ids) {
      if (!includeKeepAlive && _configs[id]?.keepAlive != false) {
        continue;
      }
      try {
        await stop(id);
      } catch (_) {}
    }
    await _portLock.synchronized(() => _portOwners.clear());
  }

  @override
  void onClose() {
    for (final t in _healthTimers.values) {
      t.cancel();
    }
    _healthTimers.clear();
    super.onClose();
  }
}
