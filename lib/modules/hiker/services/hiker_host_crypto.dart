part of 'hiker_host_bridge.dart';

/// Hiker 对称加解密兼容实现，参数解包和 RSA 分支仍由 Facade 处理。
abstract final class HikerHostCryptoTransform {
  static String symmetricBase64({
    required String transformation,
    required String operation,
    required Uint8List input,
    required Uint8List key,
    required Uint8List iv,
    required int tagLength,
  }) {
    final normalizedTransformation = transformation.toUpperCase();
    final normalizedOperation = operation.toLowerCase();
    final parts = normalizedTransformation.split('/');
    final algorithm = parts[0];
    final mode = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : 'CBC';
    final padding = parts.length > 2 && parts[2].isNotEmpty
        ? parts[2]
        : 'PKCS7';
    if (normalizedOperation != 'encrypt' && normalizedOperation != 'decrypt') {
      throw UnsupportedError('不支持的加解密操作：$normalizedOperation');
    }
    final blockCipher = _blockCipher(algorithm);
    final normalizedKey = _normalizeCipherKey(algorithm, key);
    if (mode == 'GCM') {
      final cipher = GCMBlockCipher(blockCipher)
        ..init(
          normalizedOperation == 'encrypt',
          pc.AEADParameters(
            pc.KeyParameter(normalizedKey),
            tagLength,
            iv,
            Uint8List(0),
          ),
        );
      return base64Encode(cipher.process(input));
    }
    final blockMode = _blockMode(blockCipher, mode, iv);
    final params = mode == 'ECB'
        ? pc.KeyParameter(normalizedKey)
        : pc.ParametersWithIV(pc.KeyParameter(normalizedKey), iv);
    // CTR 是流模式，输入长度不要求按 AES 块大小对齐。
    if (mode == 'CTR') {
      final stream = CTRStreamCipher(blockCipher)
        ..init(
          normalizedOperation == 'encrypt',
          pc.ParametersWithIV(pc.KeyParameter(normalizedKey), iv),
        );
      final output = Uint8List(input.length);
      stream.processBytes(input, 0, input.length, output, 0);
      return base64Encode(output);
    }
    blockMode.init(normalizedOperation == 'encrypt', params);
    final payload = normalizedOperation == 'encrypt'
        ? _applyCipherPadding(input, blockMode.blockSize, padding)
        : input;
    if (payload.length % blockMode.blockSize != 0) {
      throw const FormatException('密文长度不是加密块大小的整数倍');
    }
    final output = Uint8List(payload.length);
    for (
      var offset = 0;
      offset < payload.length;
      offset += blockMode.blockSize
    ) {
      blockMode.processBlock(payload, offset, output, offset);
    }
    return base64Encode(
      normalizedOperation == 'encrypt'
          ? output
          : _removeCipherPadding(output, padding),
    );
  }

  static pc.BlockCipher _blockCipher(String algorithm) {
    return switch (algorithm) {
      'AES' => AESEngine(),
      // DesBase is wrapped by DESedeEngine. Repeating the DES key three
      // times gives the EDE(K, K, K) single-DES operation used by CryptoJS.
      'DES' ||
      '3DES' ||
      'TRIPLEDES' ||
      'TRIPLE-DES' ||
      'DESEDE' => DESedeEngine(),
      _ => throw UnsupportedError('不支持的加密算法：$algorithm'),
    };
  }

  static Uint8List _normalizeCipherKey(String algorithm, Uint8List source) {
    Uint8List padTo(int length) {
      return Uint8List(length)
        ..setRange(0, source.length.clamp(0, length), source);
    }

    if (algorithm == 'DES') {
      final key = padTo(8);
      return Uint8List.fromList([...key, ...key, ...key]);
    }
    if (algorithm == '3DES' ||
        algorithm == 'TRIPLEDES' ||
        algorithm == 'TRIPLE-DES' ||
        algorithm == 'DESEDE') {
      if (source.length == 16) {
        return Uint8List.fromList([...source, ...source.sublist(0, 8)]);
      }
      if (source.length == 8) {
        return Uint8List.fromList([...source, ...source, ...source]);
      }
      return padTo(24);
    }
    if (source.length != 16 && source.length != 24 && source.length != 32) {
      throw const FormatException('AES 密钥长度必须为 16、24 或 32 字节');
    }
    return source;
  }

  static pc.BlockCipher _blockMode(
    pc.BlockCipher cipher,
    String mode,
    Uint8List iv,
  ) {
    if (mode != 'ECB' && iv.isEmpty) {
      throw const FormatException('当前加密模式需要偏移量 iv');
    }
    if (mode != 'ECB' && iv.length != cipher.blockSize) {
      throw const FormatException('偏移量 iv 长度与加密块大小不一致');
    }
    return switch (mode) {
      'ECB' => cipher,
      'CBC' => CBCBlockCipher(cipher),
      'CFB' => CFBBlockCipher(cipher, cipher.blockSize),
      'OFB' => OFBBlockCipher(cipher, cipher.blockSize),
      'CTR' => CTRBlockCipher(cipher.blockSize, CTRStreamCipher(cipher)),
      _ => throw UnsupportedError('不支持的加密模式：$mode'),
    };
  }

  static Uint8List _applyCipherPadding(
    Uint8List input,
    int blockSize,
    String padding,
  ) {
    final normalized = padding.replaceAll('-', '').toUpperCase();
    if (normalized == 'NOPADDING') {
      if (input.length % blockSize != 0) {
        throw const FormatException('NoPadding 要求输入长度与加密块对齐');
      }
      return input;
    }
    if (normalized == 'ZEROPADDING') {
      final length = (input.length + blockSize - 1) ~/ blockSize * blockSize;
      return Uint8List(length)..setRange(0, input.length, input);
    }
    final padLength = blockSize - input.length % blockSize;
    final result = Uint8List(input.length + padLength)
      ..setRange(0, input.length, input);
    if (normalized == 'ANSIX923') {
      result[result.length - 1] = padLength;
    } else if (normalized == 'ISO97971' || normalized == 'ISO78164') {
      result[input.length] = 0x80;
    } else {
      result.fillRange(input.length, result.length, padLength);
    }
    return result;
  }

  static Uint8List _removeCipherPadding(Uint8List input, String padding) {
    final normalized = padding.replaceAll('-', '').toUpperCase();
    if (normalized == 'NOPADDING' || input.isEmpty) return input;
    if (normalized == 'ZEROPADDING') {
      var end = input.length;
      while (end > 0 && input[end - 1] == 0) {
        end--;
      }
      return Uint8List.sublistView(input, 0, end);
    }
    if (normalized == 'ISO97971' || normalized == 'ISO78164') {
      var end = input.length;
      while (end > 0 && input[end - 1] == 0) {
        end--;
      }
      if (end == 0 || input[end - 1] != 0x80) {
        throw const FormatException('ISO97971 填充格式无效');
      }
      return Uint8List.sublistView(input, 0, end - 1);
    }
    final padLength = input.last;
    if (padLength <= 0 || padLength > input.length) {
      throw const FormatException('PKCS7/AnsiX923 填充格式无效');
    }
    if (normalized == 'ANSIX923') {
      for (var i = input.length - padLength; i < input.length - 1; i++) {
        if (input[i] != 0) throw const FormatException('AnsiX923 填充格式无效');
      }
    } else {
      for (var i = input.length - padLength; i < input.length; i++) {
        if (input[i] != padLength) {
          throw const FormatException('PKCS7 填充格式无效');
        }
      }
    }
    return Uint8List.sublistView(input, 0, input.length - padLength);
  }
}

class _RsaPrivateKey {
  const _RsaPrivateKey({
    required this.modulus,
    required this.exponent,
    required this.privateExponent,
  });

  final BigInt modulus;
  final BigInt exponent;
  final BigInt privateExponent;
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  var offset = 0;

  ({int tag, Uint8List value}) readToken() {
    if (offset >= bytes.length) throw const FormatException('DER 数据已结束');
    final tag = bytes[offset++];
    final length = _readLength();
    if (length < 0 || offset + length > bytes.length) {
      throw const FormatException('DER 长度越界');
    }
    final value = Uint8List.fromList(
      bytes.sublist(offset, offset + length),
    );
    offset += length;
    return (tag: tag, value: value);
  }

  int _readLength() {
    if (offset >= bytes.length) throw const FormatException('DER 缺少长度');
    final first = bytes[offset++];
    if ((first & 0x80) == 0) return first;
    final count = first & 0x7F;
    if (count == 0 || count > 4) {
      throw const FormatException('DER 长度格式无效');
    }
    var length = 0;
    for (var index = 0; index < count; index++) {
      if (offset >= bytes.length) {
        throw const FormatException('DER 长度不完整');
      }
      length = (length << 8) | bytes[offset++];
    }
    return length;
  }
}
