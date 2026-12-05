import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/sandbox/services/rootfs_manager.dart';

void main() {
  test('rootfs catalog pins unique sha256 hashes', () {
    final hashes = <String>{};
    for (final distro in kDistros) {
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(distro.sha256), isTrue);
      expect(hashes.add(distro.sha256), isTrue);
      expect(distro.mirrors, isNotEmpty);
    }
  });

  test('supported rootfs ids remain stable', () {
    expect(kDistros.map((item) => item.id).toSet(), {'alpine', 'ubuntu'});
  });
}
