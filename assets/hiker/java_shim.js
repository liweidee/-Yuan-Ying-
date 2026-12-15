(function installHikerJavaShim(global) {
  if (global.__hikerJavaShimInstalled) return;
  global.__hikerJavaShimInstalled = true;

  function toBytes(value) {
    if (value == null) return [];
    if (typeof value === 'string') return utf8Encode(value);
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

  function base64Decode(value) {
    var text = String(value == null ? '' : value)
      .replace(/[^A-Za-z0-9+/=]/g, '');
    var output = [];
    for (var index = 0; index < text.length; index += 4) {
      var a = base64Chars.indexOf(text.charAt(index));
      var b = base64Chars.indexOf(text.charAt(index + 1));
      var c = base64Chars.indexOf(text.charAt(index + 2));
      var d = base64Chars.indexOf(text.charAt(index + 3));
      var number =
        (a << 18) |
        (b << 12) |
        ((c < 0 ? 0 : c) << 6) |
        (d < 0 ? 0 : d);
      output.push((number >> 16) & 255);
      if (c >= 0) output.push((number >> 8) & 255);
      if (d >= 0) output.push(number & 255);
    }
    return signedBytes(output);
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
  ByteArrayOutputStream.prototype.toByteArray = function () {
    var output = [];
    for (var index = 0; index < this.parts.length; index++) {
      output = output.concat(this.parts[index]);
    }
    return signedBytes(output);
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
  }
  OutputStream.prototype.write = ByteArrayOutputStream.prototype.write;
  OutputStream.prototype.flush = function () {};
  OutputStream.prototype.close = function () {};
  OutputStream.prototype.toByteArray = function () {
    var output = [];
    for (var index = 0; index < this.parts.length; index++) {
      output = output.concat(this.parts[index]);
    }
    return signedBytes(output);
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
  }
  function KeyFactory() {}
  KeyFactory.prototype.generatePublic = function (spec) {
    return { x509Base64: base64Encode(spec.bytes) };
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
  CipherInstance.prototype.doFinal = function (value) {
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

  var Cipher = function () {};
  Cipher.ENCRYPT_MODE = 1;
  Cipher.DECRYPT_MODE = 2;
  Cipher.getInstance = function (value) {
    return new CipherInstance(value);
  };

  function SecureRandom() {}
  SecureRandom.prototype.nextBytes = function (bytes) {
    for (var index = 0; index < bytes.length; index++) {
      var value = Math.floor(Math.random() * 256);
      bytes[index] = value > 127 ? value - 256 : value;
    }
  };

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
    return String(hikerFileInfo(this.value).path || this.value);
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
  javaNamespace.lang.Integer = JavaInteger;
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
  javaNamespace.lang.Byte = { TYPE: 'byte' };
  javaNamespace.lang.reflect = {
    Array: {
      newInstance: function (_, length) {
        return new Array(Number(length) || 0).fill(0);
      },
    },
  };
  javaNamespace.io = {
    ByteArrayOutputStream: ByteArrayOutputStream,
    File: HikerFile,
  };
  javaNamespace.nio = {
    ByteBuffer: {
      allocate: function (length) {
        return {
          array: function () {
            return new Array(Number(length) || 0).fill(0);
          },
        };
      },
    },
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
    MessageDigest: {
      getInstance: function (algorithm) {
        return new MessageDigest(algorithm);
      },
    },
    KeyFactory: {
      getInstance: function () {
        return new KeyFactory();
      },
    },
    SecureRandom: SecureRandom,
    spec: {
      X509EncodedKeySpec: X509EncodedKeySpec,
    },
  };
  javaNamespace.util = {
    Arrays: {
      copyOfRange: function (value, start, end) {
        return toBytes(value).slice(Number(start), Number(end));
      },
    },
    Date: Date,
    Vector: JavaVector,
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
    spec: {
      SecretKeySpec: SecretKeySpec,
      IvParameterSpec: IvParameterSpec,
      GCMParameterSpec: GCMParameterSpec,
    },
  };
  global.android = global.android || {};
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
    NO_WRAP: 2,
    decode: function (value) {
      return base64Decode(value);
    },
    encodeToString: function (value) {
      return base64Encode(value);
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
