import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';

/// `@import=js:` 专用口令脚本与其目标小程序页面之间的交接结果。
class HikerImportHandoff {
  const HikerImportHandoff({
    required this.ruleTitle,
    required this.url,
    this.itemTitle = '云口令导入',
  });

  final String ruleTitle;
  final String url;
  final String itemTitle;
}

class HikerImportScriptOutcome {
  const HikerImportScriptOutcome.handoff(this.handoff) : error = null;

  const HikerImportScriptOutcome.error(String this.error) : handoff = null;

  final HikerImportHandoff? handoff;
  final String? error;
}

class HikerImportScriptInvocation {
  const HikerImportScriptInvocation({
    required this.script,
    required this.input,
    required this.prefix,
  });

  final String script;
  final String input;
  final String prefix;
}

/// 执行海阔 `云口令...@import=js:...` 的目标小程序导入脚本。
///
/// 脚本在目标规则上下文中运行，`input` 与 883 一致：取 `@import=js:` 之前
/// 内容的最后一行。脚本返回 `hiker://page/...` 时，由工作台切换到目标规则并
/// 交给该规则的页面继续处理。
class HikerImportScriptService {
  HikerImportScriptService(
    this.store, {
    HikerRuntimeService Function()? runtimeFactory,
  }) : _runtimeFactory = runtimeFactory ?? (() => HikerRuntimeService(store));

  static const marker = '@import=js:';

  final HikerRuleStore store;
  final HikerRuntimeService Function() _runtimeFactory;

  static HikerImportScriptInvocation? parse(String text) {
    final markerIndex = text.indexOf(marker);
    if (markerIndex <= 0) return null;
    final prefix = text.substring(0, markerIndex).trim();
    final script = text.substring(markerIndex + marker.length).trim();
    if (prefix.isEmpty || script.isEmpty) return null;
    final lines = prefix.split(RegExp(r'[\r\n]+'));
    final input = lines.isEmpty ? prefix : lines.last.trim();
    return HikerImportScriptInvocation(
      script: script,
      input: input.isEmpty ? prefix : input,
      prefix: prefix,
    );
  }

  Future<HikerImportScriptOutcome> execute(
    String text, {
    String? fallbackRuleTitle,
  }) async {
    final invocation = parse(text);
    if (invocation == null) {
      return const HikerImportScriptOutcome.error('云口令导入脚本为空');
    }
    final requestedTitle =
        _ruleTitleFromScript(invocation.script) ?? fallbackRuleTitle?.trim();
    final rule = requestedTitle == null || requestedTitle.isEmpty
        ? null
        : store.rule(requestedTitle);
    if (rule == null) {
      return HikerImportScriptOutcome.error(
        requestedTitle == null || requestedTitle.isEmpty
            ? '云口令未指定接管的小程序'
            : '未安装云口令需要的小程序：$requestedTitle',
      );
    }

    final result = await _runtimeFactory().execute(
      HikerExecutionContext(
        // 883 AutoImportHelper 调用的是 `JSEngine.evalJS(script, input)`，
        // 该入口使用 `getMyRule(null)`，不会挂载目标小程序的 MY_RULE，也不会
        // 执行它的 preRule。页面模块由脚本里的 `$.require("hiker://page/…")`
        // 按 rule 查询参数单独加载；若这里带入真实规则，Hikerurl 会先跑
        // 整个 preRule，导致无关插件异常或出现可见的根页中转状态。
        rule: const HikerRule(raw: <String, dynamic>{}),
        type: HikerExecutionType.eval,
        url: 'hiker://empty',
        input: invocation.input,
        scriptOverride: invocation.script,
      ),
    );
    final error = result.error?.trim() ?? '';
    if (error.isNotEmpty) {
      return HikerImportScriptOutcome.error('云口令导入失败：$error');
    }
    final raw = result.actionUrl?.trim().isNotEmpty == true
        ? result.actionUrl!.trim()
        : result.rawResult?.toString().trim() ?? '';
    if (raw.startsWith('error:')) {
      return HikerImportScriptOutcome.error(
        raw.substring('error:'.length).trim().isEmpty
            ? '云口令导入失败'
            : raw.substring('error:'.length).trim(),
      );
    }
    if (raw.startsWith('toast:')) {
      return HikerImportScriptOutcome.error(
        raw.substring('toast:'.length).trim(),
      );
    }
    if (!raw.startsWith('hiker://page/')) {
      return const HikerImportScriptOutcome.error('云口令脚本没有返回可接管的小程序页面');
    }
    final target = Uri.tryParse(raw);
    final pageRuleTitle =
        target?.queryParameters['rule']?.trim().isNotEmpty == true
        ? target!.queryParameters['rule']!.trim()
        : rule.title;
    if (store.rule(pageRuleTitle) == null) {
      return HikerImportScriptOutcome.error('接管云口令的小程序不存在：$pageRuleTitle');
    }
    return HikerImportScriptOutcome.handoff(
      HikerImportHandoff(
        ruleTitle: pageRuleTitle,
        url: raw,
      ),
    );
  }

  static String? _ruleTitleFromScript(String script) {
    final match = RegExp(
      r'''hiker://page/[^"'\\\s)]+''',
      caseSensitive: false,
    ).firstMatch(script);
    final url = match?.group(0);
    if (url == null || url.isEmpty) return null;
    final title = Uri.tryParse(url)?.queryParameters['rule']?.trim();
    return title == null || title.isEmpty ? null : title;
  }
}
