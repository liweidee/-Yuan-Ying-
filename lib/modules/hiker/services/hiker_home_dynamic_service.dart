import 'dart:convert';

import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';

class HikerHomeDynamicTask {
  const HikerHomeDynamicTask({
    required this.module,
    required this.order,
    this.groupOrder,
    this.group,
    this.resolveFields = false,
    this.deferUrl = false,
  });

  final HikerHomeModule module;
  final int order;
  final int? groupOrder;
  final HikerHomeModule? group;
  final bool resolveFields;
  final bool deferUrl;
}

class HikerHomeDynamicEvaluation {
  const HikerHomeDynamicEvaluation({
    required this.module,
    required this.items,
    this.fields = const <String, String>{},
    this.resolveFields = false,
    this.error,
    this.elapsedMs = 0,
  });

  final HikerHomeModule module;
  final List<HikerItem> items;
  final Map<String, String> fields;
  final bool resolveFields;
  final String? error;
  final int elapsedMs;
}

class HikerHomeDynamicBatchResult {
  const HikerHomeDynamicBatchResult({
    this.entries = const <HikerHomeDynamicEvaluation>[],
    this.error,
    this.warnings = const <String>[],
    this.updatedSettings,
    this.updatedModules,
  });

  final List<HikerHomeDynamicEvaluation> entries;
  final String? error;
  final List<String> warnings;

  /// 主题脚本可能调用 `settings.set()`；原版会立即写回当前主题。
  /// 这里把最终可见设置交还渲染器持久化，隐藏的 setting/DATE 不入库。
  final Map<String, dynamic>? updatedSettings;

  /// 前置代码模块可以通过 `HikerHome.getBookmarksList().modify(...)`
  /// 修改后续元素的启停、折叠或字段。原版会写回当前主题，这里一并回传。
  final List<HikerHomeModule>? updatedModules;
}

/// 在同一个隔离 JS 运行时中按海阔 `home.js` 的顺序执行首页 `pattern=2`
/// 模块。主题常依赖前置模块声明的变量/函数，因此不能把每个模块拆到新的
/// QuickJS 实例里。
class HikerHomeDynamicService {
  HikerHomeDynamicService(HikerRuntimeService runtime) : _runtime = runtime;

  final HikerRuntimeService _runtime;

  Future<HikerExecutionResult> evaluate(
    HikerHomeTheme theme,
    HikerHomeModule module,
  ) async {
    final batch = await evaluateBatch(theme, [
      HikerHomeDynamicTask(module: module, order: 0),
    ]);
    if (batch.error != null) {
      return HikerExecutionResult(
        error: batch.error,
        warnings: batch.warnings,
      );
    }
    final entry = batch.entries.firstOrNull;
    if (entry?.error != null) {
      return HikerExecutionResult(
        error: entry!.error,
        warnings: batch.warnings,
      );
    }
    final items = entry?.items ?? const <HikerItem>[];
    return HikerExecutionResult(
      items: items,
      rawResult: <String, dynamic>{
        'data': items.map((item) => item.toJson()).toList(growable: false),
      },
      warnings: batch.warnings,
      resultSet: true,
    );
  }

  Future<HikerHomeDynamicBatchResult> evaluateBatch(
    HikerHomeTheme theme,
    List<HikerHomeDynamicTask> tasks,
  ) async {
    if (tasks.isEmpty) return const HikerHomeDynamicBatchResult();
    final rule = HikerRule(
      raw: <String, dynamic>{
        'title': '首页主题·${theme.name}',
        'url': 'hiker://empty',
        'find_rule': _buildBatchScript(theme, tasks),
        'col_type': 'text_1',
      },
    );
    final result = await _runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.home,
        url: 'hiker://empty',
      ),
    );
    if (result.error != null) {
      return HikerHomeDynamicBatchResult(
        error: result.error,
        warnings: result.warnings,
      );
    }
    final raw = result.rawResult;
    final rawEntries = raw is Map ? raw['data'] : null;
    if (rawEntries is! List) {
      return HikerHomeDynamicBatchResult(
        error: '首页主题动态模块没有返回结果',
        warnings: result.warnings,
      );
    }
    final entries = <HikerHomeDynamicEvaluation>[];
    for (final rawEntry in rawEntries) {
      if (rawEntry is! Map) continue;
      final index = int.tryParse(rawEntry['index']?.toString() ?? '');
      if (index == null || index < 0 || index >= tasks.length) continue;
      final module = tasks[index].module;
      final error = rawEntry['error']?.toString().trim() ?? '';
      entries.add(
        HikerHomeDynamicEvaluation(
          module: module,
          resolveFields: tasks[index].resolveFields,
          fields: tasks[index].resolveFields
              ? _stringMap(rawEntry['fields'])
              : const <String, String>{},
          items: error.isEmpty
              ? HikerItem.parseMany(rawEntry['items'])
              : const <HikerItem>[],
          error: error.isEmpty ? null : error,
          elapsedMs: int.tryParse(rawEntry['elapsedMs']?.toString() ?? '') ?? 0,
        ),
      );
    }
    final updatedSettings = <String, dynamic>{};
    final rawSettings = raw is Map ? raw['settings'] : null;
    if (rawSettings is Map) {
      for (final definition in HikerHomeTheme.settingDefinitions) {
        if (!definition.hidden && rawSettings.containsKey(definition.key)) {
          updatedSettings[definition.key] = rawSettings[definition.key];
        }
      }
    }
    List<HikerHomeModule>? updatedModules;
    final rawModules = raw is Map ? raw['modules'] : null;
    if (rawModules is List) {
      updatedModules = rawModules
          .whereType<Map>()
          .map(
            (module) => HikerHomeTheme.normalizeModule(
              HikerHomeModule.fromMap(module),
            ),
          )
          .toList(growable: false);
    }
    return HikerHomeDynamicBatchResult(
      entries: List<HikerHomeDynamicEvaluation>.unmodifiable(entries),
      warnings: result.warnings,
      updatedSettings: updatedSettings.isEmpty ? null : updatedSettings,
      updatedModules: updatedModules,
    );
  }

  String _buildBatchScript(
    HikerHomeTheme theme,
    List<HikerHomeDynamicTask> tasks,
  ) {
    final settings = theme.runtimeSettingValues();
    final settingMetadata = theme.runtimeSettingMetadata(settings);
    final taskData = <Map<String, Object?>>[
      for (final task in tasks)
        <String, Object?>{
          'code': _prepareCode(theme, task.module.code),
          'order': task.order,
          'groupOrder': task.groupOrder,
          'thisValue': task.module.toMap(),
          'thisGroup': task.group?.toMap(),
          'kind': task.resolveFields ? 'fields' : 'dynamic',
          'rawTitle': _sanitizeScript(task.module.title),
          'rawUrl': _sanitizeScript(task.module.url),
          'rawIcon': _sanitizeScript(task.module.icon),
          'rawDesc': _sanitizeScript(task.module.desc),
          'pattern': task.module.pattern,
          'deferUrl': task.deferUrl,
        },
    ];
    final moduleData = theme.modules
        .map((module) => module.toMap())
        .toList(growable: false);
    return '''
var __homeSettings = ${jsonEncode(settings)};
var __homeSettingMeta = ${jsonEncode(settingMetadata)};
var settings = {
  get: function(key) {
    return Object.prototype.hasOwnProperty.call(__homeSettingMeta, key)
      ? __homeSettingMeta[key].value
      : undefined;
  },
  // 883 GlobalVariables.getV(): hide !== 0 才可被 \${key} 模板读取。
  getV: function(key) {
    if (Object.prototype.hasOwnProperty.call(__homeSettingMeta, key) &&
        __homeSettingMeta[key].hide !== 0) {
      return __homeSettingMeta[key].value;
    }
    return false;
  },
  set: function(key, value) {
    if (!Object.prototype.hasOwnProperty.call(__homeSettingMeta, key)) {
      throw new Error('未定义的全局设置：' + key);
    }
    __homeSettingMeta[key].value = value;
    __homeSettings[key] = value;
  },
  has: function(key) { return Object.prototype.hasOwnProperty.call(__homeSettings, key); },
  getJson: function() { return __homeSettingMeta; }
};
var topPic = __homeSettings.topPic || 'hiker://images/logo';
var avatarPic = __homeSettings.avatarPic || '';
var myVariables = __homeSettings.myVariables || '';
var hitokotoSwitch = !!__homeSettings.hitokotoSwitch;
var logoType = __homeSettings.logoType || 'pic_1_card';
var maxHomeCount = Number(__homeSettings.maxHomeCount) || 12;
var yiYanTextSize = Number(__homeSettings.yiYanTextSize);
if (!isFinite(yiYanTextSize) || yiYanTextSize < 10 || yiYanTextSize > 48) {
  yiYanTextSize = 16;
}
var yiYanTextColor = String(__homeSettings.yiYanTextColor || '#FFFFFF');
var yiYanTextBold = __homeSettings.yiYanTextBold !== false;
var yiYanTextPosition = String(
  __homeSettings.yiYanTextPosition || 'topLeft'
);
if ([
  'topLeft', 'topCenter', 'topRight',
  'middleLeft', 'center', 'middleRight',
  'bottomLeft', 'bottomCenter', 'bottomRight'
].indexOf(yiYanTextPosition) < 0) {
  yiYanTextPosition = 'topLeft';
}
var myYiYan = String(__homeSettings.myYiYan || '');
var __yan = myYiYan.split('||');
var yiYan = __yan[Math.floor(Math.random() * __yan.length)] || '';
var collection = [];
try { collection = JSON.parse(String(fetch('hiker://collection') || '[]')); } catch (_) {}
var colPicUrl = 'hiker://images/card_bg';
for (var __i = 0; __i < collection.length; __i++) {
  if (collection[__i] && collection[__i].picUrl) {
    colPicUrl = collection[__i].picUrl;
    break;
  }
}
var logoPic = topPic || 'hiker://images/home_bg';
var rules = getLastRules(maxHomeCount);
var __homeModules = ${jsonEncode(moduleData)};
globalThis.settings = settings;
globalThis.topPic = topPic;
globalThis.avatarPic = avatarPic;
globalThis.myVariables = myVariables;
globalThis.hitokotoSwitch = hitokotoSwitch;
globalThis.logoType = logoType;
globalThis.maxHomeCount = maxHomeCount;
globalThis.yiYanTextSize = yiYanTextSize;
globalThis.yiYanTextColor = yiYanTextColor;
globalThis.yiYanTextBold = yiYanTextBold;
globalThis.yiYanTextPosition = yiYanTextPosition;
globalThis.myYiYan = myYiYan;
globalThis.yiYan = yiYan;
globalThis.collection = collection;
globalThis.colPicUrl = colPicUrl;
globalThis.logoPic = logoPic;
globalThis.rules = rules;

var bookMark = {
  getList: function() { return __homeModules; },
  getForName: function(name) {
    var wanted = String(name == null ? '' : name);
    for (var index = 0; index < __homeModules.length; index++) {
      if (String(__homeModules[index].name || '') === wanted) {
        return __homeModules[index];
      }
    }
    return undefined;
  },
  getIndex: function(name) {
    var wanted = String(name == null ? '' : name);
    for (var index = 0; index < __homeModules.length; index++) {
      if (String(__homeModules[index].name || '') === wanted) return index;
    }
    return -1;
  },
  get: function(index) { return __homeModules[index]; },
  hasName: function(name) {
    var wanted = String(name == null ? '' : name);
    for (var i = 0; i < __homeModules.length; i++) {
      var item = __homeModules[i];
      if (String(item.name || '') === wanted) return true;
      if (item.pattern === 3 && Array.isArray(item.list)) {
        for (var j = 0; j < item.list.length; j++) {
          if (String(item.list[j].name || '') === wanted) return true;
        }
      }
    }
    return false;
  },
  add: function(book) { __homeModules.push(book); },
  del: function(index) { __homeModules.splice(index, 1); },
  exchange: function(i, j) {
    var value = __homeModules[i];
    __homeModules[i] = __homeModules[j];
    __homeModules[j] = value;
  },
  move: function(i, j) {
    var value = __homeModules.splice(i, 1)[0];
    __homeModules.splice(j, 0, value);
  },
  insert: function(value, index) { __homeModules.splice(index, 0, value); },
  modify: function(index, value) { __homeModules.splice(index, 1, value); },
  getGroupName: function() {
    var names = ['#空白组#'];
    for (var i = 0; i < __homeModules.length; i++) {
      if (__homeModules[i].pattern === 3) names.push(__homeModules[i].name);
    }
    return names;
  },
  getBookGroupName: function(name) {
    var wanted = String(name == null ? '' : name);
    for (var i = 0; i < __homeModules.length; i++) {
      var group = __homeModules[i];
      if (String(group.name || '') === wanted) return '#空白组#';
      if (group.pattern === 3 && Array.isArray(group.list)) {
        for (var j = 0; j < group.list.length; j++) {
          if (String(group.list[j].name || '') === wanted) return group.name;
        }
      }
    }
    return '不存在该书签';
  },
  get_group: function(index, groupIndex) {
    var group = __homeModules[groupIndex];
    return group && Array.isArray(group.list) ? group.list[index] : undefined;
  },
  addBook_group: function(book, groupIndex) {
    var group = __homeModules[groupIndex];
    if (group && Array.isArray(group.list)) group.list.push(book);
  },
  del_group: function(index, groupIndex) {
    var group = __homeModules[groupIndex];
    if (group && Array.isArray(group.list)) group.list.splice(index, 1);
  },
  move_group: function(i, j, groupIndex) {
    var group = __homeModules[groupIndex];
    if (!group || !Array.isArray(group.list)) return;
    var value = group.list.splice(i, 1)[0];
    group.list.splice(j, 0, value);
  },
  insert_group: function(value, index, groupIndex) {
    var group = __homeModules[groupIndex];
    if (group && Array.isArray(group.list)) group.list.splice(index, 0, value);
  },
  modify_group: function(index, value, groupIndex) {
    var group = __homeModules[groupIndex];
    if (group && Array.isArray(group.list)) group.list.splice(index, 1, value);
  }
};
globalThis.bookMark = bookMark;
globalThis.HikerHome = {
  load: function() { return []; },
  getLocalfile: function() {
    return {
      getItem: function(key) {
        if (key === 'BookmarksList') return JSON.stringify(__homeModules);
        if (key === 'SettingConfig') return JSON.stringify(__homeSettings);
        return getItem(key, '');
      }
    };
  },
  getGlobalVariables: function() { return settings; },
  getBookmarksList: function() { return bookMark; },
  setVal: function(key, value) { globalThis[key] = value; },
  toast: function(value) { if (typeof toast === 'function') toast(value); }
};

function fastGrammarForText(text, rule) {
  if (!/^<.*?>@/.test(String(text))) return homeEvalString(text);
  var parts = String(text).split('@');
  if (parts[0] === '<Tab>') {
    var headers = (0, eval)(String(rule).split('@')[1]);
    var labels = (0, eval)(parts[1]);
    if (!Array.isArray(headers) || !Array.isArray(labels)) return text;
    var group = bookMark.getForName(headers[0]);
    if (!group) throw new Error('未定义该书签组：' + headers[0]);
    return group.fold_status ? labels[0] : labels[1];
  }
  if (parts[0] === '<Switch>') {
    var switchRule = String(rule).split('@');
    var range = (0, eval)('(' + switchRule[1] + ')');
    var labels = (0, eval)('(' + parts[1] + ')');
    if (!Array.isArray(range) || !Array.isArray(labels)) return text;
    var target = switchRule[2]
      ? bookMark.getForName(switchRule[2])
      : bookMark.getList()[range[0]];
    var list = switchRule[2] && target && Array.isArray(target.list)
      ? target.list
      : bookMark.getList();
    var item = list[range[0]];
    return item && item.status ? labels[0] : labels[1];
  }
  return text;
}
globalThis.fastGrammarForText = fastGrammarForText;
globalThis.fastGrammar = function(rule) { return String(rule == null ? '' : rule); };

function homeTemplate(text) {
  var value = String(text == null ? '' : text);
  var output = '';
  var offset = 0;
  while (offset < value.length) {
    var open = value.indexOf(String.fromCharCode(36) + '{', offset);
    if (open < 0) {
      output += value.substring(offset);
      break;
    }
    var end = value.indexOf('}', open + 2);
    if (end < 0) {
      output += value.substring(offset);
      break;
    }
    output += value.substring(offset, open);
    var key = value.substring(open + 2, end).trim();
    var replacement = settings.getV(key);
    output += replacement === false || replacement == null ? '' : String(replacement);
    offset = end + 1;
  }
  return output;
}

function homeEvalString(value) {
  var text = homeTemplate(value);
  var marker = text.indexOf('@js:');
  if (marker < 0) return text;
  var prefix = text.substring(0, marker);
  var expression = text.substring(marker + 4);
  return (0, eval)('var input=' + JSON.stringify(prefix) + ';' + expression);
}

function safeHomeEvalString(value) {
  try {
    return homeEvalString(value);
  } catch (_) {
    return '';
  }
}

function safeFastGrammarForText(text, rule) {
  try {
    return fastGrammarForText(text, rule);
  } catch (_) {
    return '';
  }
}

var __themeTaskDefs = ${jsonEncode(taskData)};
var __themeBatch = [];
for (var __taskIndex = 0; __taskIndex < __themeTaskDefs.length; __taskIndex++) {
  var __task = __themeTaskDefs[__taskIndex];
  globalThis.order = __task.order;
  globalThis.This = __task.thisValue;
  if (__task.groupOrder == null) {
    globalThis.order_Group = void 0;
    globalThis.This_Group = void 0;
  } else {
    globalThis.order_Group = __task.groupOrder;
    globalThis.This_Group = __task.thisGroup;
  }
  __hikerOutput.result = null;
  __hikerOutput.resultSet = false;
  __hikerOutput.preData = null;
  __hikerOutput.error = null;
  var __returned = void 0;
  var __items = [];
  var __fields = {};
  var __moduleError = null;
  var __taskStartedAt = Date.now();
  try {
    if (__task.kind === 'fields') {
      if (__task.pattern === 1) {
        __fields = {
          title: safeFastGrammarForText(__task.rawTitle, __task.rawUrl),
          url: fastGrammar(__task.rawUrl),
          icon: safeHomeEvalString(__task.rawIcon),
          desc: safeHomeEvalString(__task.rawDesc)
        };
      } else {
        __fields = {
          title: safeHomeEvalString(__task.rawTitle),
          url: __task.deferUrl ? '' : safeHomeEvalString(__task.rawUrl),
          icon: safeHomeEvalString(__task.rawIcon),
          desc: safeHomeEvalString(__task.rawDesc)
        };
      }
      __themeBatch.push({
        index: __taskIndex,
        kind: 'fields',
        fields: __fields,
        items: [],
        error: null,
        elapsedMs: Date.now() - __taskStartedAt
      });
      continue;
    }
    try {
      __returned = (0, eval)(__task.code);
    } catch (__evalError) {
      var __evalMessage = String(__evalError).toLowerCase();
      if (__evalMessage.indexOf('return') >= 0 &&
          (__evalMessage.indexOf('not in function') >= 0 ||
           __evalMessage.indexOf('outside of function') >= 0 ||
           __evalMessage.indexOf('return statement') >= 0)) {
        __returned = new Function(__task.code).call(globalThis);
      } else if (
          __evalMessage.indexOf('invalid redefinition') >= 0 ||
          __evalMessage.indexOf('redeclaration') >= 0 ||
          __evalMessage.indexOf('lexical declarations') >= 0 ||
          __evalMessage.indexOf('already been declared') >= 0) {
        __returned = (0, eval)(__hikerCallHost('prepareLegacyDeclaration', [__task.code]));
      } else {
        throw __evalError;
      }
    }
    if (Array.isArray(__returned)) {
      __items = __returned;
    } else if (__returned && Array.isArray(__returned.data)) {
      __items = __returned.data;
    } else if (__hikerOutput.resultSet) {
      var __packed = __hikerOutput.result;
      if (Array.isArray(__packed)) {
        __items = __packed;
      } else if (__packed && Array.isArray(__packed.data)) {
        __items = __packed.data;
      }
    }
    if (__hikerOutput.error) __moduleError = String(__hikerOutput.error);
  } catch (__error) {
    __moduleError = String(__error);
    if (__error && __error.stack) {
      __moduleError += '\\n' + String(__error.stack);
    }
  }
  __themeBatch.push({
    index: __taskIndex,
    kind: 'dynamic',
    items: __items,
    error: __moduleError,
    elapsedMs: Date.now() - __taskStartedAt
  });
}
globalThis.order_Group = void 0;
globalThis.This_Group = void 0;
__hikerOutput.error = null;
__hikerOutput.result = {
  data: __themeBatch,
  settings: __homeSettings,
  modules: __homeModules
};
__hikerOutput.resultSet = true;
''';
  }

  String _prepareCode(HikerHomeTheme theme, String source) {
    var code = _sanitizeScript(source);
    // 原版 setCode = template(templateCode(code))：先展开 built_in，
    // 再一次性替换当前主题的 ${key} 常量。
    code = code.replaceAll('#{Front}', '[]');
    code = code.replaceAll('#{uommonly_Used}', _commonRulesSnippet);
    code = code.replaceAll('#{top_Pic}', _topPictureSnippet);
    return theme.renderTemplate(code);
  }

  /// Rhino 会把零宽空格等字符当作不可见空白；QuickJS 会报 unexpected
  /// character，导致整张主题卡消失。保留 emoji 所需的 ZWJ，只清理无语义字符。
  static String _sanitizeScript(String source) {
    return source
        .replaceAll('\u200B', '')
        .replaceAll('\u2060', '')
        .replaceAll('\uFEFF', '');
  }

  static Map<String, String> _stringMap(Object? value) {
    if (value is! Map) return const <String, String>{};
    return <String, String>{
      for (final entry in value.entries)
        entry.key.toString(): entry.value?.toString() ?? '',
    };
  }
}

const _commonRulesSnippet = r'''
(function(){
  var out = [];
  for (var i = 0; i < rules.length; i++) {
    out.push({
      title: rules[i].title,
      url: 'hiker://home@' + rules[i].title,
      col_type: 'text_3'
    });
  }
  return out;
})()
''';

const _topPictureSnippet = r'''
(function(){
  function colorValue(value) {
    var text = String(value == null ? '' : value).trim().toLowerCase();
    if (text === 'white') text = '#ffffff';
    if (text === 'black') text = '#000000';
    if (text === 'red') text = '#ff0000';
    var match = /^#([0-9a-f]{6}|[0-9a-f]{8})$/.exec(text);
    if (!match) return 4294967295;
    var hex = match[1];
    if (hex.length === 6) hex = 'ff' + hex;
    return parseInt(hex, 16) >>> 0;
  }
  var out = {
    pic_url: topPic,
    url: topPic,
    col_type: logoType,
    // 0 表示不模糊；官方 top_Pic 模板使用清晰封面，需要模糊的主题
    // 应在其代码模块中自行返回 desc(0-25)。
    desc: '0',
    extra: {
      textSize: yiYanTextSize,
      tc: colorValue(yiYanTextColor),
      textBold: yiYanTextBold,
      textAlign: yiYanTextPosition
    }
  };
  if (hitokotoSwitch) out.title = yiYan;
  return [out];
})()
''';
