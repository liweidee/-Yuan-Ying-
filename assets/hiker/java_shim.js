(function installHikerJavaShim(global) {
  if (global.__hikerJavaShimInstalled) return;
  global.__hikerJavaShimInstalled = true;

  function toBytes(value) {
    if (value == null) return [];
    if (typeof value === 'string') return utf8Encode(value);
    if (typeof value === 'number') return [Number(value) & 255];
    var output = [];
    for (var index = 0; index < value.length; index++) {
      output.push(Number(value[index]) & 255);
    }
    return output;
  }

  function signedBytes(value) {
    return toBytes(value).map(function (item) {
      return item > 127 ? item - 256 : item;
    });
  }

  function utf8Encode(value) {
    var text = String(value == null ? '' : value);
    var encoded = unescape(encodeURIComponent(text));
    var output = [];
    for (var index = 0; index < encoded.length; index++) {
      output.push(encoded.charCodeAt(index));
    }
    return output;
  }

  function utf8Decode(value) {
    var binary = '';
    var bytes = toBytes(value);
    for (var index = 0; index < bytes.length; index++) {
      binary += String.fromCharCode(bytes[index]);
    }
    try {
      return decodeURIComponent(escape(binary));
    } catch (_) {
      return binary;
    }
  }

  var base64Chars =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

  function base64Encode(value) {
    var bytes = toBytes(value);
    var output = '';
    var index = 0;
    while (index + 2 < bytes.length) {
      var number =
        (bytes[index] << 16) |
        (bytes[index + 1] << 8) |
        bytes[index + 2];
      output +=
        base64Chars.charAt((number >> 18) & 63) +
        base64Chars.charAt((number >> 12) & 63) +
        base64Chars.charAt((number >> 6) & 63) +
        base64Chars.charAt(number & 63);
      index += 3;
    }
    var remainder = bytes.length - index;
    if (remainder === 1) {
      var one = bytes[index] << 16;
      output +=
        base64Chars.charAt((one >> 18) & 63) +
        base64Chars.charAt((one >> 12) & 63) +
        '==';
    } else if (remainder === 2) {
      var two = (bytes[index] << 16) | (bytes[index + 1] << 8);
      output +=
        base64Chars.charAt((two >> 18) & 63) +
        base64Chars.charAt((two >> 12) & 63) +
        base64Chars.charAt((two >> 6) & 63) +
        '=';
    }
    return output;
  }

  var base64Lookup = new Array(128);
  for (var base64Index = 0; base64Index < 128; base64Index++) {
    base64Lookup[base64Index] = -1;
  }
  for (
    var base64MapIndex = 0;
    base64MapIndex < base64Chars.length;
    base64MapIndex++
  ) {
    base64Lookup[base64Chars.charCodeAt(base64MapIndex)] = base64MapIndex;
  }
  function base64Decode(value) {
    var text = String(value == null ? '' : value);
    // 视频响应可能达到十几 MB，先跑全量正则或逐字符 indexOf 容易 OOM/极慢。
    // 使用字符码查表线性解码，并直接输出 Java byte 语义的 -128..127。
    var output = [];
    var accumulator = 0;
    var bits = 0;
    for (var index = 0; index < text.length; index++) {
      var code = text.charCodeAt(index);
      if (code >= 128) continue;
      var mapped = base64Lookup[code];
      if (mapped < 0) continue;
      accumulator = (accumulator << 6) | mapped;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        var byte = (accumulator >> bits) & 255;
        output.push(byte > 127 ? byte - 256 : byte);
        accumulator &= (1 << bits) - 1;
      }
    }
    return output;
  }

  function javaBase64Decode(value, urlSafe) {
    var text = String(value == null ? '' : value);
    var alphabet = urlSafe
      ? /^[A-Za-z0-9_-]*={0,2}$/
      : /^[A-Za-z0-9+/]*={0,2}$/;
    if (!alphabet.test(text) || text.replace(/=+$/, '').length % 4 === 1) {
      throw new Error('Illegal base64 character');
    }
    var paddingIndex = text.indexOf('=');
    if (paddingIndex >= 0 && text.length % 4 !== 0) {
      throw new Error('Input byte array has wrong 4-byte ending unit');
    }
    var normalized = urlSafe
      ? text.replace(/-/g, '+').replace(/_/g, '/')
      : text;
    return base64Decode(normalized);
  }

  function javaBase64Encode(value, urlSafe) {
    var encoded = base64Encode(value);
    return urlSafe
      ? encoded.replace(/\+/g, '-').replace(/\//g, '_')
      : encoded;
  }

  function ByteArrayOutputStream() {
    this.parts = [];
    this.length = 0;
  }
  ByteArrayOutputStream.prototype.write = function (value, offset, length) {
    var bytes = toBytes(value);
    var start = Number(offset) || 0;
    var count = length == null ? bytes.length - start : Number(length);
    var part = bytes.slice(start, start + Math.max(0, count));
    this.parts.push(part);
    this.length += part.length;
  };
  ByteArrayOutputStream.prototype.size = function () {
    return this.length;
  };
  ByteArrayOutputStream.prototype.flush = function () {};
  ByteArrayOutputStream.prototype.close = function () {};
  ByteArrayOutputStream.prototype.toByteArray = function () {
    var output = new Array(this.length);
    var offset = 0;
    for (var index = 0; index < this.parts.length; index++) {
      var part = this.parts[index];
      for (var partIndex = 0; partIndex < part.length; partIndex++) {
        var byte = part[partIndex] & 255;
        output[offset++] = byte > 127 ? byte - 256 : byte;
      }
    }
    return output;
  };

  function InputStream(bytes) {
    this.bytes = toBytes(bytes);
    this.offset = 0;
  }
  InputStream.prototype.read = function (buffer) {
    if (this.offset >= this.bytes.length) return -1;
    var count = Math.min(buffer.length, this.bytes.length - this.offset);
    for (var index = 0; index < count; index++) {
      buffer[index] = signedBytes([this.bytes[this.offset + index]])[0];
    }
    this.offset += count;
    return count;
  };
  InputStream.prototype.close = function () {};

  function OutputStream() {
    this.parts = [];
    this.length = 0;
  }
  OutputStream.prototype.write = ByteArrayOutputStream.prototype.write;
  OutputStream.prototype.flush = function () {};
  OutputStream.prototype.close = function () {};
  OutputStream.prototype.toByteArray = function () {
    var output = new Array(this.length);
    var offset = 0;
    for (var index = 0; index < this.parts.length; index++) {
      var part = this.parts[index];
      for (var partIndex = 0; partIndex < part.length; partIndex++) {
        var byte = part[partIndex] & 255;
        output[offset++] = byte > 127 ? byte - 256 : byte;
      }
    }
    return output;
  };

  function compressedInput(source, method) {
    var bytes = source && source.bytes ? source.bytes : [];
    var decoded = global.__hikerCallHost(method, [base64Encode(bytes)]);
    this.bytes = toBytes(base64Decode(decoded));
    this.offset = 0;
  }
  compressedInput.prototype = Object.create(InputStream.prototype);
  compressedInput.prototype.constructor = compressedInput;

  function GZIPInputStream(source) {
    compressedInput.call(this, source, 'gzipDecode');
  }
  GZIPInputStream.prototype = Object.create(compressedInput.prototype);
  GZIPInputStream.prototype.constructor = GZIPInputStream;

  function InflaterInputStream(source) {
    compressedInput.call(this, source, 'zlibDecode');
  }
  InflaterInputStream.prototype = Object.create(compressedInput.prototype);
  InflaterInputStream.prototype.constructor = InflaterInputStream;
  function DeflaterInputStream(source) {
    InputStream.call(this, source);
  }
  DeflaterInputStream.prototype = Object.create(InputStream.prototype);
  DeflaterInputStream.prototype.constructor = DeflaterInputStream;

  function CompressedOutputStream(target, method) {
    this.target = target;
    this.method = method;
    this.parts = [];
    this.length = 0;
    this.closed = false;
  }
  CompressedOutputStream.prototype.write = function (value, offset, length) {
    if (this.closed) return;
    var bytes = toBytes(value);
    var start = Number(offset) || 0;
    var count = length == null ? bytes.length - start : Number(length);
    var part = bytes.slice(start, start + Math.max(0, count));
    this.parts.push(part);
    this.length += part.length;
  };
  CompressedOutputStream.prototype.flush = function () {};
  CompressedOutputStream.prototype.finish = function () {
    this.close();
  };
  CompressedOutputStream.prototype.close = function () {
    if (this.closed) return;
    this.closed = true;
    var input = [];
    for (var index = 0; index < this.parts.length; index++) {
      input = input.concat(this.parts[index]);
    }
    var encoded = global.__hikerCallHost(this.method, [base64Encode(input)]);
    var compressed = base64Decode(encoded);
    if (this.target && typeof this.target.write === 'function') {
      this.target.write(compressed, 0, compressed.length);
    }
  };

  function GZIPOutputStream(target) {
    CompressedOutputStream.call(this, target, 'gzipEncode');
  }
  GZIPOutputStream.prototype = Object.create(
    CompressedOutputStream.prototype,
  );
  GZIPOutputStream.prototype.constructor = GZIPOutputStream;

  function DeflaterOutputStream(target) {
    CompressedOutputStream.call(this, target, 'zlibEncode');
  }
  DeflaterOutputStream.prototype = Object.create(
    CompressedOutputStream.prototype,
  );
  DeflaterOutputStream.prototype.constructor = DeflaterOutputStream;

  function Deflater() {
    this.level = 6;
  }
  Deflater.prototype.setLevel = function (value) {
    this.level = Number(value) || 0;
  };
  Deflater.BEST_COMPRESSION = 9;

  function FileOutputStream(file) {
    this.file = file;
    this.parts = [];
    this.closed = false;
  }
  FileOutputStream.prototype.write = function (value, offset, length) {
    if (this.closed) return;
    var bytes = toBytes(value);
    var start = Number(offset) || 0;
    var count = length == null ? bytes.length - start : Number(length);
    this.parts.push(bytes.slice(start, start + Math.max(0, count)));
  };
  FileOutputStream.prototype.flush = function () {};
  FileOutputStream.prototype.close = function () {
    if (this.closed) return;
    this.closed = true;
    var output = [];
    for (var index = 0; index < this.parts.length; index++) {
      output = output.concat(this.parts[index]);
    }
    var target = this.file && typeof this.file.getPath === 'function'
      ? this.file.getPath()
      : String(this.file || '');
    global.__hikerCallHost('writeBinaryFile', [target, base64Encode(output)]);
  };

  function URLConnection(url) {
    this.url = String(url);
    this.method = 'GET';
    this.headers = {};
    this.output = new OutputStream();
    this.response = null;
  }
  URLConnection.prototype.setRequestMethod = function (value) {
    this.method = String(value || 'GET').toUpperCase();
  };
  URLConnection.prototype.setConnectTimeout = function (_) {};
  URLConnection.prototype.setReadTimeout = function (value) {
    this.timeout = Number(value) || 0;
  };
  URLConnection.prototype.setRequestProperty = function (name, value) {
    this.headers[String(name)] = String(value);
  };
  URLConnection.prototype.setInstanceFollowRedirects = function (value) {
    this.followRedirects = value !== false;
  };
  URLConnection.prototype.setDoOutput = function (value) {
    this.doOutput = value === true;
  };
  URLConnection.prototype.setUseCaches = function (_) {};
  URLConnection.prototype.getOutputStream = function () {
    return this.output;
  };
  URLConnection.prototype.ensureResponse = function () {
    if (this.response) return this.response;
    var body = this.output.toByteArray();
    var options = {
      method: this.method,
      headers: this.headers,
      buffer: true,
      withStatusCode: true,
      withHeaders: true,
    };
    if (this.timeout) options.timeout = this.timeout;
    if (body.length) options.bodyBase64 = base64Encode(body);
    var raw = __hikerCallHost('request', [this.url, options]);
    var parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
    this.response = {
      status: Number(parsed.statusCode || 0),
      headers: parsed.headers || {},
      bytes: base64Decode(parsed.body || ''),
    };
    return this.response;
  };
  URLConnection.prototype.getResponseCode = function () {
    return this.ensureResponse().status;
  };
  URLConnection.prototype.getInputStream = function () {
    return new InputStream(this.ensureResponse().bytes);
  };
  URLConnection.prototype.getErrorStream = function () {
    return new InputStream(this.ensureResponse().bytes);
  };
  URLConnection.prototype.getHeaderField = function (name) {
    var headers = this.ensureResponse().headers || {};
    var expected = String(name == null ? '' : name).toLowerCase();
    for (var key in headers) {
      if (String(key).toLowerCase() !== expected) continue;
      var value = headers[key];
      return Array.isArray(value) ? value.join(', ') : String(value);
    }
    return null;
  };
  URLConnection.prototype.getHeaderFields = function () {
    var headers = this.ensureResponse().headers || {};
    var fields = new JavaLocalMap();
    for (var key in headers) {
      if (!Object.prototype.hasOwnProperty.call(headers, key)) continue;
      var value = headers[key];
      fields.put(
        String(key),
        Array.isArray(value) ? value.join(', ') : String(value)
      );
    }
    return fields;
  };
  URLConnection.prototype.disconnect = function () {};
  URLConnection.prototype.getDate = function () {
    var headers = this.ensureResponse().headers || {};
    for (var key in headers) {
      if (String(key).toLowerCase() === 'date') {
        return Date.parse(headers[key]) || 0;
      }
    }
    return 0;
  };

  function javaStringText(value, offset, length) {
    if (Array.isArray(value) && typeof offset === 'number') {
      var start = Math.max(0, Number(offset) || 0);
      var end = typeof length === 'number'
        ? start + Math.max(0, Number(length) || 0)
        : value.length;
      return utf8Decode(value.slice(start, end));
    }
    return typeof value === 'string' ? value : utf8Decode(value);
  }
  function JavaString(value, offset, length) {
    if (!(this instanceof JavaString)) {
      if (value instanceof JavaString) return value.toString();
      return javaStringText(value, offset, length);
    }
    this.value = value;
    this.offset = offset;
    this.length = length;
    this.charset = typeof offset === 'string' ? offset : 'UTF-8';
    this.toString = function () {
      return javaStringText(value, offset, length);
    };
  }
  JavaString.prototype.toString = function () {
    return javaStringText(this.value, this.offset, this.length);
  };
  JavaString.prototype.getBytes = function (_) {
    return signedBytes(utf8Encode(this.toString()));
  };
  JavaString.valueOf = function (value) {
    return value == null ? 'null' : String(value);
  };
  JavaString.format = function (pattern, args) {
    var values = Array.prototype.slice.call(arguments, 1);
    var index = 0;
    return String(pattern == null ? '' : pattern).replace(
      /%(?:\d+\$)?([sdxX])/g,
      function (_, type) {
        var value = values[index++];
        if (type === 'd') return String(parseInt(value, 10));
        if (type === 'x') return (Number(value) >>> 0).toString(16);
        if (type === 'X') return (Number(value) >>> 0).toString(16).toUpperCase();
        return value == null ? 'null' : String(value);
      }
    );
  };
  function JavaInteger(value) {
    this.value = Number(value) || 0;
  }
  JavaInteger.prototype.intValue = function () {
    return Math.trunc(this.value);
  };
  JavaInteger.prototype.byteValue = function () {
    var value = this.intValue() & 0xff;
    return value > 127 ? value - 256 : value;
  };
  JavaInteger.prototype.toString = function () {
    return String(this.intValue());
  };
  JavaInteger.toHexString = function (value) {
    return (Number(value) >>> 0).toString(16);
  };
  JavaInteger.toBinaryString = function (value) {
    return (Number(value) >>> 0).toString(2);
  };
  JavaInteger.toOctalString = function (value) {
    return (Number(value) >>> 0).toString(8);
  };
  JavaInteger.parseInt = function (value, radix) {
    var result = parseInt(String(value), Number(radix) || 10);
    if (Number.isNaN(result)) throw new Error('NumberFormatException: ' + value);
    return result;
  };
  JavaInteger.valueOf = function (value, radix) {
    return new JavaInteger(
      typeof value === 'string' ? JavaInteger.parseInt(value, radix) : value
    );
  };
  JavaInteger.MAX_VALUE = 2147483647;
  JavaInteger.MIN_VALUE = -2147483648;
  function JavaLong(value) {
    if (!(this instanceof JavaLong)) return Number(value);
    this.value = Number(value) || 0;
  }
  JavaLong.prototype.longValue = function () { return Math.trunc(this.value); };
  JavaLong.prototype.intValue = JavaLong.prototype.longValue;
  JavaLong.prototype.toString = function () { return String(this.longValue()); };
  JavaLong.parseLong = function (value, radix) {
    var result = parseInt(String(value), Number(radix) || 10);
    if (Number.isNaN(result)) throw new Error('NumberFormatException: ' + value);
    return result;
  };
  JavaLong.valueOf = function (value, radix) {
    return new JavaLong(
      typeof value === 'string' ? JavaLong.parseLong(value, radix) : value
    );
  };
  JavaLong.toString = function (value, radix) {
    return Number(value).toString(Number(radix) || 10);
  };
  JavaLong.toHexString = function (value) {
    return (Number(value) >>> 0).toString(16);
  };
  JavaLong.MAX_VALUE = 9007199254740991;
  JavaLong.MIN_VALUE = -9007199254740991;
  function JavaDouble(value) {
    if (!(this instanceof JavaDouble)) return Number(value);
    this.value = Number(value);
    this.toString = function () { return String(this.value); };
  }
  JavaDouble.prototype.valueOf = function () { return this.value; };
  JavaDouble.prototype.toString = function () { return String(this.value); };
  function JavaBoolean(value) {
    if (!(this instanceof JavaBoolean)) return Boolean(value);
    this.value = Boolean(value);
    this.toString = function () { return String(this.value); };
  }
  JavaBoolean.prototype.valueOf = function () { return this.value; };
  JavaBoolean.prototype.toString = function () { return String(this.value); };
  function JavaStringBuilder(value) {
    this.value = value == null ? '' : String(value);
  }
  JavaStringBuilder.prototype.append = function (value) {
    this.value += value == null ? 'null' : String(value);
    return this;
  };
  JavaStringBuilder.prototype.toString = function () {
    return this.value;
  };
  JavaStringBuilder.prototype.length = function () {
    return this.value.length;
  };
  JavaStringBuilder.prototype.charAt = function (index) {
    return this.value.charAt(Number(index) || 0);
  };
  JavaStringBuilder.prototype.reverse = function () {
    this.value = this.value.split('').reverse().join('');
    return this;
  };
  JavaStringBuilder.prototype.delete = function (start, end) {
    var from = Math.max(0, Number(start) || 0);
    this.value =
      this.value.substring(0, from) + this.value.substring(Math.max(from, Number(end) || 0));
    return this;
  };
  JavaStringBuilder.prototype.deleteCharAt = function (index) {
    var position = Number(index) || 0;
    this.value = this.value.substring(0, position) + this.value.substring(position + 1);
    return this;
  };
  JavaStringBuilder.prototype.insert = function (index, value) {
    var position = Math.max(0, Number(index) || 0);
    this.value =
      this.value.substring(0, position) +
      (value == null ? 'null' : String(value)) +
      this.value.substring(position);
    return this;
  };
  JavaStringBuilder.prototype.setLength = function (length) {
    var size = Math.max(0, Number(length) || 0);
    if (size < this.value.length) {
      this.value = this.value.substring(0, size);
    } else {
      this.value += '\0'.repeat(size - this.value.length);
    }
  };

  function unsignedHex(bytes) {
    var values = toBytes(bytes);
    var output = '';
    for (var index = 0; index < values.length; index++) {
      output += (values[index] < 16 ? '0' : '') +
        values[index].toString(16);
    }
    return output;
  }

  function normalizeBigIntegerHex(value) {
    var text = String(value == null ? '0' : value)
      .replace(/^0x/i, '')
      .replace(/[^0-9a-f]/gi, '')
      .toLowerCase();
    text = text.replace(/^0+/, '');
    return text || '0';
  }

  function hexToUnsignedBytes(value) {
    var hex = normalizeBigIntegerHex(value);
    if (hex === '0') return [0];
    if (hex.length % 2 !== 0) hex = '0' + hex;
    var output = [];
    for (var index = 0; index < hex.length; index += 2) {
      output.push(parseInt(hex.substr(index, 2), 16));
    }
    return output;
  }

  var BIG_LIMB_BITS = 13;
  var BIG_LIMB_BASE = 1 << BIG_LIMB_BITS;
  var BIG_LIMB_MASK = BIG_LIMB_BASE - 1;
  function bigTrim(value) {
    while (value.length > 1 && value[value.length - 1] === 0) value.pop();
    return value.length ? value : [0];
  }
  function bigIsZero(value) {
    return value.length === 0 || (value.length === 1 && value[0] === 0);
  }
  function bigFromHex(hex) {
    var text = normalizeBigIntegerHex(hex);
    var output = [0];
    for (var index = 0; index < text.length; index++) {
      output = bigMulSmall(output, 16);
      output[0] += parseInt(text.charAt(index), 16);
      output = bigCarry(output);
    }
    return bigTrim(output);
  }
  function bigFromDecimal(text) {
    var output = [0];
    for (var index = 0; index < text.length; index++) {
      output = bigMulSmall(output, 10);
      output[0] += Number(text.charAt(index)) || 0;
      output = bigCarry(output);
    }
    return bigTrim(output);
  }
  function bigCarry(value) {
    var carry = 0;
    for (var index = 0; index < value.length; index++) {
      var current = value[index] + carry;
      value[index] = current & BIG_LIMB_MASK;
      carry = Math.floor(current / BIG_LIMB_BASE);
    }
    while (carry > 0) {
      value.push(carry & BIG_LIMB_MASK);
      carry = Math.floor(carry / BIG_LIMB_BASE);
    }
    return value;
  }
  function bigMulSmall(value, multiplier) {
    var output = new Array(value.length);
    for (var index = 0; index < value.length; index++) {
      output[index] = value[index] * multiplier;
    }
    return bigCarry(output);
  }
  function bigDivSmall(value, divisor) {
    var remainder = 0;
    var output = new Array(value.length);
    for (var index = value.length - 1; index >= 0; index--) {
      var current = remainder * BIG_LIMB_BASE + value[index];
      output[index] = Math.floor(current / divisor);
      remainder = current % divisor;
    }
    return { quotient: bigTrim(output), remainder: remainder };
  }
  function bigToHex(value) {
    if (bigIsZero(value)) return '0';
    var current = value.slice();
    var digits = [];
    while (!bigIsZero(current)) {
      var divided = bigDivSmall(current, 16);
      current = divided.quotient;
      digits.push(divided.remainder.toString(16));
    }
    return digits.reverse().join('');
  }
  function bigToDecimal(value) {
    if (bigIsZero(value)) return '0';
    var current = value.slice();
    var digits = [];
    while (!bigIsZero(current)) {
      var divided = bigDivSmall(current, 10);
      current = divided.quotient;
      digits.push(String(divided.remainder));
    }
    return digits.reverse().join('');
  }
  function bigCompare(left, right) {
    left = bigTrim(left.slice());
    right = bigTrim(right.slice());
    if (left.length !== right.length) return left.length < right.length ? -1 : 1;
    for (var index = left.length - 1; index >= 0; index--) {
      if (left[index] !== right[index]) return left[index] < right[index] ? -1 : 1;
    }
    return 0;
  }
  function bigAdd(left, right) {
    var length = Math.max(left.length, right.length);
    var output = [];
    var carry = 0;
    for (var index = 0; index < length; index++) {
      var current = (left[index] || 0) + (right[index] || 0) + carry;
      output[index] = current & BIG_LIMB_MASK;
      carry = Math.floor(current / BIG_LIMB_BASE);
    }
    if (carry) output.push(carry);
    return bigTrim(output);
  }
  function bigSub(left, right) {
    var output = new Array(left.length);
    var borrow = 0;
    for (var index = 0; index < left.length; index++) {
      var current = left[index] - (right[index] || 0) - borrow;
      if (current < 0) {
        current += BIG_LIMB_BASE;
        borrow = 1;
      } else {
        borrow = 0;
      }
      output[index] = current;
    }
    return bigTrim(output);
  }
  function bigMul(left, right) {
    if (bigIsZero(left) || bigIsZero(right)) return [0];
    var output = new Array(left.length + right.length).fill(0);
    for (var i = 0; i < left.length; i++) {
      for (var j = 0; j < right.length; j++) {
        output[i + j] += left[i] * right[j];
      }
    }
    return bigTrim(bigCarry(output));
  }
  function bigBitLength(value) {
    if (bigIsZero(value)) return 0;
    var top = value[value.length - 1];
    return (
      (value.length - 1) * BIG_LIMB_BITS +
      Math.floor(Math.log(top) / Math.log(2)) +
      1
    );
  }
  function bigTestBit(value, index) {
    var bit = Number(index) || 0;
    if (bit < 0) return false;
    var limb = Math.floor(bit / BIG_LIMB_BITS);
    if (limb >= value.length) return false;
    return ((value[limb] >> (bit % BIG_LIMB_BITS)) & 1) === 1;
  }
  function bigDivMod(left, right) {
    if (bigIsZero(right)) throw new Error('BigInteger divide by zero');
    if (bigCompare(left, right) < 0) return { quotient: [0], remainder: left.slice() };
    var divisor = right.slice();
    var vTop = divisor[divisor.length - 1];
    var factor = Math.floor(BIG_LIMB_BASE / (vTop + 1));
    if (factor > 1) {
      divisor = bigMulSmall(divisor, factor);
      left = bigMulSmall(left, factor);
    }
    var divisorTop = divisor[divisor.length - 1];
    var quotient = new Array(left.length).fill(0);
    var remainder = [0];
    for (var index = left.length - 1; index >= 0; index--) {
      remainder = bigTrim([left[index]].concat(remainder));
      var digit = 0;
      if (bigCompare(remainder, divisor) >= 0) {
        var top = remainder.length - 1;
        var numerator =
          remainder[top] * BIG_LIMB_BASE +
          (top > 0 ? remainder[top - 1] : 0);
        digit = Math.min(
          BIG_LIMB_BASE - 1,
          Math.floor(numerator / divisorTop),
        );
        var product = bigMulSmall(divisor, digit);
        while (bigCompare(product, remainder) > 0) {
          digit--;
          product = bigMulSmall(divisor, digit);
        }
        remainder = bigSub(remainder, product);
      }
      quotient[index] = digit;
    }
    if (factor > 1) {
      remainder = bigDivSmall(remainder, factor).quotient;
    }
    return { quotient: bigTrim(quotient), remainder: bigTrim(remainder) };
  }
  function BigInteger(value, second, radix) {
    if (value instanceof BigInteger) {
      this.hex = value.hex;
      this._limbsValue = value._limbs();
      this.negative = value.negative;
      return;
    }
    if (typeof value === 'number' && second instanceof SecureRandom) {
      var bitLength = Math.max(1, Number(value) || 1);
      var byteLength = Math.ceil(bitLength / 8);
      var randomBytes = toBytes(
        base64Decode(__hikerCallHost('randomBytes', [byteLength])),
      );
      var excessBits = byteLength * 8 - bitLength;
      if (excessBits > 0 && randomBytes.length) {
        randomBytes[0] &= 0xff >>> excessBits;
      }
      this.hex = normalizeBigIntegerHex(unsignedHex(randomBytes));
      this._limbsValue = bigFromHex(this.hex);
      this.negative = false;
      return;
    }
    if (typeof value === 'number' && Array.isArray(second)) {
      this.hex = value === 0 ? '0' : normalizeBigIntegerHex(unsignedHex(second));
      this._limbsValue = bigFromHex(this.hex);
      this.negative = value < 0;
      return;
    }
    if (typeof value === 'string') {
      var raw = String(value).trim();
      var isNegative = /^-/.test(raw);
      raw = raw.replace(/^[+-]/, '');
      var actualRadix =
        typeof second === 'number' ? Number(second) : Number(radix) || 10;
      this.hex =
        actualRadix === 16
          ? normalizeBigIntegerHex(raw)
          : bigToHex(bigFromDecimal(raw));
      this._limbsValue = bigFromHex(this.hex);
      this.negative = isNegative && this.hex !== '0';
      return;
    }
    this.hex = '0';
    this._limbsValue = [0];
    this.negative = false;
  }
  BigInteger.prototype._limbs = function () {
    if (!this._limbsValue) this._limbsValue = bigFromHex(this.hex);
    return this._limbsValue;
  };
  BigInteger.prototype._fromValue = function (limbs, negative) {
    var result = new BigInteger('0', 16);
    result._limbsValue = bigTrim(limbs.slice());
    result.hex = null;
    result.negative = negative === true && !bigIsZero(limbs);
    return result;
  };
  BigInteger.prototype._ensureHex = function () {
    if (!this.hex) this.hex = bigToHex(this._limbs());
    return this.hex;
  };
  BigInteger.prototype.add = function (other) {
    var left = this._limbs();
    var right = other._limbs();
    if (this.negative === other.negative) {
      return this._fromValue(bigAdd(left, right), this.negative);
    }
    var comparison = bigCompare(left, right);
    if (comparison === 0) return BigInteger.ZERO;
    return comparison > 0
      ? this._fromValue(bigSub(left, right), this.negative)
      : this._fromValue(bigSub(right, left), other.negative);
  };
  BigInteger.prototype.subtract = function (other) {
    return this.add(other.negate());
  };
  BigInteger.prototype.multiply = function (other) {
    return this._fromValue(
      bigMul(this._limbs(), other._limbs()),
      this.negative !== other.negative,
    );
  };
  BigInteger.prototype.divide = function (other) {
    return this._fromValue(
      bigDivMod(this._limbs(), other._limbs()).quotient,
      this.negative !== other.negative,
    );
  };
  BigInteger.prototype.remainder = function (other) {
    return this._fromValue(
      bigDivMod(this._limbs(), other._limbs()).remainder,
      this.negative,
    );
  };
  BigInteger.prototype.mod = function (other) {
    var modulus = other.abs()._limbs();
    var result = bigDivMod(this.abs()._limbs(), modulus).remainder;
    if (this.negative && !bigIsZero(result)) {
      result = bigSub(modulus, result);
    }
    return this._fromValue(result, false);
  };
  BigInteger.prototype.modInverse = function (modulus) {
    var value = String(
      __hikerCallHost('bigIntModInverse', [
        this.mod(modulus).toString(16),
        modulus.toString(16),
      ]),
    );
    if (!value || value.indexOf('error') === 0) {
      throw new Error('BigInteger not invertible: ' + value);
    }
    return new BigInteger(value, 16);
  };
  BigInteger.prototype.negate = function () {
    return this._fromValue(this._limbs(), !this.negative);
  };
  BigInteger.prototype.abs = function () {
    return this.negative ? this.negate() : this;
  };
  BigInteger.prototype.signum = function () {
    return bigIsZero(this._limbs()) ? 0 : this.negative ? -1 : 1;
  };
  BigInteger.prototype.equals = function (other) {
    return (
      other instanceof BigInteger &&
      this.negative === other.negative &&
      this._ensureHex() === other._ensureHex()
    );
  };
  BigInteger.prototype.compareTo = function (other) {
    if (this.negative !== other.negative) return this.negative ? -1 : 1;
    var comparison = bigCompare(this._limbs(), other._limbs());
    return this.negative ? -comparison : comparison;
  };
  BigInteger.prototype.bitLength = function () {
    return bigBitLength(this._limbs());
  };
  BigInteger.prototype.testBit = function (index) {
    return bigTestBit(this._limbs(), index);
  };
  BigInteger.prototype.shiftRight = function (count) {
    var bits = Math.max(0, Number(count) || 0);
    var limbs = this._limbs();
    for (var index = 0; index < bits; index++) {
      limbs = bigDivSmall(limbs, 2).quotient;
    }
    return this._fromValue(limbs, this.negative);
  };
  BigInteger.prototype.shiftLeft = function (count) {
    var bits = Math.max(0, Number(count) || 0);
    var limbs = this._limbs();
    for (var index = 0; index < bits; index++) {
      limbs = bigMulSmall(limbs, 2);
    }
    return this._fromValue(limbs, this.negative);
  };
  BigInteger.prototype.pow = function (exponent) {
    var result = [1];
    var base = this._limbs();
    var power = Number(exponent) || 0;
    while (power > 0) {
      if (power & 1) result = bigMul(result, base);
      base = bigMul(base, base);
      power >>= 1;
    }
    return this._fromValue(result, false);
  };
  BigInteger.ZERO = new BigInteger('0', 16);
  BigInteger.ONE = new BigInteger('1', 16);
  BigInteger.valueOf = function (value) {
    return new BigInteger(String(Number(value) || 0), 10);
  };
  BigInteger.prototype.toByteArray = function () {
    var bytes = hexToUnsignedBytes(this.hex);
    if (bytes.length > 1 && bytes[0] === 0) bytes.shift();
    if (bytes.length && (bytes[0] & 0x80)) bytes.unshift(0);
    return signedBytes(bytes);
  };
  BigInteger.prototype.toString = function (radix) {
    var actualRadix = Number(radix) || 10;
    if (actualRadix === 16) {
      return (this.negative ? '-' : '') + this._ensureHex();
    }
    if (actualRadix === 10) {
      return (this.negative ? '-' : '') + bigToDecimal(this._limbs());
    }
    throw new Error('BigInteger radix is not supported: ' + actualRadix);
  };

  function MessageDigest(algorithm) {
    this.algorithm = String(algorithm || 'MD5');
  }
  MessageDigest.prototype.digest = function (value) {
    return base64Decode(
      String(
        __hikerCallHost('digest', [
          this.algorithm,
          base64Encode(toBytes(value)),
        ]),
      ),
    );
  };

  function SecretKeySpec(bytes) {
    this.bytes = toBytes(bytes);
  }
  function IvParameterSpec(bytes) {
    this.bytes = toBytes(bytes);
  }
  function GCMParameterSpec(tagLength, bytes) {
    this.tagLength = Number(tagLength) || 128;
    this.bytes = toBytes(bytes);
  }
  function X509EncodedKeySpec(bytes) {
    this.bytes = toBytes(bytes);
    this.encoded = this.bytes.slice();
  }
  function PKCS8EncodedKeySpec(bytes) {
    this.bytes = toBytes(bytes);
    this.encoded = this.bytes.slice();
  }
  function KeyFactory(algorithm) {
    this.algorithm = String(algorithm || '');
  }
  KeyFactory.prototype.generatePublic = function (spec) {
    if (spec && spec.point) {
      return {
        __hikerEcPoint: spec.point,
        getW: function () {
          return spec.point;
        },
      };
    }
    return { x509Base64: base64Encode(spec.bytes) };
  };
  KeyFactory.prototype.generatePrivate = function (spec) {
    return { __hikerPkcs8Base64: base64Encode(spec.bytes) };
  };
  KeyFactory.getInstance = function (algorithm) {
    return new KeyFactory(algorithm);
  };

  function SignatureInstance(algorithm) {
    this.algorithm = String(algorithm || '');
    this.parts = [];
  }
  SignatureInstance.prototype.initSign = function (privateKey) {
    this.mode = 'sign';
    this.key = privateKey;
  };
  SignatureInstance.prototype.initVerify = function (publicKey) {
    this.mode = 'verify';
    this.key = publicKey;
  };
  SignatureInstance.prototype.update = function (value) {
    var bytes = toBytes(value);
    for (var index = 0; index < bytes.length; index++) {
      this.parts.push(bytes[index]);
    }
  };
  SignatureInstance.prototype.sign = function () {
    if (this.mode !== 'sign' || !this.key || !this.key.__hikerPkcs8Base64) {
      throw new Error('Signature 未使用 PKCS#8 RSA 私钥初始化');
    }
    var encoded = __hikerCallHost('rsaSign', [
      this.algorithm,
      base64Encode(this.parts),
      this.key.__hikerPkcs8Base64,
    ]);
    return base64Decode(String(encoded || ''));
  };
  SignatureInstance.prototype.verify = function (signature) {
    if (this.mode !== 'verify' || !this.key || !this.key.x509Base64) {
      throw new Error('Signature 未使用 X.509 RSA 公钥初始化');
    }
    return __hikerCallHost('rsaVerify', [
      this.algorithm,
      base64Encode(this.parts),
      base64Encode(toBytes(signature)),
      this.key.x509Base64,
    ]) === true;
  };
  var Signature = {
    getInstance: function (algorithm) {
      return new SignatureInstance(algorithm);
    },
  };

  function CipherInstance(transformation) {
    this.transformation = String(transformation || '');
    this.operation = 0;
  }
  CipherInstance.prototype.init = function (mode, key, iv) {
    this.operation = Number(mode);
    this.key = key;
    this.iv = iv;
  };
  CipherInstance.prototype._transform = function (value) {
    var transformation = this.transformation.toUpperCase();
    var isRsa = transformation.indexOf('RSA') >= 0;
    var key = isRsa && this.key && this.key.x509Base64
      ? this.key.x509Base64
      : base64Encode(this.key && this.key.bytes ? this.key.bytes : this.key);
    var output = __hikerCallHost('cryptoTransform', [
      this.transformation,
      this.operation === 2 ? 'decrypt' : 'encrypt',
      base64Encode(toBytes(value)),
      key,
      this.iv ? base64Encode(this.iv.bytes) : '',
      this.iv && this.iv.tagLength ? Number(this.iv.tagLength) : 0,
    ]);
    return base64Decode(String(output || ''));
  };
  CipherInstance.prototype.doFinal = function (value) {
    return this._transform(value);
  };
  CipherInstance.prototype.update = function (
    value,
    inputOffset,
    inputLength,
    output,
    outputOffset
  ) {
    var start = Number(inputOffset) || 0;
    var length =
      inputLength == null
        ? value.length - start
        : Math.max(0, Number(inputLength) || 0);
    // MP4 的 senc 会对一个几十 MB 的 byte[] 逐样本调用 update。
    // 只复制当前样本，不能先 toBytes(value) 全量复制整个视频。
    var chunk = new Array(length);
    for (var chunkIndex = 0; chunkIndex < length; chunkIndex++) {
      chunk[chunkIndex] = Number(value[start + chunkIndex]) & 255;
    }
    if (!chunk.length) return 0;
    var transformed = this._transform(chunk);
    var targetOffset = Number(outputOffset) || 0;
    if (!Array.isArray(output)) {
      throw new Error('Cipher.update 需要 byte[] 输出缓冲区');
    }
    for (var index = 0; index < transformed.length; index++) {
      var byte = transformed[index] & 255;
      output[targetOffset + index] = byte > 127 ? byte - 256 : byte;
    }
    return transformed.length;
  };

  var Cipher = function () {};
  Cipher.ENCRYPT_MODE = 1;
  Cipher.DECRYPT_MODE = 2;
  Cipher.getInstance = function (value) {
    return new CipherInstance(value);
  };

  function SecureRandom() {}
  SecureRandom.prototype.isHikerSecureRandom = true;
  Object.defineProperty(SecureRandom.prototype, '__hikerSecureRandom', {
    get: function () {
      return true;
    },
  });
  SecureRandom.prototype.nextBytes = function (bytes) {
    var random = signedBytes(
      base64Decode(__hikerCallHost('randomBytes', [bytes.length])),
    );
    for (var index = 0; index < bytes.length; index++) {
      bytes[index] = random[index] == null ? 0 : random[index];
    }
  };

  function ECGenParameterSpec(name) {
    this.name = String(name || '');
  }
  function ECParameterSpec() {}
  function ECPoint(x, y) {
    this.x = x;
    this.y = y;
  }
  ECPoint.prototype.getAffineX = function () {
    return this.x;
  };
  ECPoint.prototype.getAffineY = function () {
    return this.y;
  };
  function ECPublicKeySpec(point, parameters) {
    this.point = point;
    this.parameters = parameters;
  }
  function KeyPairGenerator() {
    this.parameters = null;
  }
  KeyPairGenerator.prototype.initialize = function (parameters) {
    this.parameters = parameters;
  };
  KeyPairGenerator.prototype.generateKeyPair = function () {
    var raw = JSON.parse(String(__hikerCallHost('ecGenerateKey', []) || '{}'));
    var point = new ECPoint(
      new BigInteger(1, hexToUnsignedBytes(raw.publicX)),
      new BigInteger(1, hexToUnsignedBytes(raw.publicY)),
    );
    var publicKey = {
      getW: function () {
        return point;
      },
      __hikerEcPoint: point,
    };
    var privateKey = {
      __hikerEcPrivateHex: String(raw.privateHex || ''),
    };
    return {
      getPublic: function () {
        return publicKey;
      },
      getPrivate: function () {
        return privateKey;
      },
    };
  };
  KeyPairGenerator.getInstance = function () {
    return new KeyPairGenerator();
  };

  function AlgorithmParameters() {}
  AlgorithmParameters.prototype.init = function (parameters) {
    this.parameters = parameters;
  };
  AlgorithmParameters.prototype.getParameterSpec = function () {
    return { name: 'secp256r1' };
  };
  AlgorithmParameters.getInstance = function () {
    return new AlgorithmParameters();
  };

  function KeyAgreement() {
    this.privateKey = null;
    this.publicKey = null;
  }
  KeyAgreement.prototype.init = function (privateKey) {
    this.privateKey = privateKey;
  };
  KeyAgreement.prototype.doPhase = function (publicKey) {
    this.publicKey = publicKey;
  };
  KeyAgreement.prototype.generateSecret = function () {
    var privateHex = this.privateKey &&
      this.privateKey.__hikerEcPrivateHex;
    var point = this.publicKey && this.publicKey.__hikerEcPoint;
    if (!privateHex || !point) {
      throw new Error('ECDH 密钥参数不完整');
    }
    return base64Decode(String(__hikerCallHost('ecAgreement', [
      privateHex,
      point.getAffineX().toString(16),
      point.getAffineY().toString(16),
    ])));
  };
  KeyAgreement.getInstance = function () {
    return new KeyAgreement();
  };

  function HikerMac(algorithm) {
    this.algorithm = String(algorithm || '');
    this.key = null;
  }
  HikerMac.prototype.init = function (key) {
    this.key = key;
  };
  HikerMac.prototype.doFinal = function (value) {
    var algorithm = this.algorithm.replace(/^HMAC/i, '');
    var keyBytes = this.key && this.key.bytes
      ? toBytes(this.key.bytes)
      : [];
    return base64Decode(String(__hikerCallHost('hmac', [
      algorithm,
      base64Encode(toBytes(value)),
      base64Encode(keyBytes),
    ])));
  };
  var HikerMacFactory = function () {};
  HikerMacFactory.getInstance = function (algorithm) {
    return new HikerMac(algorithm);
  };

  // 常见规则直接使用 BouncyCastle 的轻量级 AES-GCM API。它不需要真正
  // 加载 BC JAR，语义可以完整映射到宿主的 AES/GCM/NoPadding 实现。
  function BCKeyParameter(key) {
    this.key = toBytes(key);
  }
  function BCAEADParameters(key, macSize, nonce, associatedText) {
    this.key = key;
    this.macSize = Number(macSize) || 128;
    this.nonce = toBytes(nonce);
    this.associatedText = associatedText == null ? [] : toBytes(associatedText);
  }
  function BCAESEngine() {}
  function BCGCMBlockCipher(_) {
    this.macSize = 128;
    this.nonce = [];
    this.key = [];
    this.input = [];
    this.forEncryption = true;
  }
  BCGCMBlockCipher.prototype.init = function (forEncryption, params) {
    if (!params || !params.key) throw new Error('GCMBlockCipher 缺少密钥参数');
    this.forEncryption = forEncryption === true;
    this.key = params.key.key || params.key.bytes || [];
    this.nonce = toBytes(params.nonce || []);
    this.macSize = Number(params.macSize) || 128;
    this.associatedText = toBytes(params.associatedText || []);
    if (this.associatedText.length) {
      throw new Error('GCMBlockCipher 当前不支持非空 AAD');
    }
    this.input = [];
  };
  BCGCMBlockCipher.prototype.getOutputSize = function (inputLength) {
    var tagLength = Math.ceil(this.macSize / 8);
    return this.forEncryption
      ? Number(inputLength) + tagLength
      : Math.max(0, Number(inputLength) - tagLength);
  };
  BCGCMBlockCipher.prototype.processBytes = function (
    input,
    inputOffset,
    inputLength,
    output,
    outputOffset
  ) {
    // BouncyCastle 对整块输入普遍允许先缓存到 doFinal；这里采用同样的
    // 延迟输出语义，确保 getOutputSize 分配的数组长度与 doFinal 一致。
    var bytes = toBytes(input);
    var start = Number(inputOffset) || 0;
    var count = Number(inputLength);
    if (!isFinite(count)) count = bytes.length - start;
    this.input = this.input.concat(bytes.slice(start, start + Math.max(0, count)));
    return 0;
  };
  BCGCMBlockCipher.prototype.doFinal = function (
    output,
    outputOffset,
    input,
    inputOffset
  ) {
    var out = output;
    var outStart = Number(outputOffset) || 0;
    if (Array.isArray(output) && typeof outputOffset === 'number' &&
        input != null) {
      // doFinal(byte[] input, int inOff, int len, byte[] out, int outOff) 不会
      // 从本实现的两参数/三参数入口走到这里，保留给显式分段调用。
      throw new Error('GCMBlockCipher.doFinal 分段输入请使用 processBytes');
    }
    var result = base64Decode(String(__hikerCallHost('cryptoTransform', [
      'AES/GCM/NoPadding',
      this.forEncryption ? 'encrypt' : 'decrypt',
      base64Encode(this.input),
      base64Encode(this.key),
      base64Encode(this.nonce),
      this.macSize,
    ]) || ''));
    if (out && typeof out.length === 'number') {
      for (var index = 0; index < result.length; index++) {
        out[outStart + index] = result[index];
      }
      return result.length;
    }
    return result;
  };
  function bouncyCryptoConfig() {
    global.org = global.org || {};
    global.org.bouncycastle = global.org.bouncycastle || {};
    global.org.bouncycastle.crypto = global.org.bouncycastle.crypto || {};
    var crypto = global.org.bouncycastle.crypto;
    crypto.params = crypto.params || {};
    crypto.engines = crypto.engines || {};
    crypto.modes = crypto.modes || {};
    crypto.params.KeyParameter = crypto.params.KeyParameter || BCKeyParameter;
    crypto.params.AEADParameters =
      crypto.params.AEADParameters || BCAEADParameters;
    crypto.engines.AESEngine = crypto.engines.AESEngine || BCAESEngine;
    crypto.modes.GCMBlockCipher = crypto.modes.GCMBlockCipher || BCGCMBlockCipher;
    return crypto;
  }

  function hikerPathValue(value) {
    var text = String(value == null ? '' : value).replace(/[\\]+/g, '/');
    var scheme = text.indexOf('://');
    if (scheme >= 0) {
      var prefixLength = scheme + 3;
      return text.substring(0, prefixLength) +
        text.substring(prefixLength).replace(/\/{2,}/g, '/');
    }
    return text.replace(/\/{2,}/g, '/');
  }

  function HikerPath(value) {
    this.value = hikerPathValue(value);
  }
  HikerPath.prototype.toString = function () {
    return this.value;
  };
  HikerPath.prototype.toFile = function () {
    return new HikerFile(this.value);
  };
  HikerPath.prototype.getNameCount = function () {
    return this.value.split('/').filter(function (item) {
      return item.length > 0;
    }).length;
  };
  HikerPath.prototype.getName = function (index) {
    var parts = this.value.split('/').filter(function (item) {
      return item.length > 0;
    });
    return parts[Number(index) || 0] || '';
  };
  HikerPath.prototype.getFileName = function () {
    var parts = this.value.split('/').filter(function (item) {
      return item.length > 0;
    });
    return parts.length ? parts[parts.length - 1] : '';
  };
  HikerPath.prototype.getParent = function () {
    var value = this.value.replace(/\/+$/, '');
    var index = value.lastIndexOf('/');
    return new HikerPath(index > 0 ? value.substring(0, index) : '/');
  };
  HikerPath.prototype.resolve = function (value) {
    var child = hikerPathValue(value);
    if (child.charAt(0) === '/') return new HikerPath(child);
    return new HikerPath(this.value.replace(/\/+$/, '') + '/' + child);
  };

  function hikerFileInfo(path) {
    return __hikerCallHost('fileInfo', [String(path)]) || {};
  }

  function HikerFile(path) {
    this.value = String(path == null ? '' : path);
  }
  HikerFile.prototype.getPath = function () {
    return this.value;
  };
  HikerFile.prototype.getName = function () {
    var info = hikerFileInfo(this.value);
    return String(info.name || new HikerPath(this.value).getFileName());
  };
  HikerFile.prototype.exists = function () {
    return hikerFileInfo(this.value).exists === true;
  };
  HikerFile.prototype.isDirectory = function () {
    return hikerFileInfo(this.value).directory === true;
  };
  HikerFile.prototype.isFile = function () {
    return hikerFileInfo(this.value).file === true;
  };
  HikerFile.prototype.length = function () {
    return Number(hikerFileInfo(this.value).size || 0);
  };
  HikerFile.prototype.lastModified = function () {
    return Number(hikerFileInfo(this.value).modified || 0);
  };
  HikerFile.prototype.listFiles = function () {
    var values = __hikerCallHost('listFiles', [this.value]) || [];
    return values.map(function (value) {
      return new HikerFile(value.path || value);
    });
  };
  HikerFile.prototype.toPath = function () {
    return new HikerPath(this.value);
  };
  HikerFile.prototype.getAbsolutePath = function () {
    var absolute = String(hikerFileInfo(this.value).path || this.value)
      .replace(/\\/g, '/');
    // 规则按 Android 的绝对路径以 "/" 开头来拼接 file:// URI。
    // Windows 盘符路径 C:/... 需要补前导斜杠，形成 file:///C:/...。
    if (/^[A-Za-z]:\//.test(absolute)) return '/' + absolute;
    return absolute;
  };
  HikerFile.prototype.getParent = function () {
    return new HikerPath(this.value).getParent().toString();
  };
  HikerFile.prototype.getParentFile = function () {
    return new HikerFile(this.getParent());
  };
  HikerFile.prototype.createNewFile = function () {
    if (this.exists()) return false;
    __hikerCallHost('writeFile', [this.value, '']);
    return true;
  };
  HikerFile.prototype.mkdir = function () {
    if (this.exists()) return false;
    __hikerCallHost('createDirectory', [this.value]);
    return true;
  };
  HikerFile.prototype.mkdirs = HikerFile.prototype.mkdir;
  HikerFile.prototype.delete = function () {
    __hikerCallHost('deleteFile', [this.value]);
    return !this.exists();
  };
  HikerFile.prototype.renameTo = function (target) {
    return String(
      __hikerCallHost('renameFile', [
        this.value,
        String(target && target.getPath ? target.getPath() : target),
      ]) || '',
    );
  };
  HikerFile.prototype.toString = function () {
    return this.value;
  };
  var hikerTempFileSerial = 0;
  HikerFile.createTempFile = function (prefix, suffix) {
    var serial = ++hikerTempFileSerial;
    var safePrefix = String(prefix == null ? 'hiker' : prefix)
      .replace(/[^A-Za-z0-9._-]/g, '_')
      .slice(0, 64);
    if (safePrefix.length < 3) safePrefix = (safePrefix + '___').slice(0, 3);
    var safeSuffix = String(suffix == null ? '.tmp' : suffix)
      .replace(/[^A-Za-z0-9._-]/g, '_')
      .slice(0, 24);
    if (!safeSuffix) safeSuffix = '.tmp';
    for (var attempt = 0; attempt < 100; attempt++) {
      var name =
        safePrefix +
        Date.now().toString(36) +
        '_' +
        serial +
        '_' +
        attempt +
        safeSuffix;
      var path = 'hiker://files/temp/' + name;
      var file = new HikerFile(path);
      if (!file.exists()) {
        __hikerCallHost('writeFile', [path, '']);
        return file;
      }
    }
    throw new Error('无法创建临时文件');
  };
  HikerFile.prototype.deleteOnExit = function () {
    return undefined;
  };

  var HikerFiles = {
    exists: function (path) {
      return hikerFileInfo(path).exists === true;
    },
    isDirectory: function (path) {
      return hikerFileInfo(path).directory === true;
    },
    isRegularFile: function (path) {
      return hikerFileInfo(path).file === true;
    },
    createFile: function (path) {
      __hikerCallHost('writeFile', [String(path), '']);
      return new HikerPath(path);
    },
    createDirectory: function (path) {
      __hikerCallHost('createDirectory', [String(path)]);
      return new HikerPath(path);
    },
    createDirectories: function (path) {
      __hikerCallHost('createDirectory', [String(path)]);
      return new HikerPath(path);
    },
    copy: function (source, target) {
      __hikerCallHost('copyFiles', [
        source && source.toString ? source.toString() : String(source),
        target && target.toString ? target.toString() : String(target),
      ]);
      return new HikerPath(target);
    },
    move: function (source, target) {
      var sourceValue =
        source && source.toString ? source.toString() : String(source);
      var targetValue =
        target && target.toString ? target.toString() : String(target);
      __hikerCallHost('copyFiles', [sourceValue, targetValue]);
      __hikerCallHost('deleteFile', [sourceValue]);
      return new HikerPath(target);
    },
    readAllBytes: function (path) {
      return base64Decode(
        String(
          __hikerCallHost('readFileBase64', [
            path && path.toString ? path.toString() : String(path),
          ]) || '',
        ),
      );
    },
    write: function (path, value, options) {
      var target =
        path && path.toString ? path.toString() : String(path);
      var bytes = toBytes(value);
      var append = false;
      for (var index = 2; index < arguments.length; index++) {
        if (String(arguments[index]) === 'APPEND') append = true;
      }
      __hikerCallHost(append ? 'appendBinaryFile' : 'writeBinaryFile', [
        target,
        base64Encode(bytes),
      ]);
      return new HikerPath(target);
    },
    delete: function (path) {
      __hikerCallHost('deleteFile', [
        path && path.toString ? path.toString() : String(path),
      ]);
    },
  };

  var HikerFileUtil = {
    getFileName: function (value) {
      return new HikerPath(value).getFileName();
    },
    getFileSuffix: function (value) {
      var name = String(value == null ? '' : value);
      var index = name.lastIndexOf('.');
      return index < 0 ? '' : name.substring(index + 1);
    },
    getFolderSize: function (file) {
      try {
        return Number(hikerFileInfo(file).size || 0);
      } catch (_) {
        return 0;
      }
    },
    getFormatedFileSize: function (value) {
      var size = Number(value) || 0;
      var units = ['B', 'KB', 'MB', 'GB', 'TB'];
      var index = 0;
      while (size >= 1024 && index + 1 < units.length) {
        size /= 1024;
        index++;
      }
      return (index === 0 ? String(size) : size.toFixed(2)) + units[index];
    },
    renameFile: function (path, name) {
      return String(__hikerCallHost('renameFile', [String(path), String(name)]) || '');
    },
    deleteFile: function (path) {
      __hikerCallHost('deleteFile', [String(path)]);
    },
  };

  function JavaMapEntry(key, value) {
    this.key = key;
    this.value = value;
  }
  JavaMapEntry.prototype.getKey = function () {
    return this.key;
  };
  JavaMapEntry.prototype.getValue = function () {
    return this.value;
  };
  JavaMapEntry.prototype.setValue = function (value) {
    var previous = this.value;
    this.value = value;
    __hikerCallHost('globalMapPut', [String(this.key), value]);
    return previous;
  };

  function loadGlobalMapEntries() {
    var values = __hikerCallHost('globalMapEntries', []);
    if (!Array.isArray(values)) return [];
    return values.map(function (entry) {
      return new JavaMapEntry(entry.key, entry.value);
    });
  }

  function JavaHashMap() {}
  JavaHashMap.prototype.containsKey = function (key) {
    return __hikerCallHost('globalMapContainsKey', [String(key)]) === true;
  };
  JavaHashMap.prototype.get = function (key) {
    var value = __hikerCallHost('globalMapGet', [String(key)]);
    return value === void 0 ? null : value;
  };
  JavaHashMap.prototype.put = function (key, value) {
    var previous = __hikerCallHost('globalMapGet', [String(key)]);
    __hikerCallHost('globalMapPut', [String(key), value]);
    return previous === void 0 ? null : previous;
  };
  JavaHashMap.prototype.remove = function (key) {
    var previous = __hikerCallHost('globalMapGet', [String(key)]);
    __hikerCallHost('globalMapRemove', [String(key)]);
    return previous === void 0 ? null : previous;
  };
  JavaHashMap.prototype.forEach = function (callback) {
    var entries = loadGlobalMapEntries();
    for (var index = 0; index < entries.length; index++) {
      callback(entries[index].getKey(), entries[index].getValue());
    }
  };
  JavaHashMap.prototype.entrySet = function () {
    var entries = loadGlobalMapEntries();
    entries.iterator = function () {
      var index = 0;
      return {
        hasNext: function () {
          return index < entries.length;
        },
        next: function () {
          return entries[index++];
        },
      };
    };
    return entries;
  };
  JavaHashMap.prototype.size = function () {
    return loadGlobalMapEntries().length;
  };
  JavaHashMap.prototype.isEmpty = function () {
    return this.size() === 0;
  };

  function JavaVector(values) {
    this.values = Array.isArray(values) ? values.slice() : [];
  }
  JavaVector.prototype.add = function (value) {
    this.values.push(value);
    return true;
  };
  JavaVector.prototype.addElement = JavaVector.prototype.add;
  JavaVector.prototype.get = function (index) {
    return this.values[Number(index) || 0];
  };
  JavaVector.prototype.set = function (index, value) {
    var previous = this.get(index);
    this.values[Number(index) || 0] = value;
    return previous;
  };
  JavaVector.prototype.size = function () {
    return this.values.length;
  };
  JavaVector.prototype.isEmpty = function () {
    return this.values.length === 0;
  };
  JavaVector.prototype.remove = function (index) {
    return this.values.splice(Number(index) || 0, 1)[0];
  };
  JavaVector.prototype.clear = function () {
    this.values.length = 0;
  };
  JavaVector.prototype.toArray = function () {
    return this.values.slice();
  };
  JavaVector.prototype.iterator = function () {
    var index = 0;
    var values = this.values;
    return {
      hasNext: function () {
        return index < values.length;
      },
      next: function () {
        return values[index++];
      },
    };
  };

  function JavaRandom(seed) {
    JavaRandom._counter = (JavaRandom._counter + 1) >>> 0;
    if (seed == null) {
      var now = Date.now();
      seed = (now % 4294967296) ^ JavaRandom._counter;
    }
    this.setSeed(Number(seed));
  }
  JavaRandom._base = 16777216;
  JavaRandom._multiplierLow = 15525485;
  JavaRandom._multiplierHigh = 1502;
  JavaRandom._counter = 8682522807148012;
  JavaRandom.prototype.setSeed = function (seed) {
    var mask = 281474976710655;
    var numeric = Math.trunc(Number(seed) || 0);
    var normalized = ((numeric % mask) + mask) % mask;
    var low = normalized % JavaRandom._base;
    var high = Math.floor(normalized / JavaRandom._base) % JavaRandom._base;
    this.seedLow = (low ^ JavaRandom._multiplierLow) & 0xffffff;
    this.seedHigh = (high ^ JavaRandom._multiplierHigh) & 0xffffff;
  };
  JavaRandom.prototype._next = function (bits) {
    var base = JavaRandom._base;
    // 48 位 LCG 拆成两个 24 位半字；所有中间值都小于 2^53，不依赖 BigInt，
    // 因而 flutter_js 与 qjs_ultra 得到逐位一致的 Java Random 序列。
    var productLow =
      this.seedLow * JavaRandom._multiplierLow + 11;
    var productMiddle =
      this.seedLow * JavaRandom._multiplierHigh +
      this.seedHigh * JavaRandom._multiplierLow +
      Math.floor(productLow / base);
    this.seedLow = productLow % base;
    this.seedHigh = productMiddle % base;
    var state = this.seedHigh * base + this.seedLow;
    return Math.floor(state / Math.pow(2, 48 - bits));
  };
  JavaRandom.prototype.nextInt = function (bound) {
    if (bound == null) {
      return (this._next(32) << 0);
    }
    var limit = Math.trunc(Number(bound));
    if (limit <= 0) throw new Error('bound must be positive');
    if ((limit & -limit) === limit) {
      var power = Math.round(Math.log(limit) / Math.LN2);
      return Math.floor(this._next(31) / Math.pow(2, 31 - power));
    }
    var bits;
    var value;
    do {
      bits = this._next(31);
      value = bits % limit;
    } while (bits - value + (limit - 1) > 0x7fffffff);
    return value;
  };
  JavaRandom.prototype.nextLong = function () {
    var high = this._next(32);
    var low = this._next(32);
    return high * 4294967296 + low;
  };
  JavaRandom.prototype.nextBoolean = function () {
    return this._next(1) !== 0;
  };
  JavaRandom.prototype.nextFloat = function () {
    return Math.fround(this._next(24) / 16777216);
  };
  JavaRandom.prototype.nextDouble = function () {
    var high = this._next(26);
    var low = this._next(27);
    return (high * 134217728 + low) / 9007199254740992;
  };
  JavaRandom.prototype.nextGaussian = function () {
    if (this.haveNextNextGaussian) {
      this.haveNextNextGaussian = false;
      return this.nextNextGaussian;
    }
    var v1;
    var v2;
    var s;
    do {
      v1 = 2 * this.nextDouble() - 1;
      v2 = 2 * this.nextDouble() - 1;
      s = v1 * v1 + v2 * v2;
    } while (s >= 1 || s === 0);
    var multiplier = Math.sqrt(-2 * Math.log(s) / s);
    this.nextNextGaussian = v2 * multiplier;
    this.haveNextNextGaussian = true;
    return v1 * multiplier;
  };
  JavaRandom.prototype.nextBytes = function (bytes) {
    for (var index = 0; index < bytes.length; ) {
      var random = this._next(32);
      for (var count = Math.min(bytes.length - index, 4); count-- > 0;
           random >>= 8) {
        bytes[index++] = (random & 255) > 127
          ? (random & 255) - 256
          : random & 255;
      }
    }
  };

  function JavaUUID(most, least) {
    this.hex = String(most == null ? '' : most).toLowerCase();
  }
  JavaUUID.prototype.toString = function () {
    var hex = this.hex.padStart(32, '0');
    return hex.substring(0, 8) + '-' + hex.substring(8, 12) + '-' +
      hex.substring(12, 16) + '-' + hex.substring(16, 20) + '-' +
      hex.substring(20);
  };
  JavaUUID.randomUUID = function () {
    var bytes = base64Decode(
      String(__hikerCallHost('randomBytes', [16]) || '')
    );
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    var hex = '';
    for (var index = 0; index < 16; index++) {
      var value = bytes[index] & 255;
      hex += (value < 16 ? '0' : '') + value.toString(16);
    }
    return new JavaUUID(hex, null);
  };
  JavaUUID.fromString = function (value) {
    var hex = String(value || '').replace(/-/g, '').toLowerCase();
    if (!/^[0-9a-f]{32}$/.test(hex)) {
      throw new Error('Invalid UUID string: ' + value);
    }
    return new JavaUUID(hex, null);
  };

  function JavaArrayList(values) {
    this.values = [];
    if (Array.isArray(values)) {
      this.values = values.slice();
    } else if (values && typeof values.iterator === 'function') {
      var iterator = values.iterator();
      while (iterator.hasNext()) this.values.push(iterator.next());
    }
  }
  JavaArrayList.prototype.add = function (indexOrValue, value) {
    if (arguments.length > 1) {
      this.values.splice(Number(indexOrValue) || 0, 0, value);
    } else {
      this.values.push(indexOrValue);
    }
    return arguments.length === 1;
  };
  JavaArrayList.prototype.addAll = function (values) {
    var list = Array.isArray(values) ? values : values.toArray();
    var changed = false;
    for (var index = 0; index < list.length; index++) {
      changed = this.add(list[index]) || changed;
    }
    return changed;
  };
  JavaArrayList.prototype.get = function (index) {
    var position = Number(index) || 0;
    if (position < 0 || position >= this.values.length) {
      throw new Error('IndexOutOfBoundsException: ' + position);
    }
    return this.values[position];
  };
  JavaArrayList.prototype.set = function (index, value) {
    var position = Number(index) || 0;
    var previous = this.get(position);
    this.values[position] = value;
    return previous;
  };
  JavaArrayList.prototype.remove = function (indexOrValue) {
    if (typeof indexOrValue === 'number') {
      var position = Math.trunc(indexOrValue);
      if (position < 0 || position >= this.values.length) {
        throw new Error('IndexOutOfBoundsException: ' + position);
      }
      return this.values.splice(position, 1)[0];
    }
    var index = this.indexOf(indexOrValue);
    if (index >= 0) this.values.splice(index, 1);
    return index >= 0;
  };
  JavaArrayList.prototype.indexOf = function (value) {
    for (var index = 0; index < this.values.length; index++) {
      if (JavaObjects.equals(this.values[index], value)) return index;
    }
    return -1;
  };
  JavaArrayList.prototype.contains = function (value) {
    return this.indexOf(value) >= 0;
  };
  JavaArrayList.prototype.size = function () { return this.values.length; };
  JavaArrayList.prototype.isEmpty = function () { return !this.values.length; };
  JavaArrayList.prototype.clear = function () { this.values.length = 0; };
  JavaArrayList.prototype.toArray = function () { return this.values.slice(); };
  JavaArrayList.prototype.iterator = JavaVector.prototype.iterator;
  JavaArrayList.prototype.forEach = function (callback) {
    for (var index = 0; index < this.values.length; index++) {
      callback(this.values[index]);
    }
  };

  function JavaLocalMap(initial) {
    this.values = new Map();
    if (initial) {
      var entries = typeof initial.entrySet === 'function'
        ? initial.entrySet()
        : null;
      if (entries) {
        var iterator = entries.iterator();
        while (iterator.hasNext()) {
          var entry = iterator.next();
          this.put(entry.getKey(), entry.getValue());
        }
      }
    }
  }
  JavaLocalMap.prototype.containsKey = function (key) {
    return this.values.has(key);
  };
  JavaLocalMap.prototype.containsValue = function (value) {
    var found = false;
    this.values.forEach(function (item) {
      if (JavaObjects.equals(item, value)) found = true;
    });
    return found;
  };
  JavaLocalMap.prototype.get = function (key) {
    return this.values.has(key) ? this.values.get(key) : null;
  };
  JavaLocalMap.prototype.getOrDefault = function (key, fallback) {
    return this.values.has(key) ? this.values.get(key) : fallback;
  };
  JavaLocalMap.prototype.put = function (key, value) {
    var had = this.values.has(key);
    var previous = had ? this.values.get(key) : null;
    this.values.set(key, value);
    return previous;
  };
  JavaLocalMap.prototype.putIfAbsent = function (key, value) {
    var previous = this.get(key);
    if (previous == null) this.values.set(key, value);
    return previous;
  };
  JavaLocalMap.prototype.remove = function (key) {
    var previous = this.get(key);
    this.values.delete(key);
    return previous;
  };
  JavaLocalMap.prototype.size = function () { return this.values.size; };
  JavaLocalMap.prototype.isEmpty = function () { return this.values.size === 0; };
  JavaLocalMap.prototype.clear = function () { this.values.clear(); };
  JavaLocalMap.prototype.keySet = function () {
    var output = [];
    this.values.forEach(function (_, key) { output.push(key); });
    output.iterator = function () {
      var index = 0;
      return {
        hasNext: function () { return index < output.length; },
        next: function () { return output[index++]; },
      };
    };
    return output;
  };
  JavaLocalMap.prototype.values = function () {
    var output = [];
    this.values.forEach(function (value) { output.push(value); });
    output.iterator = function () {
      var index = 0;
      return {
        hasNext: function () { return index < output.length; },
        next: function () { return output[index++]; },
      };
    };
    return output;
  };
  JavaLocalMap.prototype.entrySet = function () {
    var output = [];
    this.values.forEach(function (value, key) {
      output.push(new JavaMapEntry(key, value));
    });
    output.iterator = function () {
      var index = 0;
      return {
        hasNext: function () { return index < output.length; },
        next: function () { return output[index++]; },
      };
    };
    return output;
  };
  JavaLocalMap.prototype.forEach = function (callback) {
    this.values.forEach(function (value, key) { callback(key, value); });
  };

  var JavaObjects = {
    equals: function (left, right) {
      if (left === right) return true;
      if (left == null || right == null) return false;
      if (typeof left.equals === 'function') return left.equals(right) === true;
      return String(left) === String(right);
    },
    isNull: function (value) { return value == null; },
    nonNull: function (value) { return value != null; },
    requireNonNull: function (value, message) {
      if (value == null) throw new Error(message || 'NullPointerException');
      return value;
    },
    toString: function (value) { return value == null ? 'null' : String(value); },
  };

  var JavaCollections = {
    reverse: function (list) {
      var values = list && list.values ? list.values : list;
      if (Array.isArray(values)) values.reverse();
    },
    sort: function (list, comparator) {
      var values = list && list.values ? list.values : list;
      values.sort(function (left, right) {
        if (typeof comparator === 'function') return Number(comparator(left, right));
        if (left && typeof left.compareTo === 'function') {
          return Number(left.compareTo(right));
        }
        return String(left).localeCompare(String(right));
      });
    },
    swap: function (list, first, second) {
      var values = list && list.values ? list.values : list;
      var temporary = values[first];
      values[first] = values[second];
      values[second] = temporary;
    },
    emptyList: function () { return new JavaArrayList(); },
    singletonList: function (value) { return new JavaArrayList([value]); },
  };

  var ByteOrder = {
    BIG_ENDIAN: { toString: function () { return 'BIG_ENDIAN'; } },
    LITTLE_ENDIAN: { toString: function () { return 'LITTLE_ENDIAN'; } },
  };
  function JavaByteBuffer(bytes, offset, length) {
    this._bytes = signedBytes(bytes || []);
    this._capacity = this._bytes.length;
    this._position = offset || 0;
    this._limit = offset == null
      ? this._capacity
      : this._position + (length == null ? this._capacity - this._position : length);
    this._mark = -1;
    this._order = ByteOrder.BIG_ENDIAN;
  }
  JavaByteBuffer.allocate = function (capacity) {
    var size = Math.max(0, Number(capacity) || 0);
    return new JavaByteBuffer(new Array(size).fill(0));
  };
  JavaByteBuffer.allocateDirect = JavaByteBuffer.allocate;
  JavaByteBuffer.wrap = function (bytes, offset, length) {
    var start = offset == null ? 0 : Number(offset) || 0;
    var count = length == null ? bytes.length - start : Number(length) || 0;
    return new JavaByteBuffer(bytes, start, count);
  };
  JavaByteBuffer.prototype._checkIndex = function (index, width) {
    var size = width || 1;
    if (index < this._position || index + size > this._limit) {
      throw new Error('IndexOutOfBoundsException');
    }
  };
  JavaByteBuffer.prototype.array = function () { return this._bytes; };
  JavaByteBuffer.prototype.arrayOffset = function () { return 0; };
  JavaByteBuffer.prototype.hasArray = function () { return true; };
  JavaByteBuffer.prototype.isReadOnly = function () { return false; };
  JavaByteBuffer.prototype.capacity = function () { return this._capacity; };
  JavaByteBuffer.prototype.position = function (value) {
    if (arguments.length === 0) return this._position;
    var next = Number(value) || 0;
    if (next < 0 || next > this._limit) {
      throw new Error('IllegalArgumentException: position');
    }
    this._position = next;
    if (next < this._mark) this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.limit = function (value) {
    if (arguments.length === 0) return this._limit;
    var next = Number(value) || 0;
    if (next < 0 || next > this._capacity) {
      throw new Error('IllegalArgumentException: limit');
    }
    this._limit = next;
    if (this._position > next) this._position = next;
    if (this._mark > next) this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.remaining = function () {
    return this._limit - this._position;
  };
  JavaByteBuffer.prototype.hasRemaining = function () {
    return this._position < this._limit;
  };
  JavaByteBuffer.prototype.mark = function () {
    this._mark = this._position;
    return this;
  };
  JavaByteBuffer.prototype.reset = function () {
    if (this._mark < 0) throw new Error('InvalidMarkException');
    this._position = this._mark;
    return this;
  };
  JavaByteBuffer.prototype.clear = function () {
    this._position = 0;
    this._limit = this._capacity;
    this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.flip = function () {
    this._limit = this._position;
    this._position = 0;
    this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.rewind = function () {
    this._position = 0;
    this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.compact = function () {
    var remaining = this.remaining();
    for (var index = 0; index < remaining; index++) {
      this._bytes[index] = this._bytes[this._position + index];
    }
    this._position = remaining;
    this._limit = this._capacity;
    this._mark = -1;
    return this;
  };
  JavaByteBuffer.prototype.order = function (value) {
    if (arguments.length) {
      this._order = value;
      return this;
    }
    return this._order;
  };
  JavaByteBuffer.prototype.duplicate = function () {
    var copy = new JavaByteBuffer(this._bytes);
    copy._position = this._position;
    copy._limit = this._limit;
    copy._mark = this._mark;
    copy._order = this._order;
    return copy;
  };
  JavaByteBuffer.prototype.slice = function () {
    var copy = JavaByteBuffer.wrap(
      this._bytes.slice(this._position, this._limit)
    );
    copy._order = this._order;
    return copy;
  };
  JavaByteBuffer.prototype.get = function (indexOrBuffer, offset, length) {
    if (Array.isArray(indexOrBuffer)) {
      var targetOffset = Number(offset) || 0;
      var count = length == null
        ? Math.min(indexOrBuffer.length - targetOffset, this.remaining())
        : Number(length);
      this._checkIndex(this._position, count);
      for (var index = 0; index < count; index++) {
        indexOrBuffer[targetOffset + index] = this._bytes[this._position++];
      }
      return this;
    }
    var position = indexOrBuffer == null ? this._position : Number(indexOrBuffer) || 0;
    if (indexOrBuffer == null) {
      this._checkIndex(position, 1);
      this._position++;
    } else if (position < 0 || position + 1 > this._limit) {
      throw new Error('IndexOutOfBoundsException');
    }
    return this._bytes[position];
  };
  JavaByteBuffer.prototype.put = function (first, second, third) {
    if (Array.isArray(first)) {
      var sourceOffset = Number(second) || 0;
      var count = third == null ? first.length - sourceOffset : Number(third);
      this._checkIndex(this._position, count);
      for (var index = 0; index < count; index++) {
        this._bytes[this._position++] =
          toBytes([first[sourceOffset + index]])[0] > 127
            ? toBytes([first[sourceOffset + index]])[0] - 256
            : toBytes([first[sourceOffset + index]])[0];
      }
      return this;
    }
    if (arguments.length > 1) {
      var absolute = Number(first) || 0;
      if (absolute < 0 || absolute >= this._limit) {
        throw new Error('IndexOutOfBoundsException');
      }
      this._bytes[absolute] = signedBytes([second])[0];
      return this;
    }
    this._checkIndex(this._position, 1);
    this._bytes[this._position++] = signedBytes([first])[0];
    return this;
  };
  JavaByteBuffer.prototype._readUnsigned = function (width, little, advance) {
    this._checkIndex(this._position, width);
    var value = 0;
    for (var index = 0; index < width; index++) {
      var position = little
        ? this._position + width - 1 - index
        : this._position + index;
      value = value * 256 + (this._bytes[position] & 255);
    }
    if (advance !== false) this._position += width;
    return value;
  };
  JavaByteBuffer.prototype._write = function (value, width, little) {
    this._checkIndex(this._position, width);
    var modulus = Math.pow(2, width * 8);
    var unsigned = Number(value) % modulus;
    if (unsigned < 0) unsigned += modulus;
    for (var index = 0; index < width; index++) {
      var byteValue = unsigned % 256;
      unsigned = Math.floor(unsigned / 256);
      var position = little ? this._position + index : this._position + width - 1 - index;
      this._bytes[position] = byteValue > 127 ? byteValue - 256 : byteValue;
    }
    this._position += width;
    return this;
  };
  JavaByteBuffer.prototype.getShort = function () {
    var value = Number(this._readUnsigned(2, this._order === ByteOrder.LITTLE_ENDIAN));
    return value > 32767 ? value - 65536 : value;
  };
  JavaByteBuffer.prototype.getInt = function () {
    var value = this._readUnsigned(4, this._order === ByteOrder.LITTLE_ENDIAN);
    return value >= 2147483648 ? value - 4294967296 : value;
  };
  JavaByteBuffer.prototype.getLong = function () {
    var value = this._readUnsigned(8, this._order === ByteOrder.LITTLE_ENDIAN);
    return value >= 9223372036854775808 ? value - 18446744073709551616 : value;
  };
  JavaByteBuffer.prototype.getFloat = function () {
    this._checkIndex(this._position, 4);
    var bytes = new Uint8Array(4);
    for (var index = 0; index < 4; index++) {
      bytes[index] = this._bytes[this._position + index] & 255;
    }
    this._position += 4;
    return new DataView(bytes.buffer).getFloat32(
      0,
      this._order === ByteOrder.LITTLE_ENDIAN
    );
  };
  JavaByteBuffer.prototype.getDouble = function () {
    this._checkIndex(this._position, 8);
    var bytes = new Uint8Array(8);
    for (var index = 0; index < 8; index++) {
      bytes[index] = this._bytes[this._position + index] & 255;
    }
    this._position += 8;
    return new DataView(bytes.buffer).getFloat64(
      0,
      this._order === ByteOrder.LITTLE_ENDIAN
    );
  };
  JavaByteBuffer.prototype.putShort = function (value) {
    return this._write(value, 2, this._order === ByteOrder.LITTLE_ENDIAN);
  };
  JavaByteBuffer.prototype.putInt = function (value) {
    return this._write(value, 4, this._order === ByteOrder.LITTLE_ENDIAN);
  };
  JavaByteBuffer.prototype.putLong = function (value) {
    return this._write(value, 8, this._order === ByteOrder.LITTLE_ENDIAN);
  };
  JavaByteBuffer.prototype.putFloat = function (value) {
    this._checkIndex(this._position, 4);
    var buffer = new ArrayBuffer(4);
    new DataView(buffer).setFloat32(
      0,
      Number(value),
      this._order === ByteOrder.LITTLE_ENDIAN
    );
    var bytes = new Uint8Array(buffer);
    for (var index = 0; index < 4; index++) {
      var byteValue = bytes[index];
      this._bytes[this._position++] = byteValue > 127 ? byteValue - 256 : byteValue;
    }
    return this;
  };
  JavaByteBuffer.prototype.putDouble = function (value) {
    this._checkIndex(this._position, 8);
    var buffer = new ArrayBuffer(8);
    new DataView(buffer).setFloat64(
      0,
      Number(value),
      this._order === ByteOrder.LITTLE_ENDIAN
    );
    var bytes = new Uint8Array(buffer);
    for (var index = 0; index < 8; index++) {
      var byteValue = bytes[index];
      this._bytes[this._position++] = byteValue > 127 ? byteValue - 256 : byteValue;
    }
    return this;
  };

  function JavaImporter() {
    var scope = {};
    function importNamespace(namespace) {
      if (namespace == null) return scope;
      if (typeof namespace === 'function' && namespace.name) {
        scope[namespace.name] = namespace;
      }
      Object.keys(namespace).forEach(function (key) {
        scope[key] = namespace[key];
      });
      return scope;
    }
    for (var index = 0; index < arguments.length; index++) {
      importNamespace(arguments[index]);
    }
    scope.importPackage = importNamespace;
    scope.importClass = importNamespace;
    return scope;
  }

  var javaNamespace = global.java || {};
  javaNamespace.lang = javaNamespace.lang || {};
  javaNamespace.lang.String = JavaString;
  javaNamespace.lang.StringBuilder = JavaStringBuilder;
  javaNamespace.lang.Integer = JavaInteger;
  javaNamespace.lang.Long = JavaLong;
  javaNamespace.lang.Double = JavaDouble;
  javaNamespace.lang.Boolean = JavaBoolean;
  javaNamespace.lang.System =
    javaNamespace.lang.System || { currentTimeMillis: Date.now };
  if (typeof javaNamespace.lang.System.identityHashCode !== 'function') {
    var identityValues = [];
    var identityNext = 1;
    javaNamespace.lang.System.identityHashCode = function (value) {
      if (value == null) return 0;
      for (var index = 0; index < identityValues.length; index++) {
        if (identityValues[index].value === value) {
          return identityValues[index].id;
        }
      }
      var id = identityNext++;
      identityValues.push({ value: value, id: id });
      return id;
    };
  }
  if (typeof javaNamespace.lang.System.arraycopy !== 'function') {
    // JYS/MINO 的 ECDH 握手用 Arrays + System.arraycopy 拼装 32/65 字节
    // 密钥与请求体。按 Java 语义处理重叠复制，并保留有符号 byte 数值。
    javaNamespace.lang.System.arraycopy = function (
      source,
      sourceOffset,
      destination,
      destinationOffset,
      length
    ) {
      if (source == null || destination == null) {
        throw new TypeError('System.arraycopy: array is null');
      }
      var sourceStart = Number(sourceOffset);
      var destinationStart = Number(destinationOffset);
      var count = Number(length);
      if (
        sourceStart < 0 ||
        destinationStart < 0 ||
        count < 0 ||
        sourceStart + count > source.length ||
        destinationStart + count > destination.length
      ) {
        throw new RangeError('System.arraycopy: index out of bounds');
      }
      var values = Array.prototype.slice.call(
        source,
        sourceStart,
        sourceStart + count
      );
      for (var index = 0; index < values.length; index++) {
        destination[destinationStart + index] = values[index];
      }
    };
  }
  javaNamespace.lang.Byte = { TYPE: 'byte' };
  javaNamespace.lang.reflect = {
    Array: {
      newInstance: function (_, length) {
        return new Array(Number(length) || 0).fill(0);
      },
    },
  };
  javaNamespace.io = {
    ByteArrayInputStream: InputStream,
    ByteArrayOutputStream: ByteArrayOutputStream,
    FileOutputStream: FileOutputStream,
    File: HikerFile,
  };
  javaNamespace.nio = {
    charset: {
      StandardCharsets: {
        UTF_8: { name: function () { return 'UTF-8'; } },
        US_ASCII: { name: function () { return 'US-ASCII'; } },
        ISO_8859_1: { name: function () { return 'ISO-8859-1'; } },
      },
      Charset: {
        forName: function (name) {
          return { name: function () { return String(name || 'UTF-8'); } };
        },
      },
    },
    ByteBuffer: JavaByteBuffer,
    ByteOrder: ByteOrder,
    file: {
      Paths: {
        get: function () {
          var parts = Array.prototype.slice.call(arguments);
          var value = parts.length ? String(parts[0]) : '';
          for (var index = 1; index < parts.length; index++) {
            value = value.replace(/[\\\/]+$/, '') + '/' + String(parts[index]);
          }
          return new HikerPath(value);
        },
      },
      Files: HikerFiles,
      StandardCopyOption: {
        REPLACE_EXISTING: 'REPLACE_EXISTING',
        COPY_ATTRIBUTES: 'COPY_ATTRIBUTES',
        ATOMIC_MOVE: 'ATOMIC_MOVE',
      },
      StandardOpenOption: {
        READ: 'READ',
        WRITE: 'WRITE',
        APPEND: 'APPEND',
        TRUNCATE_EXISTING: 'TRUNCATE_EXISTING',
        CREATE: 'CREATE',
        CREATE_NEW: 'CREATE_NEW',
        DELETE_ON_CLOSE: 'DELETE_ON_CLOSE',
        SPARSE: 'SPARSE',
        SYNC: 'SYNC',
        DSYNC: 'DSYNC',
      },
    },
  };
  javaNamespace.net = {
    URL: function (value) {
      return {
        openConnection: function () {
          return new URLConnection(value);
        },
      };
    },
    URLEncoder: {
      encode: function (value) {
        return encodeURIComponent(String(value == null ? '' : value));
      },
    },
    URLDecoder: {
      decode: function (value) {
        return decodeURIComponent(String(value == null ? '' : value));
      },
    },
  };
  javaNamespace.security = {
    Signature: Signature,
    MessageDigest: {
      getInstance: function (algorithm) {
        return new MessageDigest(algorithm);
      },
    },
    KeyPairGenerator: KeyPairGenerator,
    AlgorithmParameters: AlgorithmParameters,
    KeyFactory: {
      getInstance: function () {
        return new KeyFactory();
      },
    },
    SecureRandom: SecureRandom,
    spec: {
      X509EncodedKeySpec: X509EncodedKeySpec,
      PKCS8EncodedKeySpec: PKCS8EncodedKeySpec,
      ECGenParameterSpec: ECGenParameterSpec,
      ECParameterSpec: ECParameterSpec,
      ECPoint: ECPoint,
      ECPublicKeySpec: ECPublicKeySpec,
    },
  };
  javaNamespace.math = {
    BigInteger: BigInteger,
  };
  javaNamespace.util = {
    Base64: {
      getDecoder: function () {
        return {
          decode: function (value) {
            return javaBase64Decode(value, false);
          },
        };
      },
      getUrlDecoder: function () {
        return {
          decode: function (value) {
            return javaBase64Decode(value, true);
          },
        };
      },
      getEncoder: function () {
        return {
          encodeToString: function (value) {
            return javaBase64Encode(value, false);
          },
          withoutPadding: function () {
            return {
              encodeToString: function (value) {
                return javaBase64Encode(value, false).replace(/=+$/, '');
              },
            };
          },
        };
      },
      getUrlEncoder: function () {
        return {
          encodeToString: function (value) {
            return javaBase64Encode(value, true);
          },
          withoutPadding: function () {
            return {
              encodeToString: function (value) {
                return javaBase64Encode(value, true).replace(/=+$/, '');
              },
            };
          },
        };
      },
    },
    Arrays: {
      copyOf: function (value, newLength) {
        var source = signedBytes(value);
        var length = Math.max(0, Number(newLength) || 0);
        var output = new Array(length).fill(0);
        for (var index = 0; index < Math.min(length, source.length); index++) {
          output[index] = source[index];
        }
        return output;
      },
      copyOfRange: function (value, start, end) {
        var source = signedBytes(value);
        var from = Math.max(0, Number(start) || 0);
        var to = Math.max(from, Number(end) || 0);
        var output = new Array(Math.max(0, to - from)).fill(0);
        for (var index = from; index < Math.min(to, source.length); index++) {
          output[index - from] = source[index];
        }
        return output;
      },
      equals: function (left, right) {
        if (!left || !right || left.length !== right.length) return false;
        var a = signedBytes(left);
        var b = signedBytes(right);
        for (var index = 0; index < a.length; index++) {
          if (a[index] !== b[index]) return false;
        }
        return true;
      },
      fill: function (value, fillValue) {
        for (var index = 0; index < value.length; index++) {
          value[index] = fillValue;
        }
      },
      toString: function (value) {
        return '[' + signedBytes(value).join(', ') + ']';
      },
    },
    Date: Date,
    Vector: JavaVector,
    Random: JavaRandom,
    UUID: JavaUUID,
    ArrayList: JavaArrayList,
    HashMap: JavaLocalMap,
    LinkedHashMap: JavaLocalMap,
    Objects: JavaObjects,
    Collections: JavaCollections,
    zip: {
      GZIPInputStream: GZIPInputStream,
      GZIPOutputStream: GZIPOutputStream,
      InflaterInputStream: InflaterInputStream,
      DeflaterInputStream: DeflaterInputStream,
      DeflaterOutputStream: DeflaterOutputStream,
      Deflater: Deflater,
    },
  };
  function padNumber(value, width) {
    return String(value).padStart(width, '0');
  }
  function SimpleDateFormat(pattern) {
    this.pattern = String(pattern == null ? '' : pattern);
  }
  SimpleDateFormat.prototype.format = function (value) {
    var date = value instanceof Date
      ? value
      : new Date(value && value.getTime ? value.getTime() : Number(value));
    var tokens = {
      yyyy: String(date.getFullYear()),
      MM: padNumber(date.getMonth() + 1, 2),
      dd: padNumber(date.getDate(), 2),
      HH: padNumber(date.getHours(), 2),
      hh: padNumber(date.getHours() % 12 || 12, 2),
      mm: padNumber(date.getMinutes(), 2),
      ss: padNumber(date.getSeconds(), 2),
      SSS: padNumber(date.getMilliseconds(), 3),
      M: String(date.getMonth() + 1),
      d: String(date.getDate()),
      H: String(date.getHours()),
      h: String(date.getHours() % 12 || 12),
      m: String(date.getMinutes()),
      s: String(date.getSeconds()),
    };
    return this.pattern.replace(
      /yyyy|SSS|MM|dd|HH|hh|mm|ss|M|d|H|h|m|s/g,
      function (token) {
        return tokens[token];
      },
    );
  };
  SimpleDateFormat.prototype.parse = function (value) {
    var parsed = Date.parse(String(value == null ? '' : value));
    return Number.isNaN(parsed) ? null : new Date(parsed);
  };
  javaNamespace.text = {
    SimpleDateFormat: SimpleDateFormat,
  };
  function hikerThreadSleep(milliseconds) {
    var duration = Number(milliseconds) || 0;
    if (duration <= 0) return;
    var deadline = Date.now() + duration;
    while (Date.now() < deadline) {}
  }
  javaNamespace.lang.Thread = {
    sleep: hikerThreadSleep,
    currentThread: function () {
      return { sleep: hikerThreadSleep };
    },
  };
  global.java = javaNamespace;
  global.javax = global.javax || {};
  global.javax.crypto = {
    Cipher: Cipher,
    KeyAgreement: KeyAgreement,
    Mac: HikerMacFactory,
    spec: {
      SecretKeySpec: SecretKeySpec,
      IvParameterSpec: IvParameterSpec,
      GCMParameterSpec: GCMParameterSpec,
    },
  };
  global.android = global.android || {};
  global.android.graphics = global.android.graphics || {};
  // 聚阅等规则会在模块顶层读取 android.graphics.Bitmap/BitmapFactory。
  // 源影没有 Android Bitmap（桌面端尤其如此），但相关函数本身都用
  // try/catch 回退原始图片；提供可加载的类型壳，避免整套页面因顶层取属性
  // 直接报 "cannot read property 'Bitmap' of undefined"。
  global.android.graphics.Bitmap = global.android.graphics.Bitmap || {
    Config: { ARGB_8888: 1 },
    CompressFormat: { JPEG: 0, PNG: 1 },
    createBitmap: function () { return null; },
  };
  global.android.graphics.BitmapFactory =
    global.android.graphics.BitmapFactory || {
      Options: function Options() {
        this.inSampleSize = 1;
        this.inPreferredConfig = 1;
      },
      decodeStream: function () { return null; },
    };
  global.android.graphics.Canvas =
    global.android.graphics.Canvas || function Canvas() {};
  global.android.graphics.Paint =
    global.android.graphics.Paint || function Paint() {};
  global.android.graphics.ColorMatrix =
    global.android.graphics.ColorMatrix || function ColorMatrix() {};
  global.android.graphics.ColorMatrixColorFilter =
    global.android.graphics.ColorMatrixColorFilter ||
    function ColorMatrixColorFilter() {};
  global.android.content = global.android.content || {};
  global.android.content.res = global.android.content.res || {};
  global.android.content.res.Configuration =
    global.android.content.res.Configuration || {
      UI_MODE_NIGHT_MASK: 0x30,
      UI_MODE_NIGHT_NO: 0x10,
      UI_MODE_NIGHT_YES: 0x20,
    };
  global.android.net = global.android.net || {};
  global.android.net.Uri = {
    parse: function (value) {
      var text = String(value == null ? '' : value);
      return {
        toString: function () {
          return text;
        },
        getPath: function () {
          if (text.indexOf('file://') === 0) {
            return decodeURIComponent(text.substring('file://'.length));
          }
          if (text.indexOf('hiker://files') === 0) {
            return text.substring('hiker://files'.length) || '/';
          }
          return text;
        },
      };
    },
    fromFile: function (file) {
      var value = file && file.getAbsolutePath
        ? file.getAbsolutePath()
        : String(file || '');
      return global.android.net.Uri.parse('file://' + value);
    },
  };
  global.android.util = global.android.util || {};
  global.android.util.Base64 = {
    DEFAULT: 0,
    NO_PADDING: 1,
    NO_WRAP: 2,
    CRLF: 4,
    URL_SAFE: 8,
    NO_CLOSE: 16,
    decode: function (value, flags) {
      var mode = Number(flags) || 0;
      var clean = String(value == null ? '' : value).replace(/\s+/g, '');
      return javaBase64Decode(clean, (mode & 8) !== 0);
    },
    encodeToString: function (value, flags) {
      var mode = Number(flags) || 0;
      var encoded = javaBase64Encode(value, (mode & 8) !== 0);
      if (mode & 1) encoded = encoded.replace(/=+$/, '');
      if (!(mode & 2) && encoded.length > 76) {
        var separator = (mode & 4) ? '\r\n' : '\n';
        var lines = [];
        for (var index = 0; index < encoded.length; index += 76) {
          lines.push(encoded.substring(index, index + 76));
        }
        encoded = lines.join(separator);
      }
      return encoded;
    },
  };
  global.JavaImporter = global.JavaImporter || JavaImporter;
  global.importPackage = global.importPackage || function () {};
  global.importClass = global.importClass || function () {};
  global._globalMap = global._globalMap || new JavaHashMap();

  function HikerScannedMediaItem(value) {
    value = value || {};
    this.value = value;
    this.children = Array.isArray(value.children)
      ? value.children.map(function (item) {
          return new HikerScannedMediaItem(item);
        })
      : [];
  }
  HikerScannedMediaItem.prototype.getTitle = function () {
    return String(this.value.title || '');
  };
  HikerScannedMediaItem.prototype.getPath = function () {
    return String(this.value.path || '');
  };
  HikerScannedMediaItem.prototype.getSize = function () {
    return String(this.value.size || '');
  };
  HikerScannedMediaItem.prototype.getType = function () {
    return String(this.value.type || '');
  };
  HikerScannedMediaItem.prototype.getChildren = function () {
    return this.children;
  };
  HikerScannedMediaItem.prototype.getLrc = function () {
    return String(this.value.lrc || '');
  };
  HikerScannedMediaItem.prototype.getPic = function () {
    return String(this.value.pic || '');
  };
  function loadScannedMedia(kind) {
    var folders = __hikerCallHost('scanMediaFiles', [String(kind || 'music')]);
    if (!Array.isArray(folders)) return [];
    return folders.map(function (folder) {
      return new HikerScannedMediaItem(folder);
    });
  }

  global.com = global.com || {};
  global.com.example = global.com.example || {};
  global.com.example.hikerview = global.com.example.hikerview || {};
  global.com.example.hikerview.ui = global.com.example.hikerview.ui || {};
  global.com.example.hikerview.ui.setting =
    global.com.example.hikerview.ui.setting || {};
  global.com.example.hikerview.ui.setting.file =
    global.com.example.hikerview.ui.setting.file || {};
  global.com.example.hikerview.ui.setting.file.FileScannerKt = {
    loadMusicFiles: function () {
      return loadScannedMedia('music');
    },
    loadVideoFiles: function () {
      return loadScannedMedia('video');
    },
  };
  global.com.example.hikerview.utils =
    global.com.example.hikerview.utils || {};
  global.com.example.hikerview.utils.FileUtil = HikerFileUtil;
  global.Packages = global.Packages || {};
  global.Packages.java = javaNamespace;
  global.Packages.javax = global.javax;
  global.Packages.com = global.com;
  global.Packages.android = global.android;
  bouncyCryptoConfig();
  global.Packages.org = global.org;
  var hostClass = {
    getDeclaredField: function () {
      return { setAccessible: function () {}, get: function () { return null; } };
    },
    getMethod: function () {
      return { setAccessible: function () {}, invoke: function () { return null; } };
    },
    getSuperclass: function () {
      return null;
    },
  };
  var hostActivity = {
    getClass: function () {
      return hostClass;
    },
    runOnUiThread: function () {
      return true;
    },
    isFinishing: function () {
      return false;
    },
    isDestroyed: function () {
      return false;
    },
    getResources: function () {
      return {
        getConfiguration: function () {
          return { uiMode: 0x10 };
        },
        getDisplayMetrics: function () {
          return { density: 1, widthPixels: 360, heightPixels: 720 };
        },
      };
    },
  };
  global.getCurrentActivity = function () {
    return hostActivity;
  };
})(globalThis);
