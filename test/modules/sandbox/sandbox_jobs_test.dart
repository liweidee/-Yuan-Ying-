import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_jobs.dart';

void main() {
  setUp(SandboxJobs.clear);
  tearDown(SandboxJobs.clear);

  test('tracks status, output and cancellation', () async {
    var canceled = false;
    final job = SandboxJobs.create('exec', 'echo ok');
    job
      ..appendOutput('line 1')
      ..bindCancel(() async {
        canceled = true;
      });
    expect(job.isRunning, isTrue);
    expect(await SandboxJobs.cancel(job), isTrue);
    expect(canceled, isTrue);
    expect(job.status, 'canceled');
  });

  test('finish is ignored after cancellation', () async {
    final job = SandboxJobs.create('exec', 'sleep 60');
    await SandboxJobs.cancel(job);
    SandboxJobs.finish(job, exitCode: 0);
    expect(job.status, 'canceled');
  });

  test('completed jobs are pruned by limit', () {
    for (var i = 0; i < SandboxJobs.maxJobs + 2; i++) {
      final job = SandboxJobs.create('exec', 'cmd $i');
      SandboxJobs.finish(job, exitCode: 0);
    }
    expect(SandboxJobs.list().length, lessThanOrEqualTo(SandboxJobs.maxJobs));
  });
}
