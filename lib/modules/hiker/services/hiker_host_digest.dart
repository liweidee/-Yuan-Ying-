import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/digests/md2.dart';
import 'package:pointycastle/digests/sha1.dart';
import 'package:pointycastle/digests/sha224.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/digests/sha384.dart';
import 'package:pointycastle/digests/sha512.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';

/// Hiker Host Bridge 中无状态的摘要、HMAC 和 PBKDF2 能力。
///
/// 参数解包和 Hiker 方法派发仍由 `HikerHostBridge` 负责。
abstract final class HikerHostDigest {
  static String digestBase64({
    required String algorithm,
    required List<int> input,
  }) {
    final normalized = algorithm.toUpperCase();
    final digestBytes = switch (normalized) {
      'MD5' => md5.convert(input).bytes,
      'MD2' => MD2Digest().process(_bytes(input)),
      'SHA-1' || 'SHA1' => sha1.convert(input).bytes,
      'SHA-224' || 'SHA224' => sha224.convert(input).bytes,
      'SHA-256' || 'SHA256' => sha256.convert(input).bytes,
      'SHA-384' || 'SHA384' => sha384.convert(input).bytes,
      'SHA-512' || 'SHA512' => sha512.convert(input).bytes,
      _ => throw UnsupportedError('不支持的摘要算法：$normalized'),
    };
    return base64Encode(digestBytes);
  }

  static String hmacBase64({
    required String algorithm,
    required List<int> input,
    required List<int> key,
  }) {
    final normalized = algorithm.toUpperCase();
    final digest = switch (normalized) {
      'MD5' => Hmac(md5, key),
      'SHA-1' || 'SHA1' => Hmac(sha1, key),
      'SHA-224' || 'SHA224' => Hmac(sha224, key),
      'SHA-256' || 'SHA256' => Hmac(sha256, key),
      'SHA-384' || 'SHA384' => Hmac(sha384, key),
      'SHA-512' || 'SHA512' => Hmac(sha512, key),
      _ => throw UnsupportedError('不支持的 HMAC 算法：$normalized'),
    };
    return base64Encode(digest.convert(input).bytes);
  }

  static String pbkdf2Base64({
    required String algorithm,
    required List<int> password,
    required List<int> salt,
    required int iterations,
    required int keyLength,
  }) {
    final normalized = algorithm.toUpperCase();
    final safeIterations = iterations.clamp(1, 1000000).toInt();
    final safeKeyLength = keyLength.clamp(1, 1024).toInt();
    final derivator = PBKDF2KeyDerivator(
      HMac.withDigest(
        switch (normalized) {
          'SHA-1' || 'SHA1' => SHA1Digest(),
          'SHA-224' || 'SHA224' => SHA224Digest(),
          'SHA-256' || 'SHA256' => SHA256Digest(),
          'SHA-384' || 'SHA384' => SHA384Digest(),
          'SHA-512' || 'SHA512' => SHA512Digest(),
          _ => throw UnsupportedError('不支持的 PBKDF2 算法：$normalized'),
        },
      ),
    )..init(Pbkdf2Parameters(_bytes(salt), safeIterations, safeKeyLength));
    return base64Encode(derivator.process(_bytes(password)));
  }

  static String cacheKey(String value) =>
      md5.convert(utf8.encode(value)).toString();

  static Uint8List _bytes(List<int> value) =>
      value is Uint8List ? value : Uint8List.fromList(value);
}
