import 'dart:convert';

import 'package:encrypt/encrypt.dart' as enc;

class HikerPrivateJsCodec {
  HikerPrivateJsCodec._();

  static final enc.Encrypter _coder = enc.Encrypter(
    enc.AES(
      enc.Key.fromUtf8('hk6666666109'.padRight(32, '0')),
      mode: enc.AESMode.ecb,
    ),
  );

  static String? encrypt(String value) {
    if (value.isEmpty) return '';
    try {
      return base64Encode(_coder.encryptBytes(utf8.encode(value)).bytes);
    } catch (_) {
      return null;
    }
  }

  static String? decrypt(String value) {
    if (value.isEmpty) return '';
    try {
      final encrypted = enc.Encrypted.fromBase64(value);
      return utf8.decode(_coder.decryptBytes(encrypted), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }
}
