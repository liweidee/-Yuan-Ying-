part of 'hiker_host_bridge.dart';

/// Hiker Java 兼容层的 P-256 密钥生成与 ECDH。
///
/// 规则通过 `KeyPairGenerator("EC")` 与 `KeyAgreement("ECDH")` 做握手。
/// 这里用 PointyCastle 实现相同语义，密钥只在当前宿主进程内流转。
abstract final class HikerHostElliptic {
  static String generateKeyJson() {
    final sourceRandom = Random.secure();
    final random = FortunaRandom()
      ..seed(
        pc.KeyParameter(
          Uint8List.fromList(
            List<int>.generate(32, (_) => sourceRandom.nextInt(256)),
          ),
        ),
      );
    final generator = ECKeyGenerator()
      ..init(
        pc.ParametersWithRandom(
          ECKeyGeneratorParameters(ECCurve_secp256r1()),
          random,
        ),
      );
    final pair = generator.generateKeyPair();
    final privateKey = pair.privateKey as ecc.ECPrivateKey;
    final publicKey = pair.publicKey as ecc.ECPublicKey;
    final point = publicKey.Q;
    if (point == null) {
      throw StateError('EC 密钥生成失败');
    }
    return jsonEncode({
      'privateHex': _hex(privateKey.d!),
      'publicX': _hex(point.x!.toBigInteger()!),
      'publicY': _hex(point.y!.toBigInteger()!),
    });
  }

  static String agreementSecretBase64({
    required String privateHex,
    required String publicXHex,
    required String publicYHex,
  }) {
    final domain = ECCurve_secp256r1();
    final privateKey = ecc.ECPrivateKey(
      BigInt.parse(privateHex, radix: 16),
      domain,
    );
    final point = domain.curve.createPoint(
      BigInt.parse(publicXHex, radix: 16),
      BigInt.parse(publicYHex, radix: 16),
      false,
    );
    final publicKey = ecc.ECPublicKey(point, domain);
    final agreement = ecc.ECDHBasicAgreement()..init(privateKey);
    final secret = agreement.calculateAgreement(publicKey);
    return base64Encode(_fixedBytes(secret, 32));
  }

  static String _hex(BigInt value) {
    return value.toRadixString(16).padLeft(64, '0');
  }

  static Uint8List _fixedBytes(BigInt value, int length) {
    final hex = value.toRadixString(16).padLeft(length * 2, '0');
    return Uint8List.fromList([
      for (var index = 0; index < hex.length; index += 2)
        int.parse(hex.substring(index, index + 2), radix: 16),
    ]);
  }
}
