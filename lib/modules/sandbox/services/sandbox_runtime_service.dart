// lib/modules/sandbox/services/sandbox_runtime_service.dart

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:yuanying/modules/plugin_center/services/install_manager.dart';
import 'package:yuanying/modules/sandbox/services/rootfs_manager.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_command_runner.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_jobs.dart';

/// AI、自动化与 UI 共用的沙盒运行时门面。
///
/// 对外只暴露稳定能力，不泄漏 PRoot 参数、rootfs 目录和 Hive 细节。
abstract final class SandboxRuntimeService {
  static Future<Map<String, dynamic>> status() async {
    if (!Platform.isAndroid) {
      return <String, dynamic>{
        'supported': false,
        'reason': 'Linux 沙盒仅支持 Android',
      };
    }
    final plugin = InstallManager.instance.findInstalled('proot');
    final installed = <String>[];
    for (final distro in kDistros) {
      if (!await RootfsManager.instance.isInstalled(distro.id)) continue;
      final meta = await RootfsManager.instance.readMarker(distro.id);
      installed.add(distro.id);
      if (meta != null) {
        debugPrint('[SandboxRuntimeService] $distro: $meta');
      }
    }
    final current = await RootfsManager.instance.currentInstalledDistro();
    return <String, dynamic>{
      'supported': true,
      'prootReady': plugin?.enabled == true,
      'installed': installed.isNotEmpty,
      'installedDistros': installed,
      'currentDistro': current,
      'jobs': <Map<String, dynamic>>[
        for (final job in SandboxJobs.list())
          <String, dynamic>{
            'jobId': job.id,
            'kind': job.kind,
            'status': job.status,
            'command': job.command,
            'phase': job.phase,
            'progress': job.progress,
          },
      ],
    };
  }

  static Future<SandboxJob> execute({
    required String distroId,
    required String command,
    String cwd = '/root',
    Duration timeout = const Duration(seconds: 60),
    void Function(SandboxJob job)? onJobCreated,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Linux 沙盒仅支持 Android');
    }
    if (!await RootfsManager.instance.isInstalled(distroId)) {
      throw StateError('沙盒环境未安装：$distroId');
    }
    final job = SandboxJobs.create('exec', command);
    onJobCreated?.call(job);
    job
      ..phase = '执行中'
      ..bindCancel(() async {
        job.process?.kill(ProcessSignal.sigkill);
      });
    try {
      final result = await SandboxCommandRunner.run(
        distroId: distroId,
        command: command,
        cwd: cwd,
        timeout: timeout,
        onStarted: (process) {
          job.process = process;
          if (!job.isRunning) {
            process.kill(ProcessSignal.sigkill);
          }
        },
        onOutput: (line, isStderr) {
          job.appendOutput('${isStderr ? '[err] ' : ''}$line');
        },
      );
      job.exitCode = result.exitCode;
      if (result.timedOut) {
        SandboxJobs.fail(job, '执行超时（${timeout.inSeconds} 秒）');
      } else {
        SandboxJobs.finish(job, exitCode: result.exitCode);
      }
      job.phase = result.outputTruncated ? '完成（输出已截断）' : '完成';
    } catch (error) {
      SandboxJobs.fail(job, error.toString());
    }
    return job;
  }

  static Future<SandboxJob> submitInstall({
    required String distroId,
    String? mirror,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Linux 沙盒仅支持 Android');
    }
    final distro = kDistros.firstWhere(
      (item) => item.id == distroId,
      orElse: () => throw ArgumentError('未知发行版：$distroId'),
    );
    final mirrorLabel = _resolveMirrorLabel(mirror);
    final job = SandboxJobs.create('install', distroId);
    final cancelToken = CancelToken();
    job
      ..phase = '准备安装'
      ..bindCancel(() async {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('用户取消安装');
        }
      });

    unawaited(() async {
      try {
        await RootfsManager.instance.install(
          distro,
          mirrorLabel: mirrorLabel,
          cancelToken: cancelToken,
          onProgress: (progress) {
            SandboxJobs.updateProgress(
              job,
              phase: progress.stageLabel,
              progress: progress.total > 0 ? progress.percent : null,
            );
            if (progress.detail != null && progress.detail!.isNotEmpty) {
              job.appendOutput(progress.detail!);
            }
          },
        );
        SandboxJobs.finish(job, exitCode: 0);
        job.phase = '安装完成';
      } on RootfsCancelledException {
        job
          ..status = 'canceled'
          ..finishedAt = DateTime.now()
          ..phase = '已取消';
      } catch (error) {
        SandboxJobs.fail(job, error.toString());
      }
    }());
    return job;
  }

  static String? _resolveMirrorLabel(String? mirror) {
    final value = (mirror ?? 'auto').trim().toLowerCase();
    return switch (value) {
      '' || 'auto' => null,
      'huawei' || '华为云' => '华为云',
      'tuna' || '清华' => '清华',
      'official' || '官方' => '官方',
      _ => throw ArgumentError('不支持的 rootfs 镜像：$mirror'),
    };
  }
}
