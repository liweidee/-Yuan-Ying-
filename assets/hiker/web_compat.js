(function installHikerWebCompat(global) {
  if (global.__hikerWebCompatInstalled) return;
  global.__hikerWebCompatInstalled = true;

  function bytesOf(value) {
    if (value == null) return [];
    if (typeof ArrayBuffer !== 'undefined' && value instanceof ArrayBuffer) {
      return Array.prototype.slice.call(new Uint8Array(value));
    }
    if (typeof Uint8Array !== 'undefined' && value instanceof Uint8Array) {
      return Array.prototype.slice.call(value);
    }
    var output = [];
    for (var index = 0; index < value.length; index++) {
      output.push(Number(value[index]) & 255);
    }
    return output;
  }

  function percentBytes(bytes) {
    var output = '';
    for (var index = 0; index < bytes.length; index++) {
      output += '%' + (bytes[index] < 16 ? '0' : '') +
        bytes[index].toString(16);
    }
    return output;
  }

  function utf8Decode(bytes) {
    var output = '';
    for (var index = 0; index < bytes.length;) {
      var first = bytes[index++];
      var codePoint = first;
      if (first >= 0xc0 && first <= 0xdf) {
        codePoint = ((first & 0x1f) << 6) | (bytes[index++] & 0x3f);
      } else if (first >= 0xe0 && first <= 0xef) {
        codePoint = ((first & 0x0f) << 12) |
          ((bytes[index++] & 0x3f) << 6) |
          (bytes[index++] & 0x3f);
      } else if (first >= 0xf0 && first <= 0xf7) {
        codePoint = ((first & 0x07) << 18) |
          ((bytes[index++] & 0x3f) << 12) |
          ((bytes[index++] & 0x3f) << 6) |
          (bytes[index++] & 0x3f);
      }
      if (codePoint <= 0xffff) {
        output += String.fromCharCode(codePoint);
      } else {
        codePoint -= 0x10000;
        output += String.fromCharCode(
          0xd800 + (codePoint >> 10),
          0xdc00 + (codePoint & 0x3ff),
        );
      }
    }
    return output;
  }

  function utf8Encode(value) {
    var text = String(value == null ? '' : value);
    var output = [];
    for (var index = 0; index < text.length; index++) {
      var codePoint = text.charCodeAt(index);
      if (codePoint >= 0xd800 && codePoint <= 0xdbff &&
          index + 1 < text.length) {
        codePoint = 0x10000 +
          ((codePoint - 0xd800) << 10) +
          (text.charCodeAt(++index) - 0xdc00);
      }
      if (codePoint < 0x80) {
        output.push(codePoint);
      } else if (codePoint < 0x800) {
        output.push(0xc0 | (codePoint >> 6), 0x80 | (codePoint & 0x3f));
      } else if (codePoint < 0x10000) {
        output.push(
          0xe0 | (codePoint >> 12),
          0x80 | ((codePoint >> 6) & 0x3f),
          0x80 | (codePoint & 0x3f),
        );
      } else {
        output.push(
          0xf0 | (codePoint >> 18),
          0x80 | ((codePoint >> 12) & 0x3f),
          0x80 | ((codePoint >> 6) & 0x3f),
          0x80 | (codePoint & 0x3f),
        );
      }
    }
    return new Uint8Array(output);
  }

  function TextDecoder(label) {
    this.encoding = String(label || 'utf-8').toLowerCase();
  }
  TextDecoder.prototype.decode = function (value) {
    var bytes = bytesOf(value);
    if (this.encoding === 'gbk' ||
        this.encoding === 'gb2312' ||
        this.encoding === 'gb18030') {
      try {
        return String(__hikerCallHost(
          'decodeStr',
          [percentBytes(bytes), this.encoding],
        ));
      } catch (_) {}
    }
    return utf8Decode(bytes);
  };

  function TextEncoder() {
    this.encoding = 'utf-8';
  }
  TextEncoder.prototype.encode = function (value) {
    return utf8Encode(value);
  };
  TextEncoder.prototype.encodeInto = function (value, destination) {
    var source = utf8Encode(value);
    var count = Math.min(source.length, destination.length);
    destination.set(source.subarray(0, count));
    return { read: String(value).length, written: count };
  };

  if (typeof global.TextDecoder === 'undefined') {
    global.TextDecoder = TextDecoder;
  }
  if (typeof global.TextEncoder === 'undefined') {
    global.TextEncoder = TextEncoder;
  }

  function bytesToHex(bytes) {
    var output = '';
    for (var index = 0; index < bytes.length; index++) {
      output += bytes[index].toString(16).padStart(2, '0');
    }
    return output;
  }

  function createHash(algorithm) {
    var parts = [];
    return {
      update: function (value) {
        parts.push(String(value == null ? '' : value));
        return this;
      },
      digest: function (encoding) {
        var input = utf8Encode(parts.join(''));
        var output = base64Decode(String(__hikerCallHost(
          'digest',
          [String(algorithm || 'md5').toUpperCase(), base64Encode(input)],
        )));
        if (String(encoding || '').toLowerCase() === 'hex') {
          return bytesToHex(output);
        }
        return new Uint8Array(output);
      },
    };
  }

  if (typeof global.crypto === 'undefined') {
    global.crypto = {
      createHash: createHash,
      randomBytes: function (length) {
        var output = new Uint8Array(Number(length) || 0);
        for (var index = 0; index < output.length; index++) {
          output[index] = Math.floor(Math.random() * 256);
        }
        return output;
      },
    };
  } else if (typeof global.crypto.createHash === 'undefined') {
    global.crypto.createHash = createHash;
  }

  function URLSearchParams(input) {
    this.values = {};
    var text = String(input == null ? '' : input).replace(/^\?/, '');
    if (!text) return;
    var parts = text.split('&');
    for (var index = 0; index < parts.length; index++) {
      var pair = parts[index].split('=');
      this.append(
        decodeURIComponent(pair[0] || ''),
        decodeURIComponent(pair.slice(1).join('=') || ''),
      );
    }
  }
  URLSearchParams.prototype.append = function (key, value) {
    key = String(key);
    (this.values[key] || (this.values[key] = [])).push(String(value || ''));
  };
  URLSearchParams.prototype.get = function (key) {
    var values = this.values[String(key)];
    return values && values.length ? values[0] : null;
  };
  URLSearchParams.prototype.getAll = function (key) {
    return (this.values[String(key)] || []).slice();
  };
  URLSearchParams.prototype.has = function (key) {
    return Object.prototype.hasOwnProperty.call(this.values, String(key));
  };
  URLSearchParams.prototype.toString = function () {
    var output = [];
    for (var key in this.values) {
      for (var index = 0; index < this.values[key].length; index++) {
        output.push(
          encodeURIComponent(key) + '=' +
          encodeURIComponent(this.values[key][index]),
        );
      }
    }
    return output.join('&');
  };

  function URLCompat(value, base) {
    var raw = String(value == null ? '' : value);
    if (base && !/^[a-z][a-z0-9+.-]*:/i.test(raw)) {
      raw = String(base).replace(/[\/]+$/, '') + '/' + raw.replace(/^\/+/, '');
    }
    var match = /^([a-z][a-z0-9+.-]*:)?\/\/([^\/?#]+)([^?#]*)(\?[^#]*)?(#.*)?$/i
      .exec(raw);
    this.href = raw;
    this.protocol = match && match[1] ? match[1].toLowerCase() : '';
    this.host = match && match[2] ? match[2] : '';
    this.hostname = this.host.split(':')[0];
    this.port = this.host.indexOf(':') >= 0 ? this.host.split(':').pop() : '';
    this.pathname = match && match[3] ? match[3] : '/';
    this.search = match && match[4] ? match[4] : '';
    this.hash = match && match[5] ? match[5] : '';
    this.searchParams = new URLSearchParams(this.search);
  }
  URLCompat.prototype.toString = function () {
    return this.href;
  };
  URLCompat.prototype.toJSON = function () {
    return this.href;
  };

  if (typeof global.URLSearchParams === 'undefined') {
    global.URLSearchParams = URLSearchParams;
  }
  if (typeof global.URL === 'undefined') {
    global.URL = URLCompat;
  }

  function XMLHttpRequest() {
    this.readyState = 0;
    this.status = 0;
    this.responseText = '';
    this.response = '';
    this._headers = {};
  }
  XMLHttpRequest.prototype.open = function (method, url) {
    this._method = String(method || 'GET').toUpperCase();
    this._url = String(url || '');
    this.readyState = 1;
  };
  XMLHttpRequest.prototype.setRequestHeader = function (key, value) {
    this._headers[String(key)] = String(value);
  };
  XMLHttpRequest.prototype.getAllResponseHeaders = function () {
    var output = [];
    for (var key in this._responseHeaders) {
      output.push(key + ': ' + this._responseHeaders[key]);
    }
    return output.join('\r\n');
  };
  XMLHttpRequest.prototype.send = function (body) {
    var options = {
      method: this._method,
      headers: this._headers,
      withHeaders: true,
      withStatusCode: true,
    };
    if (body != null && String(body).length) options.body = body;
    try {
      var raw = __hikerCallHost('request', [this._url, options]);
      var parsed = raw;
      if (typeof raw === 'string' &&
          raw.charAt(0) === '{' && raw.charAt(raw.length - 1) === '}') {
        try { parsed = JSON.parse(raw); } catch (_) {}
      }
      if (parsed && typeof parsed === 'object' &&
          parsed.body !== undefined) {
        this._responseHeaders = parsed.headers || {};
        this.status = Number(parsed.statusCode || 0);
        this.responseText = String(parsed.body || '');
      } else {
        this._responseHeaders = {};
        this.status = 200;
        this.responseText = String(raw == null ? '' : raw);
      }
      this.response = this.responseText;
      this.readyState = 4;
      if (typeof this.onreadystatechange === 'function') {
        this.onreadystatechange();
      }
      if (typeof this.onload === 'function') this.onload();
    } catch (error) {
      this.status = 0;
      this.readyState = 4;
      if (typeof this.onerror === 'function') this.onerror(error);
    }
  };

  if (typeof global.XMLHttpRequest === 'undefined') {
    global.XMLHttpRequest = XMLHttpRequest;
  }
})(globalThis);
