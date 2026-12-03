// lib/modules/sandbox/services/sandbox_jobs.dart

import 'dart:async';
import 'dart:collection';
import 'dart:io';

/// 沙盒长任务状态。
class SandboxJob {
  SandboxJob({
    required this.id,
    required this.kind,
    required this.command,
  });

  final String id;
  final String kind;
  final String command;
  final DateTime createdAt = DateTime.now();

  DateTime? finishedAt;
  String status = 'running';
  int? exitCode;
  String? error;
  double? progress;
  String phase = '';
  Process? process;
  Future<void> Function()? _cancelHandler;

  final ListQueue<String> _output = ListQueue<String>();
  int _outputBytes = 0;

  bool get isRunning => status == 'running';

  void bindCancel(Future<void> Function() handler) {
    _cancelHandler = handler;
  }

  Future<bool> cancel() async {
    if (!isRunning) return false;
    final handler = _cancelHandler;
    try {
      if (handler != null) {
        await handler();
      } else {
        process?.kill(ProcessSignal.sigkill);
      }
    } catch (_) {
      process?.kill(ProcessSignal.sigkill);
    }
    status = 'canceled';
    finishedAt = DateTime.now();
    return true;
  }

  void appendOutput(String line) {
    _output.addLast(line);
    _outputBytes += line.length + 1;
    while (_outputBytes > SandboxJobs.maxOutputBytes && _output.isNotEmpty) {
      _outputBytes -= _output.removeFirst().length + 1;
    }
  }

  List<String> get output => List<String>.unmodifiable(_output);

  Map<String, dynamic> toJson({bool includeOutput = true}) => {
    'jobId': id,
    'kind': kind,
    'command': command,
    'status': status,
    'exitCode': exitCode,
    if (error != null) 'error': error,
    if (progress != null) 'progress': progress,
    if (phase.isNotEmpty) 'phase': phase,
    'createdAt': createdAt.toIso8601String(),
    if (finishedAt != null) 'finishedAt': finishedAt!.toIso8601String(),
    if (includeOutput) 'output': output,
    if (includeOutput)
      'outputTruncated': _outputBytes >= SandboxJobs.maxOutputBytes,
  };
}

/// 沙盒作业表。作业只保存在内存中，App 重启后清空。
abstract final class SandboxJobs {
  static const int maxJobs = 8;
  static const int maxOutputBytes = 256 * 1024;

  static final Map<String, SandboxJob> _jobs = <String, SandboxJob>{};
  static int _sequence = 0;

  static SandboxJob create(String kind, String command) {
    _sequence++;
    final job = SandboxJob(
      id: 'sbx-job-$_sequence',
      kind: kind,
      command: command,
    );
    _jobs[job.id] = job;
    _prune();
    return job;
  }

  static SandboxJob? get(String id) => _jobs[id];

  static List<SandboxJob> list() {
    final result = _jobs.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  static void finish(SandboxJob job, {required int exitCode}) {
    if (!job.isRunning) return;
    job
      ..status = 'done'
      ..exitCode = exitCode
      ..finishedAt = DateTime.now()
      ..progress = 1
      ..process = null;
  }

  static void fail(SandboxJob job, String error) {
    if (!job.isRunning) return;
    job
      ..status = 'failed'
      ..error = error
      ..finishedAt = DateTime.now()
      ..process = null;
  }

  static void updateProgress(
    SandboxJob job, {
    required String phase,
    double? progress,
  }) {
    if (!job.isRunning) return;
    job
      ..phase = phase
      ..progress = progress;
  }

  static Future<bool> cancel(SandboxJob job) => job.cancel();

  static void clear() {
    _jobs.clear();
    _sequence = 0;
  }

  static void _prune() {
    final overflow = _jobs.length - maxJobs;
    if (overflow <= 0) return;
    final completed = _jobs.values.where((job) => !job.isRunning).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final job in completed.take(overflow)) {
      _jobs.remove(job.id);
    }
  }
}
