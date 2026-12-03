// lib/modules/sandbox/services/sandbox_runtime_installer.dart

import 'dart:async';
import 'dart:io';

import 'package:yuanying/modules/sandbox/services/rootfs_manager.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_command_runner.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_jobs.dart';

/// 沙盒常用语言运行时安装与探测。
abstract final class SandboxRuntimeInstaller {
  static Future<Map<String, String?>> probe(String distroId) async {
    if (!await RootfsManager.instance.isInstalled(distroId)) {
      throw StateError('沙盒环境未安装：$distroId');
    }
    final lines = <String>[];
    final result = await SandboxCommandRunner.run(
      distroId: distroId,
      command: r'''
echo "PY:$(python3 --version 2>/dev/null)"
echo "NODE:$(node --version 2>/dev/null)"
echo "PHP:$(php --version 2>/dev/null | head -1)"
''',
      timeout: const Duration(seconds: 20),
      onOutput: (line, isStderr) {
        if (!isStderr) lines.add(line);
      },
    );
    if (result.timedOut) {
      throw StateError('运行时版本探测超时');
    }
    return _parseVersions(lines);
  }

  static SandboxJob submitInstall(String distroId) {
    final job = SandboxJobs.create('runtime-install', distroId);
    job
      ..phase = '安装 Python / Node.js / PHP'
      ..bindCancel(() async {
        job.process?.kill(ProcessSignal.sigkill);
      });
    unawaited(() async {
      try {
        final command = distroId == 'ubuntu'
            ? 'export DEBIAN_FRONTEND=noninteractive; '
                  'apt-get update -qq && apt-get install -y -qq '
                  '--no-install-recommends python3 python3-pip nodejs npm php-cli'
            : 'apk update && apk add --no-cache python3 py3-pip nodejs npm php83 '
                  '&& ln -sf /usr/bin/php83 /usr/bin/php';
        final result = await SandboxCommandRunner.run(
          distroId: distroId,
          command: command,
          timeout: const Duration(minutes: 30),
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
          SandboxJobs.fail(job, '运行时安装超时');
        } else if (result.exitCode == 0) {
          SandboxJobs.finish(job, exitCode: 0);
          job.phase = '运行环境安装完成';
        } else {
          SandboxJobs.fail(job, '安装失败（exit ${result.exitCode}）');
        }
      } catch (error) {
        SandboxJobs.fail(job, error.toString());
      }
    }());
    return job;
  }

  static Map<String, String?> _parseVersions(List<String> lines) {
    final versions = <String, String?>{
      'python': null,
      'node': null,
      'php': null,
    };
    final versionPattern = RegExp(r'(\d+)\.(\d+)');
    for (final raw in lines) {
      final line = raw.trim();
      final String key;
      if (line.startsWith('PY:')) {
        key = 'python';
      } else if (line.startsWith('NODE:')) {
        key = 'node';
      } else if (line.startsWith('PHP:')) {
        key = 'php';
      } else {
        continue;
      }
      final match = versionPattern.firstMatch(line);
      if (match != null) {
        versions[key] = '${match.group(1)}.${match.group(2)}';
      }
    }
    return versions;
  }
}
