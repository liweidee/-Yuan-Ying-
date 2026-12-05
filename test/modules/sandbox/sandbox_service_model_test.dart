import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_service.dart';

void main() {
  test('old service data keeps legacy keepAlive behavior', () {
    final service = SandboxService.fromJson(<String, dynamic>{
      'id': 'old',
      'name': 'old service',
      'command': 'node app.js',
      'port': 3000,
      'createdAtMs': 1,
      'autostart': true,
    });
    expect(service.keepAlive, isTrue);
    expect(service.distroId, isNull);
  });

  test('new fields round trip', () {
    const service = SandboxService(
      id: 'svc',
      name: 'node',
      distroId: 'alpine',
      command: 'node app.js',
      port: 3000,
      createdAtMs: 1,
      autostart: true,
      keepAlive: false,
    );
    final restored = SandboxService.fromJson(service.toJson());
    expect(restored.distroId, 'alpine');
    expect(restored.keepAlive, isFalse);
    expect(restored.autostart, isTrue);
  });
}
