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
  });

  final List<HikerHomeDynamicEvaluation> entries;
  final String? error;
  final List<String> warnings;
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
    return HikerHomeDynamicBatchResult(
      entries: List<HikerHomeDynamicEvaluation>.unmodifiable(entries),
      warnings: result.warnings,
    );
  }

  String _buildBatchScript(
    HikerHomeTheme theme,
    List<HikerHomeDynamicTask> tasks,
  ) {
    final settings = <String, Object?>{
      for (final definition in HikerHomeTheme.settingDefinitions)
        definition.key: theme.valueOfSetting(definition.key),
    };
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
var settings = {
  get: function(key) { return __homeSettings[key]; },
  getV: function(key) { return __homeSettings[key]; },
  set: function(key, value) { __homeSettings[key] = value; },
  has: function(key) { return Object.prototype.hasOwnProperty.call(__homeSettings, key); },
  getJson: function() { return __homeSettings; }
};
var topPic = __homeSettings.topPic || 'hiker://images/logo';
var avatarPic = __homeSettings.avatarPic || '';
var myVariables = __homeSettings.myVariables || '';
var hitokotoSwitch = !!__homeSettings.hitokotoSwitch;
var logoType = __homeSettings.logoType || 'pic_1_card';
var maxHomeCount = Number(__homeSettings.maxHomeCount) || 12;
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
  modify: function() {},
  get_group: function(index, groupIndex) {
    var group = __homeModules[groupIndex];
    return group && Array.isArray(group.list) ? group.list[index] : undefined;
  },
  modify_group: function() {}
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
__hikerOutput.result = {data: __themeBatch};
__hikerOutput.resultSet = true;
''';
  }

  String _prepareCode(HikerHomeTheme theme, String source) {
    var code = _sanitizeScript(source);
    for (final definition in HikerHomeTheme.settingDefinitions) {
      final value = theme.valueOfSetting(definition.key)?.toString() ?? '';
      code = code.replaceAll(
        r'${'
        '${definition.key}'
        '}',
        value,
      );
    }
    code = code.replaceAll('#{Front}', '[]');
    code = code.replaceAll('#{uommonly_Used}', _commonRulesSnippet);
    code = code.replaceAll('#{top_Pic}', _topPictureSnippet);
    return code;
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
  var out = {
    pic_url: topPic,
    url: topPic,
    col_type: logoType
  };
  if (hitokotoSwitch) out.title = yiYan;
  return [out];
})()
''';
