// lib/modules/sandbox/services/sandbox_command_runner.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:yuanying/modules/sandbox/services/proot_launcher.dart';

class SandboxCommandResult {
  const SandboxCommandResult({
    required this.exitCode,
    required this.output,
    required this.timedOut,
    required this.outputTruncated,
  });

  final int exitCode;
  final String output;
  final bool timedOut;
  final bool outputTruncated;
}

/// 一次性沙盒命令执行器。
///
/// 与交互终端不同，这里用于 AI/自动化调用：命令执行结束即返回，
/// 超时先 SIGTERM 触发 PRoot 的 --kill-on-exit，再以 SIGKILL 兜底。
abstract final class SandboxCommandRunner {
  static const int maxOutputBytes = 64 * 1024;

  static Future<SandboxCommandResult> run({
    required String distroId,
    required String command,
    String cwd = '/root',
    Duration timeout = const Duration(seconds: 60),
    void Function(String line, bool isStderr)? onOutput,
    void Function(Process process)? onStarted,
  }) async {
    final env = await ProotLauncher.resolve(distroId);
    if (env == null) {
      throw StateError('PRoot 插件未安装或环境未就绪');
    }

    final process = await Process.start(
      env.prootExec,
      ProotLauncher.buildArgs(
        env,
        <String>['/bin/sh', '-c', command],
        workDir: cwd,
      ),
      environment: ProotLauncher.buildEnv(env),
      includeParentEnvironment: false,
    );
    onStarted?.call(process);

    final output = StringBuffer();
    var outputChars = 0;
    var truncated = false;
    var timedOut = false;
    Timer? forceKill;
    Timer? timeoutTimer;

    void emit(String line, bool isStderr) {
      final text = '${isStderr ? '[err] ' : ''}$line';
      onOutput?.call(line, isStderr);
      if (outputChars >= maxOutputBytes) {
        truncated = true;
        return;
      }
      final remaining = maxOutputBytes - outputChars;
      final part = text.length <= remaining
          ? text
          : text.substring(0, remaining);
      if (part.length < text.length) truncated = true;
      output.writeln(part);
      outputChars += part.length + 1;
    }

    const decoder = Utf8Decoder(allowMalformed: true);
    final stdoutDone = process.stdout
        .transform(decoder)
        .transform(const LineSplitter())
        .listen((line) => emit(line, false))
        .asFuture<void>();
    final stderrDone = process.stderr
        .transform(decoder)
        .transform(const LineSplitter())
        .listen((line) => emit(line, true))
        .asFuture<void>();

    if (timeout > Duration.zero) {
      timeoutTimer = Timer(timeout, () {
        timedOut = true;
        process.kill(ProcessSignal.sigterm);
        forceKill = Timer(const Duration(seconds: 2), () {
          process.kill(ProcessSignal.sigkill);
        });
      });
    }

    try {
      await process.stdin.close();
    } catch (_) {}

    final exitCode = await process.exitCode;
    timeoutTimer?.cancel();
    forceKill?.cancel();
    for (final done in <Future<void>>[stdoutDone, stderrDone]) {
      try {
        await done.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }

    return SandboxCommandResult(
      exitCode: exitCode,
      output: output.toString(),
      timedOut: timedOut,
      outputTruncated: truncated,
    );
  }
}
