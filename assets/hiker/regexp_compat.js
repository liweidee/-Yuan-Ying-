(function installHikerRegExpCompat(global) {
  if (!global.RegExp || !global.RegExp.prototype) return;
  var regexp = global.RegExp;
  var nativeExec = regexp.prototype.exec;
  if (typeof nativeExec !== 'function') return;

  function defineStatic(name, value) {
    try {
      Object.defineProperty(regexp, name, {
        value: value,
        writable: true,
        configurable: true,
        enumerable: false
      });
    } catch (_) {
      try { regexp[name] = value; } catch (_) {}
    }
  }

  function sync(input, match) {
    if (!match) return;
    var start = Number(match.index) || 0;
    var matched = match[0] == null ? '' : String(match[0]);
    defineStatic('input', String(input));
    defineStatic('$_', String(input));
    defineStatic('lastMatch', matched);
    defineStatic('$&', matched);
    defineStatic('leftContext', String(input).substring(0, start));
    defineStatic('$`', String(input).substring(0, start));
    defineStatic('rightContext', String(input).substring(start + matched.length));
    defineStatic("$'", String(input).substring(start + matched.length));
    var lastParen = '';
    for (var index = 1; index <= 9; index++) {
      var value = match[index] == null ? '' : String(match[index]);
      defineStatic('$' + index, value);
      if (match[index] != null) lastParen = value;
    }
    defineStatic('lastParen', lastParen);
    defineStatic('$+', lastParen);
  }

  function wrappedExec(input) {
    var text = String(input);
    var match = nativeExec.call(this, text);
    sync(text, match);
    return match;
  }

  // 部分规则使用 regex.test(text) 后直接读取 RegExp.$1，不接收返回数组。
  function wrappedTest(input) {
    var text = String(input);
    var match = nativeExec.call(this, text);
    sync(text, match);
    return match !== null;
  }

  try {
    Object.defineProperty(regexp.prototype, 'exec', {
      value: wrappedExec,
      writable: true,
      configurable: true,
      enumerable: false
    });
    Object.defineProperty(regexp.prototype, 'test', {
      value: wrappedTest,
      writable: true,
      configurable: true,
      enumerable: false
    });
  } catch (_) {
    regexp.prototype.exec = wrappedExec;
    regexp.prototype.test = wrappedTest;
  }
}) (globalThis);
