(function installHikerE4XShim(global) {
  if (global.__hikerE4XInstalled) return;
  global.__hikerE4XInstalled = true;

  function decodeXmlText(value) {
    return String(value == null ? '' : value)
      .replace(/&#x([0-9a-f]+);/gi, function (_, code) {
        return String.fromCodePoint(parseInt(code, 16));
      })
      .replace(/&#([0-9]+);/g, function (_, code) {
        return String.fromCharCode(parseInt(code, 10));
      })
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'")
      .replace(/&amp;/g, '&');
  }

  function parseAttributes(source) {
    var attributes = {};
    var pattern = /([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*("([^"]*)"|'([^']*)')/g;
    var match;
    while ((match = pattern.exec(source)) !== null) {
      attributes[match[1]] = decodeXmlText(
        match[3] !== undefined ? match[3] : match[4],
      );
    }
    return attributes;
  }

  function XMLNode(name, attributes) {
    this.name = name;
    this.attributes = attributes || {};
    this.children = [];
    this.textParts = [];
    this.parent = null;
  }

  XMLNode.prototype.text = function () {
    return this.children.length
      ? this.children.map(function (child) {
          return child.text();
        }).join('')
      : this.textParts.join('');
  };

  XMLNode.prototype.toString = function () {
    return this.text();
  };

  XMLNode.prototype.attribute = function (name) {
    return this.attributes[String(name)] || '';
  };

  XMLNode.prototype.childNodes = function (name) {
    var wanted = name == null ? '' : String(name);
    var result = [];
    for (var index = 0; index < this.children.length; index++) {
      var child = this.children[index];
      if (!wanted || child.name === wanted) result.push(child);
    }
    return new XMLList(result);
  };

  XMLNode.prototype.get = function (name) {
    return this.childNodes(name);
  };

  XMLNode.prototype[Symbol.iterator] = function () {
    return this.children[Symbol.iterator]();
  };

  function XMLList(items) {
    this.items = Array.isArray(items) ? items : [];
  }

  XMLList.prototype.toString = function () {
    return this.items.length ? this.items[0].toString() : '';
  };

  XMLList.prototype.attribute = function (name) {
    if (!this.items.length) return '';
    return this.items[0].attribute(name);
  };

  XMLList.prototype.get = function (name) {
    var values = [];
    for (var index = 0; index < this.items.length; index++) {
      var child = this.items[index].get(name);
      values = values.concat(child.items);
    }
    return new XMLList(values);
  };

  XMLList.prototype[Symbol.iterator] = function () {
    return this.items[Symbol.iterator]();
  };

  function proxyValue(value, name) {
    if (value instanceof XMLNode) return value.get(name);
    if (value instanceof XMLList) return value.get(name);
    return new XMLList([]);
  }

  function asList(value) {
    return value instanceof XMLList ? value : new XMLList(value ? [value] : []);
  }

  function makeListProxy(list) {
    if (typeof Proxy !== 'function') return list;
    return new Proxy(list, {
      get: function (target, key) {
        if (key === 'length') return target.items.length;
        if (key === 'items') return target.items;
        if (key === 'toString') return target.toString.bind(target);
        if (key === 'attribute') return target.attribute.bind(target);
        if (key === 'get') return target.get.bind(target);
        if (key === Symbol.iterator) return target[Symbol.iterator].bind(target);
        if (typeof key === 'string' && /^\d+$/.test(key)) {
          return target.items[Number(key)];
        }
        if (typeof key === 'string') {
          return makeListProxy(target.get(key));
        }
        return target[key];
      },
    });
  }

  function makeNodeProxy(node) {
    if (typeof Proxy !== 'function') return node;
    return new Proxy(node, {
      get: function (target, key) {
        if (key === 'attributes') return target.attributes;
        if (key === 'children') return target.children;
        if (key === 'text') return target.text.bind(target);
        if (key === 'toString') return target.toString.bind(target);
        if (key === 'attribute') return target.attribute.bind(target);
        if (key === 'get') return target.get.bind(target);
        if (key === Symbol.iterator) return target[Symbol.iterator].bind(target);
        if (typeof key === 'string') return makeListProxy(target.get(key));
        return target[key];
      },
    });
  }

  function parseXML(source) {
    var text = String(source == null ? '' : source);
    var root = new XMLNode('#document', {});
    var stack = [root];
    var cursor = 0;
    var pattern = /<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<!\[CDATA\[([\s\S]*?)\]\]>|<\/\s*([A-Za-z_:][-A-Za-z0-9_:.]*)\s*>|<\s*([A-Za-z_:][-A-Za-z0-9_:.]*)([^>]*?)(\/?)\s*>|([^<]+)/g;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      var token = match[0];
      if (match[1] !== undefined) {
        stack[stack.length - 1].textParts.push(match[1]);
        continue;
      }
      if (match[2] !== undefined) {
        if (stack.length > 1) stack.pop();
        continue;
      }
      if (match[3] !== undefined) {
        var node = new XMLNode(match[3], parseAttributes(match[4] || ''));
        node.parent = stack[stack.length - 1];
        stack[stack.length - 1].children.push(node);
        if (!match[5]) stack.push(node);
        continue;
      }
      if (match[6] !== undefined) {
        stack[stack.length - 1].textParts.push(decodeXmlText(match[6]));
      } else if (token.charAt(0) !== '<') {
        stack[stack.length - 1].textParts.push(decodeXmlText(token));
      }
      cursor += token.length;
    }
    var rootNodes = root.children;
    if (!rootNodes.length) return new XMLNode('#empty', {});
    var first = rootNodes[0];
    first.parent = null;
    return first;
  }

  function XML(value) {
    var node = value instanceof XMLNode ? value : parseXML(value);
    // E4X callers use `new XML(source).childName` directly. Returning a
    // proxy makes dynamic element names (for example `.list.video`) work
    // without predeclaring every possible XML tag on the prototype.
    return makeNodeProxy(node);
  }

  XML.ignoreWhitespace = true;
  XML.prototype.toString = function () {
    return '';
  };
  XML.prototype.attribute = function (name) {
    return '';
  };
  XML.prototype.get = function (name) {
    return new XMLList([]);
  };

  function wrap(value) {
    if (value instanceof XMLNode) return makeNodeProxy(value);
    if (value instanceof XMLList) return makeListProxy(value);
    return value;
  }

  global.__hikerE4XValues = function (value) {
    if (value instanceof XMLList) {
      return value.items.map(function (item) {
        return item instanceof XMLNode ? makeNodeProxy(item) : item;
      });
    }
    if (value instanceof XMLNode) return [makeNodeProxy(value)];
    if (value == null) return [];
    if (Array.isArray(value)) return value;
    if (typeof value[Symbol.iterator] === 'function') {
      return Array.prototype.slice.call(value);
    }
    return [value];
  };
  global.XML = global.XML || XML;
  global.XMLList = global.XMLList || XMLList;
  global.__hikerE4XWrap = wrap;
  global.__hikerE4XParse = function (value) {
    return wrap(parseXML(value));
  };
})(globalThis);
