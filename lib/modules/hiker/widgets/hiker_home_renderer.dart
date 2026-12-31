import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:json5/json5.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_dynamic_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_top_page_progress.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

typedef HikerHomeModuleEvaluator =
    Future<List<HikerItem>> Function(
      HikerHomeTheme theme,
      HikerHomeModule module,
    );

/// 解码简单 `@js` 字符串表达式中的 JavaScript 转义。
///
/// 首页快速求值不走 JS 引擎，因此 `\<`、`\/` 这类合法的 NonEscapeCharacter
/// 必须按 JavaScript 规则还原为字符本身；否则 HTML 标签前会残留反斜杠，
/// 在解析 `<small>` 后恰好表现为“我的收藏”和数量之间多出一个 `\`。
@visibleForTesting
String hikerDecodeSimpleJsLiteral(String value) {
  final escapes = RegExp(
    r'''\\(u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|x[0-9a-fA-F]{2}|[\s\S])''',
  );
  return value.replaceAllMapped(escapes, (match) {
    final token = match.group(1)!;
    if (token.startsWith('u{')) {
      final codePoint = int.tryParse(
        token.substring(2, token.length - 1),
        radix: 16,
      );
      return codePoint == null
          ? match.group(0)!
          : String.fromCharCode(codePoint);
    }
    if (token.startsWith('u') && token.length == 5) {
      final codeUnit = int.tryParse(token.substring(1), radix: 16);
      return codeUnit == null ? match.group(0)! : String.fromCharCode(codeUnit);
    }
    if (token.startsWith('x') && token.length == 3) {
      final codeUnit = int.tryParse(token.substring(1), radix: 16);
      return codeUnit == null ? match.group(0)! : String.fromCharCode(codeUnit);
    }
    return switch (token) {
      'n' => '\n',
      'r' => '\r',
      't' => '\t',
      'b' => '\b',
      'f' => '\f',
      'v' => '\v',
      '0' => '\u0000',
      _ => token,
    };
  });
}

/// 解析 883 主题字段中的 `${常量}`，包含隐藏的内置 setting/DATE。
@visibleForTesting
String hikerResolveHomeTemplate(HikerHomeTheme theme, String source) {
  return theme.renderTemplate(source);
}

class _HomeModuleLoadResult {
  const _HomeModuleLoadResult({
    required this.module,
    this.items = const <HikerItem>[],
    this.fields = const <String, String>{},
    this.resolveFields = false,
    this.error,
  });

  final HikerHomeModule module;
  final List<HikerItem> items;
  final Map<String, String> fields;
  final bool resolveFields;
  final String? error;
}

class HikerHomeRenderer extends StatefulWidget {
  const HikerHomeRenderer({
    super.key,
    required this.theme,
    required this.ruleStore,
    required this.activityStore,
    required this.onOpenItem,
    required this.onOpenUrl,
    this.moduleEvaluator,
    this.onThemeChanged,
    this.runtime,
    this.qjsPluginStateProvider,
  });

  final HikerHomeTheme theme;
  final HikerRuleStore ruleStore;
  final HikerContentActivityStore activityStore;
  final Future<void> Function(HikerItem item) onOpenItem;
  final Future<void> Function(String url) onOpenUrl;
  final HikerHomeModuleEvaluator? moduleEvaluator;
  final Future<void> Function(HikerHomeTheme theme)? onThemeChanged;
  final HikerRuntimeService? runtime;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;

  @override
  State<HikerHomeRenderer> createState() => _HikerHomeRendererState();
}

class _HikerHomeRendererState extends State<HikerHomeRenderer> {
  late HikerRuntimeService _runtime;
  late HikerHomeDynamicService _dynamicService;
  final Map<HikerHomeModule, List<HikerItem>> _dynamicItems = {};
  final Map<HikerHomeModule, Map<String, String>> _resolvedFields = {};
  final Map<HikerHomeModule, String> _homeScriptErrors = {};
  final Set<HikerHomeModule> _loadingModules = {};
  final Map<String, Future<void> Function()> _fastActions = {};
  int _generation = 0;
  QjsPluginState? _qjsBlockedState;

  HikerHomeTheme get theme => widget.theme;
  HikerRuleStore get ruleStore => widget.ruleStore;
  HikerContentActivityStore get activityStore => widget.activityStore;
  Future<void> Function(HikerItem item) get onOpenItem => widget.onOpenItem;
  Future<void> Function(String url) get onOpenUrl => widget.onOpenUrl;

  @override
  void initState() {
    super.initState();
    _runtime =
        widget.runtime ??
        HikerRuntimeService(
          widget.ruleStore,
          activityStore: widget.activityStore,
        );
    _runtime.qjsPluginStateProvider = widget.qjsPluginStateProvider;
    _dynamicService = HikerHomeDynamicService(_runtime);
    _scheduleDynamicModules();
  }

  @override
  void didUpdateWidget(covariant HikerHomeRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.theme != widget.theme ||
        oldWidget.runtime != widget.runtime ||
        oldWidget.ruleStore != widget.ruleStore ||
        oldWidget.activityStore != widget.activityStore) {
      _generation++;
      if (oldWidget.runtime != widget.runtime) {
        _runtime =
            widget.runtime ??
            HikerRuntimeService(
              widget.ruleStore,
              activityStore: widget.activityStore,
            );
        _dynamicService = HikerHomeDynamicService(_runtime);
      }
      _runtime.qjsPluginStateProvider = widget.qjsPluginStateProvider;
      _dynamicItems.clear();
      _resolvedFields.clear();
      _homeScriptErrors.clear();
      _loadingModules.clear();
      _qjsBlockedState = null;
      _scheduleDynamicModules();
    }
  }

  void _scheduleDynamicModules() {
    final generation = _generation;
    if (widget.moduleEvaluator == null && _runtime.requiresQjsPlugin) {
      final state = _runtime.qjsPluginState;
      if (state != QjsPluginState.ready) {
        _qjsBlockedState = state;
        _loadingModules.clear();
        return;
      }
    }
    _qjsBlockedState = null;
    final tasks = _collectDynamicTasks();
    if (tasks.isEmpty) return;
    final modules = tasks.map((task) => task.module).toList(growable: false);
    _loadingModules.addAll(modules);
    final Future<List<_HomeModuleLoadResult>> pending =
        widget.moduleEvaluator == null
        ? _loadDynamicBatch(tasks)
        : Future.wait<_HomeModuleLoadResult>([
            for (final task in tasks) _loadDynamicModule(task.module),
          ]);
    unawaited(
      pending.then((results) {
        if (!mounted || generation != _generation) return;
        // 海阔首页不会把慢模块逐块“蹦”出来：等本轮全部动态模块完成，
        // 一次性替换列表，静态模块和动态/错误结果同帧出现。
        setState(() {
          for (final result in results) {
            if (result.error != null) {
              _homeScriptErrors[result.module] = result.error!;
            } else if (result.resolveFields) {
              _resolvedFields[result.module] = result.fields;
            } else {
              _dynamicItems[result.module] = result.items;
            }
          }
          _loadingModules.removeAll(modules);
        });
      }),
    );
  }

  List<HikerHomeDynamicTask> _collectDynamicTasks() {
    final tasks = <HikerHomeDynamicTask>[];
    bool shouldEvaluateDynamic(HikerHomeModule module) {
      return module.status &&
          module.pattern == 2 &&
          !module.usesRecentRules &&
          _tryLiteralModuleItems(module).isEmpty;
    }

    bool shouldResolveFields(HikerHomeModule module) {
      if (widget.moduleEvaluator != null || !module.status) return false;
      if (module.pattern != 0 && module.pattern != 1) return false;
      final titleNeedsJs = _fieldRequiresJs(module.title);
      final iconNeedsJs = _fieldRequiresJs(module.icon);
      final descNeedsJs = _fieldRequiresJs(module.desc);
      final urlNeedsJs = _fieldRequiresJs(module.url);
      return titleNeedsJs || urlNeedsJs || descNeedsJs || iconNeedsJs;
    }

    void addTask(
      HikerHomeModule module, {
      required int order,
      int? groupOrder,
      HikerHomeModule? group,
    }) {
      if (shouldEvaluateDynamic(module)) {
        tasks.add(
          HikerHomeDynamicTask(
            module: module,
            order: order,
            groupOrder: groupOrder,
            group: group,
          ),
        );
      } else if (shouldResolveFields(module)) {
        tasks.add(
          HikerHomeDynamicTask(
            module: module,
            order: order,
            groupOrder: groupOrder,
            group: group,
            resolveFields: true,
          ),
        );
      }
    }

    for (var index = 0; index < theme.modules.length; index++) {
      final module = theme.modules[index];
      if (!module.status) continue;
      if (!HikerHomeTheme.isGroup(module)) {
        addTask(module, order: index);
        continue;
      }
      if (!module.foldStatus) continue;
      for (
        var childIndex = 0;
        childIndex < module.children.length;
        childIndex++
      ) {
        final child = module.children[childIndex];
        if (!child.status) continue;
        addTask(
          child,
          order: childIndex,
          groupOrder: index,
          group: module,
        );
      }
    }
    return tasks;
  }

  bool _fieldRequiresJs(String source) {
    final value = source.trim();
    if (!value.startsWith('@js:')) return false;
    final expression = value.substring('@js:'.length).trim();
    if (expression.startsWith('title:') || expression.startsWith('col_type:')) {
      return false;
    }
    final simple = expression
        .replaceAll('collection.length', '0')
        .replaceAll('getRuleCount()', '0')
        .replaceAll(RegExp(r'^[\s()+]+|[\s()+]+$'), '');
    final hasComplexToken =
        simple.contains('.') ||
        simple.contains('[') ||
        simple.contains('(') ||
        simple.contains(':');
    if (hasComplexToken) return true;
    final withoutQuoted = simple.replaceAll(
      RegExp(r'''(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')'''),
      '',
    );
    return RegExp(
          r'\b[A-Za-z_$][A-Za-z0-9_$]*\b',
        )
        .allMatches(withoutQuoted)
        .any(
          (match) => !const {'true', 'false', 'null', 'undefined'}.contains(
            match.group(0),
          ),
        );
  }

  bool _fillsDefaultIconRow(HikerHomeModule module) {
    if (theme.id != HikerHomeTheme.defaultThemeId) return false;
    final type = module.type.trim();
    return type == 'icon_5' || type == 'icon_5_no_crop';
  }

  Future<List<_HomeModuleLoadResult>> _loadDynamicBatch(
    List<HikerHomeDynamicTask> tasks,
  ) async {
    final batch = await _dynamicService.evaluateBatch(widget.theme, tasks);
    if (batch.error != null) {
      return [
        for (final task in tasks)
          _loadResultForError(
            task,
            batch.error!,
          ),
      ];
    }
    await _persistScriptThemeState(batch.updatedSettings, batch.updatedModules);
    final byModule = <HikerHomeModule, HikerHomeDynamicEvaluation>{
      for (final entry in batch.entries) entry.module: entry,
    };
    for (final entry in batch.entries) {
      if (entry.elapsedMs >= 300) {
        debugPrint(
          '[Hiker][home] 模块「${entry.module.name}」耗时 ${entry.elapsedMs}ms',
        );
      }
    }
    return [
      for (final task in tasks)
        if (byModule[task.module] case final entry?)
          entry.error == null
              ? _HomeModuleLoadResult(
                  module: task.module,
                  items: entry.items,
                  fields: entry.fields,
                  resolveFields: task.resolveFields,
                )
              : _loadResultForError(task, entry.error!)
        else
          _loadResultForError(
            task,
            '首页主题模块没有返回结果',
          ),
    ];
  }

  _HomeModuleLoadResult _loadResultForError(
    HikerHomeDynamicTask task,
    String error,
  ) {
    // 883 home.js 的 loadbook 会捕获单个模块异常，并生成可见的
    // “出错[...]”元素。首页不能把超时或断网模块静默隐藏，否则用户既看不到
    // 一言模块，也得不到任何失败原因。
    return _HomeModuleLoadResult(
      module: task.module,
      resolveFields: task.resolveFields,
      error: error,
    );
  }

  Future<void> _openQjsPluginCenter() async {
    final state = _qjsBlockedState;
    if (state == null) return;
    await openHikerQjsPluginCenter(state);
    if (!mounted || !_runtime.isQjsPluginReady) return;
    _retryAfterQjsBlocked();
  }

  void _retryAfterQjsBlocked() {
    final state = _runtime.qjsPluginState;
    if (state != QjsPluginState.ready) {
      setState(() => _qjsBlockedState = state);
      return;
    }
    _qjsBlockedState = null;
    _retryDynamicModules();
  }

  void _retryDynamicModules() {
    if (!mounted) return;
    _generation++;
    _dynamicItems.clear();
    _resolvedFields.clear();
    _homeScriptErrors.clear();
    _loadingModules.clear();
    _scheduleDynamicModules();
    setState(() {});
  }

  Future<void> _persistScriptThemeState(
    Map<String, dynamic>? settingUpdates,
    List<HikerHomeModule>? moduleUpdates,
  ) async {
    final callback = widget.onThemeChanged;
    if (callback == null) return;
    var candidate = theme;
    var changed = false;
    if (settingUpdates != null && settingUpdates.isNotEmpty) {
      candidate = candidate.copyWith(
        settings: <String, dynamic>{
          ...candidate.settings,
          ...settingUpdates,
        },
      );
      for (final definition in HikerHomeTheme.settingDefinitions) {
        if (definition.hidden || !settingUpdates.containsKey(definition.key)) {
          continue;
        }
        if (theme.valueOfSetting(definition.key) !=
            candidate.valueOfSetting(definition.key)) {
          changed = true;
          break;
        }
      }
    }
    if (moduleUpdates != null) {
      bool differs(Iterable<HikerHomeModule> modules) {
        return jsonEncode(
              modules.map((module) => module.toMap()).toList(growable: false),
            ) !=
            jsonEncode(
              moduleUpdates
                  .map((module) => module.toMap())
                  .toList(growable: false),
            );
      }

      if (differs(theme.modules)) {
        candidate = candidate.copyWith(
          modules: List<HikerHomeModule>.unmodifiable(moduleUpdates),
        );
        changed = true;
      }
    }
    if (!changed) return;
    await callback(candidate.copyWith(updatedAt: DateTime.now()));
  }

  Future<_HomeModuleLoadResult> _loadDynamicModule(
    HikerHomeModule module,
  ) async {
    try {
      final items = await widget.moduleEvaluator!(widget.theme, module);
      return _HomeModuleLoadResult(module: module, items: items);
    } catch (error) {
      return _loadResultForError(
        HikerHomeDynamicTask(module: module, order: 0),
        error.toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final qjsBlocked = _qjsBlockedState;
    if (qjsBlocked != null) {
      return HikerQjsPluginBlockedView(
        state: qjsBlocked,
        onOpenPluginCenter: () => unawaited(_openQjsPluginCenter()),
        onRetry: _retryAfterQjsBlocked,
      );
    }
    if (_loadingModules.isNotEmpty) {
      return const Stack(
        key: ValueKey('hiker-home-module-batch-loading'),
        children: [
          SizedBox.expand(),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: HikerTopPageProgress(),
          ),
        ],
      );
    }
    final items = buildItems();
    if (items.isEmpty) {
      return const Center(child: Text('当前主题没有可用模块'));
    }
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.only(bottom: HikerPageInsets.scrollBottom(context)),
        child: HikerListRenderer(
          items: items,
          onOpen: (item) {
            final actionId = item.raw['_hikerFastActionId'];
            final action = actionId is String ? _fastActions[actionId] : null;
            unawaited(action == null ? onOpenItem(item) : action());
          },
          onInput: (_, _) {},
          onLoadMore: () {},
          onLongAction: (_, _) {},
          onOpenUrl: onOpenUrl,
          onWebPlayback: (_) async {},
          onWebRule: (_) async {},
        ),
      ),
    );
  }

  List<HikerItem> buildItems() {
    _fastActions.clear();
    final result = <HikerItem>[];
    var unsupported = 0;
    for (final module in theme.modules) {
      for (final item in module.flattenEnabled()) {
        if (_homeScriptErrors[item] case final error?) {
          final actionId = '${item.name}:retry:${_fastActions.length}';
          _fastActions[actionId] = () async => _retryDynamicModules();
          result.add(
            _moduleErrorItem(
              item,
              error,
              actionId: actionId,
            ),
          );
          continue;
        }
        final fields = _resolvedFields[item];
        if (item.pattern == 2) {
          if (item.usesRecentRules) {
            result.addAll(_recentRuleItems(item));
          } else if (_dynamicItems[item] case final dynamicItems?) {
            result.addAll(dynamicItems);
          } else {
            final literalItems = _tryLiteralModuleItems(item);
            if (literalItems.isNotEmpty) {
              result.addAll(literalItems);
            }
          }
          continue;
        }
        if (item.pattern != 0 && item.pattern != 1) {
          unsupported++;
          continue;
        }
        if (item.pattern == 1) {
          final resolvedRule = fields?['url']?.trim() ?? item.url.trim();
          if (_isFastGrammarRule(resolvedRule)) {
            final fastItem = _buildResolvedFastGrammarItem(
              item,
              resolvedRule,
              fields: fields,
            );
            if (fastItem != null) {
              result.add(fastItem);
              continue;
            }
          }
          if (fields == null && item.url.trim().startsWith('<')) {
            final fastItem = _buildFastGrammarItem(item);
            if (fastItem == null) {
              unsupported++;
            } else {
              result.add(fastItem);
            }
            continue;
          }
        }
        final resolvedUrl = fields?['url'] ?? item.url;
        if (_isFastGrammarRule(resolvedUrl)) {
          final fastItem = _buildResolvedFastGrammarItem(
            item,
            resolvedUrl.trim(),
            fields: fields,
          );
          if (fastItem == null) {
            unsupported++;
          } else {
            result.add(fastItem);
          }
          continue;
        }
        final title = fields?['title'] ?? _resolve(item.title, fallback: '');
        final url = resolvedUrl;
        final icon = fields?['icon'] ?? _resolveIcon(item.icon);
        final desc = fields?['desc'] ?? _resolve(item.desc, fallback: '');
        result.add(
          HikerItem(
            raw: <String, dynamic>{
              'title': title,
              'url': url,
              'pic_url': icon,
              'desc': desc,
              'col_type': item.type.trim().isEmpty
                  ? 'icon_small_4'
                  : item.type.trim(),
              if (item.type == 'icon_1_search' && item.title.trim().isEmpty)
                'hideSearchPlaceholder': true,
              if (item.extra.isNotEmpty) 'extra': item.extra,
              if (_fillsDefaultIconRow(item)) '_hikerFillRow': true,
              '_hikerHomeThemeItem': true,
            },
          ),
        );
      }
    }
    if (unsupported > 0) {
      result.add(
        HikerItem(
          raw: <String, dynamic>{
            'title': '当前主题有 $unsupported 个动态模块暂不兼容',
            'desc': '其余静态模块和小程序功能可正常使用',
            'col_type': 'text_1',
          },
        ),
      );
    }
    return result;
  }

  HikerItem _moduleErrorItem(
    HikerHomeModule module,
    String error, {
    String? actionId,
  }) {
    return HikerItem(
      raw: <String, dynamic>{
        'title': '出错[${module.name}]',
        'desc': '$error\n点击重试',
        'col_type': 'text_1',
        '_hikerFastActionId': ?actionId,
      },
    );
  }

  bool _isFastGrammarRule(String value) {
    final normalized = value.trim();
    return normalized.startsWith('<Fold>@') ||
        normalized.startsWith('<Switch>@') ||
        normalized.startsWith('<Tab>@');
  }

  HikerItem? _buildResolvedFastGrammarItem(
    HikerHomeModule module,
    String rule, {
    Map<String, String>? fields,
  }) {
    if (!_isFastGrammarRule(rule)) return null;
    final actionId = '${module.name}:${_fastActions.length}';
    _fastActions[actionId] = () async {
      final callback = widget.onThemeChanged;
      if (callback == null) return;
      final next = _applyFastGrammarRule(rule, theme);
      if (next != null) await callback(next);
    };
    final title =
        fields?['title'] ?? _fastGrammarTitle(module) ?? module.title.trim();
    final icon = fields?['icon'] ?? _resolveIcon(module.icon);
    final desc = fields?['desc'] ?? _resolve(module.desc, fallback: '');
    return HikerItem(
      raw: <String, dynamic>{
        'title': title,
        'url': 'hiker://homeTheme/fast/$actionId',
        'pic_url': icon,
        'desc': desc,
        'col_type': module.type.trim().isEmpty ? 'text_1' : module.type.trim(),
        if (module.type == 'icon_1_search' && module.title.trim().isEmpty)
          'hideSearchPlaceholder': true,
        if (module.extra.isNotEmpty) 'extra': module.extra,
        if (_fillsDefaultIconRow(module)) '_hikerFillRow': true,
        '_hikerFastActionId': actionId,
        '_hikerHomeThemeItem': true,
      },
    );
  }

  HikerItem? _buildFastGrammarItem(HikerHomeModule module) {
    final url = module.url.trim();
    final parts = url.split('@');
    if (parts.length < 2) return null;
    if (parts.first != '<Fold>' &&
        parts.first != '<Switch>' &&
        parts.first != '<Tab>') {
      return null;
    }
    final title = _fastGrammarTitle(module) ?? module.title.trim();
    final actionId = '${module.name}:${_fastActions.length}';
    _fastActions[actionId] = () async {
      final callback = widget.onThemeChanged;
      if (callback == null) return;
      final next = _applyFastGrammar(module, theme);
      if (next != null) await callback(next);
    };
    final icon = _resolveIcon(module.icon);
    return HikerItem(
      raw: <String, dynamic>{
        'title': title,
        'url': 'hiker://homeTheme/fast/$actionId',
        'pic_url': icon,
        'desc': _resolve(module.desc, fallback: ''),
        'col_type': module.type.trim().isEmpty ? 'text_1' : module.type.trim(),
        if (_fillsDefaultIconRow(module)) '_hikerFillRow': true,
        '_hikerFastActionId': actionId,
        '_hikerHomeThemeItem': true,
      },
    );
  }

  String? _fastGrammarTitle(HikerHomeModule module) {
    final source = module.title.trim();
    if (source.startsWith('@js:col_type:')) {
      final doubleQuoted = RegExp(
        r'^@js:col_type:\s*"([^"]*)"\s*,\s*"(.*)"\s*$',
        dotAll: true,
      ).firstMatch(source);
      if (doubleQuoted != null) return doubleQuoted.group(2);
      final singleQuoted = RegExp(
        r"^@js:col_type:\s*'([^']*)'\s*,\s*'(.*)'\s*$",
        dotAll: true,
      ).firstMatch(source);
      return singleQuoted?.group(2);
    }
    final urlParts = module.url.trim().split('@');
    if (source.startsWith('<Tab>@') && urlParts.length >= 2) {
      final labels = _grammarList(source.split('@').elementAt(1));
      final rule = _grammarList(urlParts[1]);
      if (labels.length >= 2 && rule.isNotEmpty) {
        final group = theme.modules
            .where((item) => item.pattern == 3 && item.name == rule.first)
            .firstOrNull;
        return (group?.foldStatus ?? false)
            ? labels[0].toString()
            : labels[1].toString();
      }
    }
    if (source.startsWith('<Switch>@') && urlParts.length >= 2) {
      final labels = _grammarList(source.split('@').elementAt(1));
      final rule = _grammarList(urlParts[1]);
      final groupName = urlParts.length > 2
          ? _grammarScalar(urlParts[2])
          : null;
      if (labels.length >= 2 && rule.isNotEmpty) {
        final items = groupName == null || groupName.isEmpty
            ? theme.modules
            : theme.modules
                      .where(
                        (item) => item.pattern == 3 && item.name == groupName,
                      )
                      .firstOrNull
                      ?.children ??
                  const <HikerHomeModule>[];
        final index = _normalizeIndex(
          int.tryParse(rule.first.toString()) ?? 0,
          items.length,
        );
        final selected =
            index >= 0 && index < items.length && items[index].status;
        return selected ? labels[0].toString() : labels[1].toString();
      }
    }
    return null;
  }

  HikerHomeTheme? _applyFastGrammar(
    HikerHomeModule module,
    HikerHomeTheme current,
  ) {
    return _applyFastGrammarRule(module.url.trim(), current);
  }

  HikerHomeTheme? _applyFastGrammarRule(
    String ruleSource,
    HikerHomeTheme current,
  ) {
    final parts = ruleSource.trim().split('@');
    switch (parts.first) {
      case '<Fold>':
      case '<Tab>':
        if (parts.length < 2) return null;
        final rule = _grammarList(parts[1]);
        if (rule.isEmpty) return null;
        final name = rule.first.toString();
        final modules = List<HikerHomeModule>.of(current.modules);
        final index = modules.indexWhere(
          (item) => item.pattern == 3 && item.name == name,
        );
        if (index < 0) return null;
        final selected = modules[index];
        final nextFold = !selected.foldStatus;
        modules[index] = selected.copyWith(foldStatus: nextFold);
        if (parts.first == '<Tab>' && selected.mark.isNotEmpty) {
          for (var i = 0; i < modules.length; i++) {
            final group = modules[i];
            if (group.pattern == 3 &&
                group.name != selected.name &&
                group.mark == selected.mark) {
              modules[i] = group.copyWith(foldStatus: false);
            }
          }
        }
        return current.copyWith(
          modules: List<HikerHomeModule>.unmodifiable(modules),
          updatedAt: DateTime.now(),
        );
      case '<Switch>':
        if (parts.length < 2) return null;
        final range = _grammarList(parts[1]);
        if (range.length < 2) return null;
        final groupName = parts.length > 2 ? _grammarScalar(parts[2]) : null;
        final exclude = range.length > 2
            ? int.tryParse(range[2].toString())
            : null;
        final modules = List<HikerHomeModule>.of(current.modules);
        if (groupName == null || groupName.isEmpty) {
          final start = _normalizeIndex(
            int.tryParse(range[0].toString()) ?? 0,
            modules.length,
          );
          final end = _normalizeIndex(
            int.tryParse(range[1].toString()) ?? 0,
            modules.length,
          );
          if (start < 0 || end < start || end >= modules.length) return null;
          for (var i = start; i <= end; i++) {
            if (exclude != null &&
                _normalizeIndex(exclude, modules.length) == i) {
              continue;
            }
            modules[i] = modules[i].copyWith(status: !modules[i].status);
          }
        } else {
          final groupIndex = modules.indexWhere(
            (item) => item.pattern == 3 && item.name == groupName,
          );
          if (groupIndex < 0) return null;
          final group = modules[groupIndex];
          final children = List<HikerHomeModule>.of(group.children);
          final start = _normalizeIndex(
            int.tryParse(range[0].toString()) ?? 0,
            children.length,
          );
          final end = _normalizeIndex(
            int.tryParse(range[1].toString()) ?? 0,
            children.length,
          );
          if (start < 0 || end < start || end >= children.length) return null;
          for (var i = start; i <= end; i++) {
            if (exclude != null &&
                _normalizeIndex(exclude, children.length) == i) {
              continue;
            }
            children[i] = children[i].copyWith(
              status: !children[i].status,
            );
          }
          modules[groupIndex] = group.copyWith(children: children);
        }
        return current.copyWith(
          modules: List<HikerHomeModule>.unmodifiable(modules),
          updatedAt: DateTime.now(),
        );
      default:
        return null;
    }
  }

  List<dynamic> _grammarList(String source) {
    final text = source.trim();
    final start = text.indexOf('[');
    final end = text.lastIndexOf(']');
    if (start < 0 || end <= start) return const <dynamic>[];
    try {
      final value = JSON5.parse(text.substring(start, end + 1));
      return value is List ? value : const <dynamic>[];
    } on Object {
      return const <dynamic>[];
    }
  }

  String _grammarScalar(String source) {
    final value = source.trim();
    if (value.length >= 2 &&
        ((value.startsWith("'") && value.endsWith("'")) ||
            (value.startsWith('"') && value.endsWith('"')))) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  int _normalizeIndex(int value, int length) {
    return value < 0 ? length + value : value;
  }

  List<HikerItem> _recentRuleItems(HikerHomeModule module) {
    final countMatch = RegExp(
      r'getLastRules\s*\(\s*(\d+)\s*\)',
    ).firstMatch(module.code);
    final configCount = theme.settingInt('maxHomeCount', fallback: 12);
    // 源影内置的常用小程序模块直接以 getLastRules(12) 表达；
    // 设置项的优先级必须高于这个默认写法，否则 maxHomeCount 永远不生效。
    final count = configCount > 0
        ? configCount
        : int.tryParse(countMatch?.group(1) ?? '') ?? 12;
    final rules = ruleStore.recentlyUsedRules(count: count);
    return <HikerItem>[
      const HikerItem(
        raw: <String, dynamic>{
          'title': '🕒',
          'url': 'hiker://home',
          'col_type': 'scroll_button',
          '_hikerHomeThemeItem': true,
        },
      ),
      for (final rule in rules)
        HikerItem(
          raw: <String, dynamic>{
            'title': rule.displayTitle,
            'url': 'hiker://home@${Uri.encodeComponent(rule.title)}',
            'col_type': 'scroll_button',
            'pic_url': rule.icon,
            '_hikerHomeThemeItem': true,
          },
        ),
    ];
  }

  /// 部分主题的 pattern 2 实际只是返回一个 JS 对象数组，做只读解析即可复用。
  List<HikerItem> _tryLiteralModuleItems(HikerHomeModule module) {
    final code = module.code.trim();
    final start = code.indexOf('[');
    final end = code.lastIndexOf(']');
    if (start < 0 || end <= start) return const <HikerItem>[];
    try {
      final decoded = JSON5.parse(code.substring(start, end + 1));
      if (decoded is! List) return const <HikerItem>[];
      final items = <HikerItem>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final map = entry.map((key, value) => MapEntry(key.toString(), value));
        if (map['title'] == null &&
            map['url'] == null &&
            map['pic_url'] == null) {
          continue;
        }
        items.add(HikerItem(raw: {...map, '_hikerHomeThemeItem': true}));
      }
      return items;
    } on Object {
      return const <HikerItem>[];
    }
  }

  String _resolve(String source, {required String fallback}) {
    var value = source.trim();
    if (value.isEmpty) return fallback;
    value = hikerResolveHomeTemplate(theme, value);
    if (!value.startsWith('@js:')) return value;
    final expression = value.substring('@js:'.length).trim();
    final inlineValue = _resolveInlineJsValue(expression);
    if (inlineValue != null) return inlineValue;
    if (expression == 'logoPic') {
      final value = theme.settings['topPic']?.toString().trim() ?? '';
      final configured =
          theme.valueOfSetting('topPic')?.toString().trim() ?? '';
      return configured.isEmpty && value.isEmpty
          ? 'hiker://images/home_bg'
          : configured.isEmpty
          ? value
          : configured;
    }
    if (expression == 'avatarPic') {
      return theme.valueOfSetting('avatarPic')?.toString() ?? '';
    }
    if (expression == 'colPicUrl') {
      final collected = activityStore.collections;
      return collected.isEmpty
          ? 'hiker://images/card_bg'
          : collected.first.picUrl;
    }
    final simple = expression
        .replaceAll(
          'collection.length',
          activityStore.collections.length.toString(),
        )
        .replaceAll('getRuleCount()', ruleStore.allRules.length.toString())
        .replaceAll(RegExp(r'^[\s()+]+|[\s()+]+$'), '');
    if (simple.contains('+') &&
        !simple.contains('.') &&
        !simple.contains('[') &&
        !simple.contains('(') &&
        !simple.contains(':')) {
      return hikerDecodeSimpleJsLiteral(
        simple.split('+').map((part) => _stripQuotes(part.trim())).join(),
      );
    }
    if (!simple.contains('.') &&
        !simple.contains('[') &&
        !simple.contains('(') &&
        !simple.contains(':')) {
      return hikerDecodeSimpleJsLiteral(_stripQuotes(simple));
    }
    return fallback;
  }

  String? _resolveInlineJsValue(String expression) {
    if (!expression.startsWith('title:') &&
        !expression.startsWith('col_type:')) {
      return null;
    }
    final marker = expression.indexOf(':');
    final body = expression.substring(marker + 1).trim();
    String literal = '';
    if (body.startsWith('"') || body.startsWith("'")) {
      final quote = body[0];
      final end = body.indexOf(quote, 1);
      if (end > 0) literal = body.substring(1, end);
    }
    String suffix = '';
    final getItem = RegExp(
      r'''getItem\s*\(\s*["'][^"']+["']\s*,\s*["']([^"']*)["']\s*\)''',
    ).firstMatch(expression);
    if (getItem != null) suffix = getItem.group(1) ?? '';
    return hikerDecodeSimpleJsLiteral('$literal$suffix');
  }

  String _resolveIcon(String source) {
    final value = _resolve(source, fallback: '');
    if (value.isEmpty) return 'hiker://images/card_bg';
    return value;
  }

  String _stripQuotes(String value) {
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == "'" && last == "'") || (first == '"' && last == '"')) {
        return value.substring(1, value.length - 1);
      }
    }
    return value;
  }
}
