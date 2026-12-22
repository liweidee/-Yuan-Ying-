(function() {
  function utf8Bytes(value) {
    var encoded = unescape(encodeURIComponent(String(value == null ? '' : value)));
    var bytes = [];
    for (var index = 0; index < encoded.length; index++) {
      bytes.push(encoded.charCodeAt(index) & 0xff);
    }
    return bytes;
  }

  function utf8String(bytes) {
    var binary = '';
    for (var index = 0; index < bytes.length; index++) {
      binary += String.fromCharCode(bytes[index] & 0xff);
    }
    try {
      return decodeURIComponent(escape(binary));
    } catch (_) {
      return '';
    }
  }

  function latin1String(bytes) {
    return bytes.map(function(value) {
      return String.fromCharCode(Number(value) & 0xff);
    }).join('');
  }

  function hexString(bytes) {
    return bytes.map(function(value) {
      var text = (Number(value) & 0xff).toString(16);
      return text.length < 2 ? '0' + text : text;
    }).join('');
  }

  function bytesFromHex(value) {
    var text = String(value == null ? '' : value).replace(/\s+/g, '');
    var output = [];
    for (var index = 0; index + 1 < text.length; index += 2) {
      output.push(parseInt(text.substring(index, index + 2), 16));
    }
    return output;
  }

  function bytesFromBase64(value) {
    var text = String(value == null ? '' : value).replace(/\s+/g, '');
    var binary = atob(text);
    var output = [];
    for (var index = 0; index < binary.length; index++) {
      output.push(binary.charCodeAt(index) & 0xff);
    }
    return output;
  }

  function base64String(bytes) {
    var binary = '';
    for (var index = 0; index < bytes.length; index++) {
      binary += String.fromCharCode(bytes[index] & 0xff);
    }
    return btoa(binary);
  }

  function copyBytes(value) {
    if (value == null) return [];
    if (Array.isArray(value)) {
      return value.map(function(item) {
        return Number(item) & 0xff;
      });
    }
    if (ArrayBuffer.isView && ArrayBuffer.isView(value)) {
      var typed = [];
      for (var index = 0; index < value.length; index++) {
        typed.push(Number(value[index]) & 0xff);
      }
      return typed;
    }
    if (typeof value === 'object' && typeof value.length === 'number') {
      var arrayLike = [];
      for (var offset = 0; offset < value.length; offset++) {
        arrayLike.push(Number(value[offset]) & 0xff);
      }
      return arrayLike;
    }
    return [];
  }

  function signedBytes(value) {
    return copyBytes(value).map(function(item) {
      return item > 127 ? item - 256 : item;
    });
  }

  function WordArray(value) {
    value = value || {};
    if (value.__bytes != null) {
      this.__bytes = copyBytes(value.__bytes);
    } else if (value.__hex != null) {
      this.__bytes = bytesFromHex(value.__hex);
    } else if (value.__text != null) {
      this.__bytes = utf8Bytes(value.__text);
    } else if (Array.isArray(value)) {
      this.__bytes = copyBytes(value);
    } else {
      this.__bytes = [];
    }
  }

  WordArray.create = function(value) {
    return new WordArray(value == null ? {} : value);
  };

  WordArray.random = function(length) {
    var bytes = [];
    for (var index = 0; index < Number(length || 0); index++) {
      bytes.push(Math.floor(Math.random() * 256));
    }
    return new WordArray({__bytes: bytes});
  };

  WordArray.prototype.clone = function() {
    return new WordArray({__bytes: this.__bytes});
  };

  WordArray.prototype.toString = function(encoder) {
    if (encoder === CryptoJS.enc.Hex) return hexString(this.__bytes);
    if (encoder === CryptoJS.enc.Base64) return base64String(this.__bytes);
    if (encoder === CryptoJS.enc.Latin1) return latin1String(this.__bytes);
    if (encoder === CryptoJS.enc.Utf8) return utf8String(this.__bytes);
    return hexString(this.__bytes);
  };

  function wordBytes(value) {
    if (value instanceof WordArray) return copyBytes(value.__bytes);
    if (value && Array.isArray(value.__bytes)) return copyBytes(value.__bytes);
    return utf8Bytes(value == null ? '' : value);
  }

  function digest(algorithm, message) {
    var encoded = __hikerCallHost('digest', [
      algorithm,
      base64String(wordBytes(message))
    ]);
    return new WordArray({__bytes: bytesFromBase64(String(encoded || ''))});
  }

  function hmac(algorithm, message, key) {
    var encoded = __hikerCallHost('hmac', [
      algorithm,
      base64String(wordBytes(message)),
      base64String(wordBytes(key))
    ]);
    return new WordArray({__bytes: bytesFromBase64(String(encoded || ''))});
  }

  function pbkdf2(message, salt, options) {
    options = options || {};
    var keySize = Number(options.keySize || 4) * 4;
    var iterations = Number(options.iterations || 1);
    var algorithm = options.hasher && options.hasher.__algorithm
      ? String(options.hasher.__algorithm)
      : 'SHA-1';
    var encoded = __hikerCallHost('pbkdf2', [
      algorithm,
      base64String(wordBytes(message)),
      base64String(wordBytes(salt)),
      iterations,
      keySize
    ]);
    return new WordArray({__bytes: bytesFromBase64(String(encoded || ''))});
  }

  function cipher(algorithm, operation, message, key, options) {
    options = options || {};
    var mode = String(options.mode || CryptoJS.mode.CBC);
    var padding = String(options.padding || CryptoJS.pad.Pkcs7);
    var transformation = algorithm + '/' + mode + '/' + padding;
    var input;
    if (operation === 'encrypt') {
      input = base64String(wordBytes(message));
    } else {
      var text = String(message == null ? '' : message);
      try {
        bytesFromBase64(text);
        input = text;
      } catch (_) {
        input = base64String(utf8Bytes(text));
      }
    }
    var output = __hikerCallHost('cryptoTransform', [
      transformation,
      operation,
      input,
      base64String(wordBytes(key)),
      options.iv ? base64String(wordBytes(options.iv)) : ''
    ]);
    var bytes = bytesFromBase64(String(output || ''));
    if (operation === 'encrypt') {
      return {
        ciphertext: new WordArray({__bytes: bytes}),
        toString: function(encoder) {
          if (encoder === CryptoJS.enc.Hex) return hexString(bytes);
          if (encoder === CryptoJS.enc.Latin1) return latin1String(bytes);
          return base64String(bytes);
        }
      };
    }
    return new WordArray({__bytes: bytes});
  }

  function hash(algorithm) {
    var fn = function(value) {
      return digest(algorithm, value);
    };
    fn.__algorithm = algorithm;
    return fn;
  }

  function hmacHash(algorithm) {
    var fn = function(value, key) {
      return hmac(algorithm, value, key);
    };
    fn.__algorithm = algorithm;
    return fn;
  }

  var CryptoJS = {
    __yuanYingCompat: true,
    lib: {
      WordArray: WordArray
    },
    enc: {
      Hex: {
        parse: function(value) {
          return new WordArray({__bytes: bytesFromHex(value)});
        },
        stringify: function(value) {
          return hexString(wordBytes(value));
        }
      },
      Utf8: {
        parse: function(value) {
          return new WordArray({__bytes: utf8Bytes(value)});
        },
        stringify: function(value) {
          return utf8String(wordBytes(value));
        }
      },
      Latin1: {
        parse: function(value) {
          var text = String(value == null ? '' : value);
          var bytes = [];
          for (var index = 0; index < text.length; index++) {
            bytes.push(text.charCodeAt(index) & 0xff);
          }
          return new WordArray({__bytes: bytes});
        },
        stringify: function(value) {
          return latin1String(wordBytes(value));
        }
      },
      Base64: {
        parse: function(value) {
          return new WordArray({
            __bytes: bytesFromBase64(String(value == null ? '' : value))
          });
        },
        stringify: function(value) {
          return base64String(wordBytes(value));
        }
      }
    },
    mode: {
      CBC: 'CBC',
      ECB: 'ECB',
      CFB: 'CFB',
      CTR: 'CTR',
      OFB: 'OFB'
    },
    pad: {
      Pkcs7: 'Pkcs7',
      ZeroPadding: 'ZeroPadding',
      NoPadding: 'NoPadding',
      Iso97971: 'Iso97971',
      AnsiX923: 'AnsiX923'
    },
    MD5: hash('MD5'),
    SHA1: hash('SHA-1'),
    SHA224: hash('SHA-224'),
    SHA256: hash('SHA-256'),
    SHA384: hash('SHA-384'),
    SHA512: hash('SHA-512'),
    HmacMD5: hmacHash('MD5'),
    HmacSHA1: hmacHash('SHA-1'),
    HmacSHA224: hmacHash('SHA-224'),
    HmacSHA256: hmacHash('SHA-256'),
    HmacSHA384: hmacHash('SHA-384'),
    HmacSHA512: hmacHash('SHA-512'),
    PBKDF2: pbkdf2,
    AES: {
      encrypt: function(value, key, options) {
        return cipher('AES', 'encrypt', value, key, options);
      },
      decrypt: function(value, key, options) {
        return cipher('AES', 'decrypt', value, key, options);
      }
    },
    DES: {
      encrypt: function(value, key, options) {
        return cipher('DES', 'encrypt', value, key, options);
      },
      decrypt: function(value, key, options) {
        return cipher('DES', 'decrypt', value, key, options);
      }
    },
    TripleDES: {
      encrypt: function(value, key, options) {
        return cipher('3DES', 'encrypt', value, key, options);
      },
      decrypt: function(value, key, options) {
        return cipher('3DES', 'decrypt', value, key, options);
      }
    }
  };

  CryptoJS.SHA1.__algorithm = 'SHA-1';
  CryptoJS.SHA256.__algorithm = 'SHA-256';
  globalThis.CryptoJS = CryptoJS;

  function charsetName(value) {
    if (value == null || value === '') return 'UTF-8';
    var name = String(value);
    if (value && value.name) name = String(value.name);
    return name.replace(/_/g, '-').replace(/\s+/g, '-').toUpperCase();
  }

  function utf16Bytes(value, littleEndian, includeBom) {
    var text = String(value == null ? '' : value);
    var output = [];
    if (includeBom) {
      if (littleEndian) output.push(0xff, 0xfe);
      else output.push(0xfe, 0xff);
    }
    for (var index = 0; index < text.length; index++) {
      var code = text.charCodeAt(index);
      var high = (code >>> 8) & 0xff;
      var low = code & 0xff;
      if (littleEndian) output.push(low, high);
      else output.push(high, low);
    }
    return output;
  }

  function stringFromUtf16(bytes, littleEndian) {
    var input = copyBytes(bytes);
    if (input.length >= 2 && input[0] === 0xff && input[1] === 0xfe) {
      littleEndian = true;
      input = input.slice(2);
    } else if (input.length >= 2 &&
               input[0] === 0xfe && input[1] === 0xff) {
      littleEndian = false;
      input = input.slice(2);
    }
    var output = '';
    for (var index = 0; index + 1 < input.length; index += 2) {
      var code = littleEndian
        ? input[index] | (input[index + 1] << 8)
        : (input[index] << 8) | input[index + 1];
      output += String.fromCharCode(code);
    }
    return output;
  }

  function JavaData(bytes) {
    this.bytes = signedBytes(bytes);
  }

  function javaDataValue(value) {
    return value instanceof JavaData
      ? value
      : new JavaData(value && value.bytes != null ? value.bytes : value);
  }

  Object.assign(JavaData, {
    parseStr: function(value, charset) {
      var name = charsetName(charset);
      if (name === 'UTF-16') return new JavaData(utf16Bytes(value, false, true));
      if (name === 'UTF-16LE') {
        return new JavaData(utf16Bytes(value, true, false));
      }
      if (name === 'UTF-16BE') {
        return new JavaData(utf16Bytes(value, false, false));
      }
      if (name === 'ISO-8859-1' || name === 'LATIN1') {
        var text = String(value == null ? '' : value);
        var latin1 = [];
        for (var index = 0; index < text.length; index++) {
          latin1.push(text.charCodeAt(index) & 0xff);
        }
        return new JavaData(latin1);
      }
      return new JavaData(utf8Bytes(value));
    },
    parseUTF8: function(value) {
      return JavaData.parseStr(value, 'UTF-8');
    },
    parseUTF16: function(value) {
      return JavaData.parseStr(value, 'UTF-16');
    },
    parseHex: function(value) {
      return new JavaData(bytesFromHex(value));
    },
    parseBase64: function(value) {
      return new JavaData(bytesFromBase64(value));
    },
    parseLatin1: function(value) {
      return JavaData.parseStr(value, 'ISO-8859-1');
    },
    parseUTF16LE: function(value) {
      return JavaData.parseStr(value, 'UTF-16LE');
    },
    parseInputStream: function(stream) {
      if (stream instanceof JavaData) return new JavaData(stream.bytes);
      return new JavaData(stream);
    }
  });

  Object.assign(JavaData.prototype, {
    toHex: function() {
      return hexString(copyBytes(this.bytes));
    },
    toBytes: function() {
      return this.bytes.slice();
    },
    toString: function(charset) {
      var name = charsetName(charset);
      if (name === 'UTF-16') return stringFromUtf16(this.bytes, false);
      if (name === 'UTF-16LE') return stringFromUtf16(this.bytes, true);
      if (name === 'UTF-16BE') return stringFromUtf16(this.bytes, false);
      if (name === 'ISO-8859-1' || name === 'LATIN1') {
        return latin1String(copyBytes(this.bytes));
      }
      return utf8String(copyBytes(this.bytes));
    },
    toLatin1: function() {
      return this.toString('ISO-8859-1');
    },
    toUTF16LE: function() {
      return this.toString('UTF-16LE');
    },
    toUTF16: function() {
      return this.toString('UTF-16');
    },
    toBase64: function() {
      return base64String(copyBytes(this.bytes));
    },
    toDigest: function() {
      return new JavaDigest(this);
    },
    toInputStream: function() {
      return new JavaData(this.bytes);
    },
    toUint8Array: function() {
      return new Uint8Array(copyBytes(this.bytes));
    },
    base64Decode: function() {
      this.bytes = signedBytes(bytesFromBase64(this.toString()));
      return this;
    },
    base64Encode: function() {
      this.bytes = signedBytes(utf8Bytes(
        base64String(copyBytes(this.bytes))
      ));
      return this;
    },
    length: function() {
      return this.bytes.length;
    }
  });

  function JavaDigest(data) {
    this.data = javaDataValue(data);
  }

  JavaDigest.digest = function(data, algorithm) {
    var value = javaDataValue(data);
    var encoded = __hikerCallHost('digest', [
      String(algorithm || 'MD5'),
      base64String(copyBytes(value.bytes))
    ]);
    return hexString(bytesFromBase64(String(encoded || '')));
  };

  Object.assign(JavaDigest.prototype, {
    md5: function() {
      return JavaDigest.digest(this.data, 'MD5');
    },
    sha256: function() {
      return JavaDigest.digest(this.data, 'SHA-256');
    },
    md2: function() {
      return JavaDigest.digest(this.data, 'MD2');
    },
    sha1: function() {
      return JavaDigest.digest(this.data, 'SHA-1');
    },
    sha512: function() {
      return JavaDigest.digest(this.data, 'SHA-512');
    },
    sha384: function() {
      return JavaDigest.digest(this.data, 'SHA-384');
    }
  });

  function validateCipherKey(key, mode, cipherType) {
    if (key == null) {
      throw new Error('Key must not be null or empty.');
    }
    if (mode && String(mode).toUpperCase().indexOf(cipherType.toUpperCase()) !== 0) {
      throw new Error('Invalid mode.');
    }
    var expected = cipherType === 'AES'
      ? [16, 24, 32]
      : cipherType === 'DESede'
      ? [24]
      : [8];
    if (expected.indexOf(key.length()) < 0) {
      throw new Error(
        'Invalid key length. Key length must be ' +
        expected.join(' or ') + ' bytes for ' + cipherType + '.'
      );
    }
  }

  function javaCipher(operation, cipherType, input, key, option) {
    option = option || {};
    var keyData = javaDataValue(key);
    validateCipherKey(keyData, option.mode, cipherType);
    var inputData = typeof input === 'string'
      ? operation === 'encrypt'
        ? JavaData.parseUTF8(input)
        : JavaData.parseBase64(input)
      : javaDataValue(input);
    var transformation = String(
      option.mode || (cipherType + '/ECB/PKCS5Padding')
    );
    var encoded = __hikerCallHost('cryptoTransform', [
      transformation,
      operation,
      base64String(copyBytes(inputData.bytes)),
      base64String(copyBytes(keyData.bytes)),
      option.iv == null
        ? ''
        : base64String(copyBytes(javaDataValue(option.iv).bytes))
    ]);
    return new JavaData(bytesFromBase64(String(encoded || '')));
  }

  var JavaAES = {
    encrypt: function(data, key, option) {
      return javaCipher('encrypt', 'AES', data, key, option);
    },
    decrypt: function(data, key, option) {
      return javaCipher('decrypt', 'AES', data, key, option);
    }
  };

  var JavaDES = {
    encrypt: function(data, key, option) {
      return javaCipher('encrypt', 'DES', data, key, option);
    },
    decrypt: function(data, key, option) {
      return javaCipher('decrypt', 'DES', data, key, option);
    }
  };

  var JavaDESede = {
    encrypt: function(data, key, option) {
      return javaCipher('encrypt', 'DESede', data, key, option);
    },
    decrypt: function(data, key, option) {
      return javaCipher('decrypt', 'DESede', data, key, option);
    }
  };

  var HikerJavaCrypto = {
    Data: JavaData,
    Digest: JavaDigest,
    AES: JavaAES,
    DES: JavaDES,
    DESede: JavaDESede
  };
  // getCryptoJS() 的源码会被 eval 到规则/页面模块内，此时 module 指向调用方
  // 模块，不能覆盖它的 exports；只有作为 crypto-java.js 资产本身被 require
  // 时才导出 HikerJavaCrypto。
  var isCryptoAssetModule =
    typeof module !== 'undefined' &&
    module &&
    module.exports &&
    typeof module.id === 'string' &&
    module.id.split('?')[0] === 'hiker://assets/crypto-java.js';
  if (isCryptoAssetModule) {
    module.exports = HikerJavaCrypto;
    if (typeof $ !== 'undefined') $.exports = HikerJavaCrypto;
  }
})();
