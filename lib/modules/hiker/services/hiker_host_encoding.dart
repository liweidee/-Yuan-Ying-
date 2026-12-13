part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的无状态字符串与兼容 URL 转换。
abstract final class HikerHostStringCodec {
  static String decode({required String raw, required String charset}) {
    if (raw.isEmpty) return '';
    final normalizedCharset = charset.trim().toLowerCase();
    var encoded = raw.replaceAll(RegExp(r'%(?![0-9a-fA-F]{2})'), '%25');
    encoded = encoded.replaceAll('+', '%2B');
    try {
      final bytes = _decodePercentBytes(encoded);
      if (normalizedCharset == 'gbk' ||
          normalizedCharset == 'gb2312' ||
          normalizedCharset == 'gb18030') {
        return const GbkCodec(allowInvalid: true).decode(bytes);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } on FormatException {
      return raw;
    }
  }

  static String encode({required String raw, required String charset}) {
    if (raw.isEmpty) return '';
    final normalizedCharset = charset.trim().toLowerCase();
    if (normalizedCharset.isEmpty ||
        normalizedCharset == 'utf-8' ||
        normalizedCharset == 'utf8' ||
        normalizedCharset == '*') {
      return raw;
    }
    final List<int> bytes;
    try {
      bytes =
          normalizedCharset == 'gbk' ||
              normalizedCharset == 'gb2312' ||
              normalizedCharset == 'gb18030'
          ? const GbkCodec(allowInvalid: true).encode(raw)
          : utf8.encode(raw);
    } on Object {
      return raw;
    }
    final buffer = StringBuffer();
    for (final byte in bytes) {
      if (byte >= 0x30 && byte <= 0x39 ||
          byte >= 0x41 && byte <= 0x5A ||
          byte >= 0x61 && byte <= 0x7A ||
          byte == 0x2D ||
          byte == 0x2E ||
          byte == 0x5F ||
          byte == 0x2A) {
        buffer.writeCharCode(byte);
      } else if (byte == 0x20) {
        buffer.write('+');
      } else {
        buffer
          ..write('%')
          ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return buffer.toString();
  }

  static String migrateLegacyUrl(String value) {
    const drRoot = 'https://dr.playdreamer.cn/';
    const prefixes = <String>[
      'https://hjdhnx.coding.net/p/hiker/d/dr/git/raw/master/',
      'http://hjdhnx.coding.net/p/hiker/d/dr/git/raw/master/',
      'https://gitcode.net/qq_32394351/dr/-/raw/master/',
      'http://gitcode.net/qq_32394351/dr/-/raw/master/',
    ];
    for (final prefix in prefixes) {
      if (value.startsWith(prefix)) {
        return '$drRoot${value.substring(prefix.length)}';
      }
    }
    return value;
  }

  static String decodeHomeTitle(String value) {
    try {
      return Uri.decodeComponent(value);
    } on Object {
      return value;
    }
  }

  static List<int> _decodePercentBytes(String value) {
    final bytes = <int>[];
    for (var index = 0; index < value.length; index++) {
      final code = value.codeUnitAt(index);
      if (code == 0x25 && index + 2 < value.length) {
        final parsed = int.tryParse(
          value.substring(index + 1, index + 3),
          radix: 16,
        );
        if (parsed != null) {
          bytes.add(parsed);
          index += 2;
          continue;
        }
      }
      bytes.add(code & 0xFF);
    }
    return bytes;
  }
}
