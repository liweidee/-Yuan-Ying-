import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_digest.dart';

void main() {
  group('HikerHostDigest', () {
    test('摘要保持海阔 883 的 Base64 和算法别名契约', () {
      expect(
        HikerHostDigest.digestBase64(
          algorithm: 'MD5',
          input: utf8.encode('abc'),
        ),
        'kAFQmDzST7DWlj99KOF/cg==',
      );
      expect(
        HikerHostDigest.digestBase64(
          algorithm: 'sha256',
          input: utf8.encode('abc'),
        ),
        'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=',
      );
      expect(
        HikerHostDigest.digestBase64(
          algorithm: 'SHA1',
          input: const [],
        ),
        '2jmj7l5rSw0yVb/vlWAYkK/YBwk=',
      );
    });

    test('HMAC-SHA256 使用标准向量输出 Base64', () {
      expect(
        HikerHostDigest.hmacBase64(
          algorithm: 'SHA-256',
          input: utf8.encode('The quick brown fox jumps over the lazy dog'),
          key: utf8.encode('key'),
        ),
        '97yD9DBThCSxMpjmqm+xQ+9NWaFJRhdZl0edvC0aPNg=',
      );
    });

    test('PBKDF2-SHA1 使用标准向量并限制迭代次数和密钥长度', () {
      expect(
        HikerHostDigest.pbkdf2Base64(
          algorithm: 'SHA1',
          password: utf8.encode('password'),
          salt: utf8.encode('salt'),
          iterations: 1,
          keyLength: 20,
        ),
        'DGDID5YfDnHzqbUkr2ASBi/gN6Y=',
      );
      expect(
        HikerHostDigest.pbkdf2Base64(
          algorithm: 'SHA1',
          password: utf8.encode('password'),
          salt: utf8.encode('salt'),
          iterations: 0,
          keyLength: 0,
        ),
        isNotEmpty,
      );
    });

    test('缓存键保持稳定 MD5，未知算法仍明确失败', () {
      expect(
        HikerHostDigest.cacheKey('abc'),
        '900150983cd24fb0d6963f7d28e17f72',
      );
      expect(
        () => HikerHostDigest.digestBase64(
          algorithm: 'UNKNOWN',
          input: const [],
        ),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            '不支持的摘要算法：UNKNOWN',
          ),
        ),
      );
    });
  });
}
