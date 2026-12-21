import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/services/hiker_host_bridge.dart';

Uint8List _utf8Bytes(String value) => Uint8List.fromList(utf8.encode(value));

void main() {
  group('HikerHostCryptoTransform', () {
    test('AES-CBC PKCS7 与标准向量一致并可解密', () {
      final encrypted = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'AES/CBC/PKCS5Padding',
        operation: 'encrypt',
        input: _utf8Bytes('hello world'),
        key: Uint8List(16),
        iv: Uint8List(16),
        tagLength: 128,
      );

      expect(encrypted, 'dImt2pa7nDD7STLgdzFXGg==');
      expect(
        utf8.decode(
          base64Decode(
            HikerHostCryptoTransform.symmetricBase64(
              transformation: 'AES/CBC/PKCS7Padding',
              operation: 'decrypt',
              input: Uint8List.fromList(base64Decode(encrypted)),
              key: Uint8List(16),
              iv: Uint8List(16),
              tagLength: 128,
            ),
          ),
        ),
        'hello world',
      );
    });

    test('AES-ECB NoPadding 保持 NIST 标准向量', () {
      final encrypted = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'AES/ECB/NoPadding',
        operation: 'encrypt',
        input: Uint8List.fromList([
          0x00,
          0x11,
          0x22,
          0x33,
          0x44,
          0x55,
          0x66,
          0x77,
          0x88,
          0x99,
          0xaa,
          0xbb,
          0xcc,
          0xdd,
          0xee,
          0xff,
        ]),
        key: Uint8List.fromList(List<int>.generate(16, (index) => index)),
        iv: Uint8List(0),
        tagLength: 128,
      );

      expect(encrypted, 'acTg2Gp7BDDYzbeAcLTFWg==');
    });

    test('AES-CTR 支持非块对齐长度并保持标准计数器语义', () {
      final key = Uint8List.fromList([
        0x2b,
        0x7e,
        0x15,
        0x16,
        0x28,
        0xae,
        0xd2,
        0xa6,
        0xab,
        0xf7,
        0x15,
        0x88,
        0x09,
        0xcf,
        0x4f,
        0x3c,
      ]);
      final iv = Uint8List.fromList([
        0xf0,
        0xf1,
        0xf2,
        0xf3,
        0xf4,
        0xf5,
        0xf6,
        0xf7,
        0xf8,
        0xf9,
        0xfa,
        0xfb,
        0xfc,
        0xfd,
        0xfe,
        0xff,
      ]);
      final plain = Uint8List.fromList([
        0x6b,
        0xc1,
        0xbe,
        0xe2,
        0x2e,
        0x40,
        0x9f,
        0x96,
        0xe9,
        0x3d,
        0x7e,
        0x11,
        0x73,
        0x93,
        0x17,
        0x2a,
      ]);
      final encrypted = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'AES/CTR/NoPadding',
        operation: 'encrypt',
        input: plain,
        key: key,
        iv: iv,
        tagLength: 128,
      );
      expect(encrypted, 'h01hkbYg4yYb72hkmQ22zg==');

      final sample = Uint8List.fromList(
        List<int>.generate(19, (i) => i * 7),
      );
      final encryptedSample = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'AES/CTR/NoPadding',
        operation: 'encrypt',
        input: sample,
        key: key,
        iv: iv,
        tagLength: 128,
      );
      expect(
        base64Decode(
          HikerHostCryptoTransform.symmetricBase64(
            transformation: 'AES/CTR/NoPadding',
            operation: 'decrypt',
            input: Uint8List.fromList(base64Decode(encryptedSample)),
            key: key,
            iv: iv,
            tagLength: 128,
          ),
        ),
        sample,
      );
    });

    test('AES-GCM 与 DES 别名保持可逆', () {
      final gcmEncrypted = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'AES/GCM/NoPadding',
        operation: 'encrypt',
        input: _utf8Bytes('hiker gcm'),
        key: _utf8Bytes('0123456789abcdef'),
        iv: _utf8Bytes('0123456789ab'),
        tagLength: 128,
      );
      expect(
        utf8.decode(
          base64Decode(
            HikerHostCryptoTransform.symmetricBase64(
              transformation: 'AES/GCM/NoPadding',
              operation: 'decrypt',
              input: Uint8List.fromList(base64Decode(gcmEncrypted)),
              key: _utf8Bytes('0123456789abcdef'),
              iv: _utf8Bytes('0123456789ab'),
              tagLength: 128,
            ),
          ),
        ),
        'hiker gcm',
      );

      final desEncrypted = HikerHostCryptoTransform.symmetricBase64(
        transformation: 'DES/CBC/PKCS7Padding',
        operation: 'encrypt',
        input: _utf8Bytes('hiker'),
        key: _utf8Bytes('12345678'),
        iv: _utf8Bytes('12345678'),
        tagLength: 128,
      );
      expect(
        utf8.decode(
          base64Decode(
            HikerHostCryptoTransform.symmetricBase64(
              transformation: 'DES/CBC/PKCS7Padding',
              operation: 'decrypt',
              input: Uint8List.fromList(base64Decode(desEncrypted)),
              key: _utf8Bytes('12345678'),
              iv: _utf8Bytes('12345678'),
              tagLength: 128,
            ),
          ),
        ),
        'hiker',
      );
    });

    test('非法密钥和未对齐输入保持原有错误契约', () {
      expect(
        () => HikerHostCryptoTransform.symmetricBase64(
          transformation: 'AES/ECB/PKCS7Padding',
          operation: 'encrypt',
          input: _utf8Bytes('hiker'),
          key: Uint8List(3),
          iv: Uint8List(0),
          tagLength: 128,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'AES 密钥长度必须为 16、24 或 32 字节',
          ),
        ),
      );
      expect(
        () => HikerHostCryptoTransform.symmetricBase64(
          transformation: 'AES/ECB/NoPadding',
          operation: 'encrypt',
          input: _utf8Bytes('short'),
          key: Uint8List(16),
          iv: Uint8List(0),
          tagLength: 128,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'NoPadding 要求输入长度与加密块对齐',
          ),
        ),
      );
    });
  });
}
