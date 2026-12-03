// lib/modules/agent_llm/services/agent_llm_server.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:yuanying/modules/agent_llm/services/agent_llm_client.dart';
import 'package:yuanying/modules/agent_llm/services/agent_runtime.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/app_context_provider.dart';
import 'package:yuanying/modules/agent_llm/services/capability_bootstrap.dart';
import 'package:yuanying/modules/agent_llm/services/tool_dispatcher.dart';
import 'package:yuanying/modules/setting/controllers/ai_config_controller.dart';

/// OpenAI 兼容网关。
///
/// 【关键设计】
///
/// 1. 双 URL：
///    - rootUrl = http://127.0.0.1:9978（注入给 NextChat 用）
///      NextChat 自己拼 rootUrl + '/v1/chat/completions' → 正确
///    - baseUrl = http://127.0.0.1:9978/v1（内部/文档用）
///
/// 2. CORS：
///    NextChat 页面在 gateway 随机端口，请求网关 9978 跨域。
///    必须处理 OPTIONS 预检 + 带 CORS 头，否则浏览器直接拒绝 POST。
///
/// 3. SSE：
///    NextChat onUserInput 硬编码 config.stream = true，用 SSE 解析器
///    解析响应。网关内部对上游永远发 stream=false（tool_calls 拦截需要
///    完整响应），处理完包装成 SSE 返回给 NextChat。
///
/// 4. tool loop + 兜底：
///    模型返回 tool_calls → 执行 → 再请求上游 → 直到纯文本。
///    模型不返回 tool_calls → registry.matchFallback（保险）。
class AgentLlmServer {
  AgentLlmServer._();
  static final AgentLlmServer instance = AgentLlmServer._();

  static const int _preferredPort = 9978;

  // CORS 头：所有响应都要带
  static const Map<String, String> _corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Max-Age': '86400',
  };

  // SSE 头：包含 CORS
  static final Map<String, String> _sseHeaders = {
    ..._corsHeaders,
    'Content-Type': 'text/event-stream; charset=utf-8',
    'Cache-Control': 'no-cache',
    'Connection': 'keep-alive',
  };

  // JSON 头：包含 CORS
  static final Map<String, String> _jsonHeaders = {
    ..._corsHeaders,
    'Content-Type': 'application/json',
  };

  HttpServer? _server;
  int? _port;
  String? _token;

  int? get port => _port;

  /// 给 NextChat 注入用的根 URL（不带 /v1）。
  /// NextChat 会自己拼 rootUrl + '/v1/chat/completions'。
  String? get rootUrl => _port == null ? null : 'http://127.0.0.1:$_port';

  /// 内部/文档使用的 base URL（带 /v1）。
  String? get baseUrl => _port == null ? null : 'http://127.0.0.1:$_port/v1';

  String get token => _token ?? '';

  bool get isRunning => _server != null && _port != null;

  Future<String?> ensureStarted() async {
    if (isRunning) return rootUrl;

    _token = _generateToken();
    CapabilityBootstrap.initAll();

    final handler = const shelf.Pipeline()
        .addMiddleware(shelf.logRequests())
        .addHandler(_route);

    HttpServer? server;
    try {
      server = await shelf_io.serve(
        handler,
        InternetAddress.loopbackIPv4,
        _preferredPort,
        shared: false,
      );
    } catch (e) {
      debugPrint('[AgentLlmServer] 9978 被占用，切换随机端口: $e');
    }
    server ??= await shelf_io.serve(
      handler,
      InternetAddress.loopbackIPv4,
      0,
    );

    _server = server;
    _port = server.port;
    debugPrint('[AgentLlmServer] 已启动: $rootUrl (token=$_token)');
    return rootUrl;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _port = null;
    _token = null;
    if (s != null) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }

  // ============================================================
  // 路由
  // ============================================================

  Future<shelf.Response> _route(shelf.Request req) async {
    // 1. CORS 预检（必须在鉴权之前，OPTIONS 不带 Authorization）
    if (req.method == 'OPTIONS') {
      return shelf.Response.ok('', headers: _corsHeaders);
    }

    // 2. 鉴权
    if (!_isAuthorized(req)) {
      return shelf.Response.unauthorized(
        jsonEncode({'error': 'unauthorized'}),
        headers: _jsonHeaders,
      );
    }

    // 3. 路由（兼容单/双 v1）
    final path = req.url.path;
    try {
      if (path == 'v1/models' || path == 'v1/v1/models') {
        return await _handleModels(req);
      }
      if (path == 'v1/chat/completions' || path == 'v1/v1/chat/completions') {
        return await _handleChat(req);
      }
      return shelf.Response.notFound(
        jsonEncode({'error': 'not found', 'path': path}),
        headers: _jsonHeaders,
      );
    } catch (e, st) {
      debugPrint('[AgentLlmServer] handler 异常: $e\n$st');
      return shelf.Response.internalServerError(
        body: jsonEncode({'error': 'internal: $e'}),
        headers: _jsonHeaders,
      );
    }
  }

  bool _isAuthorized(shelf.Request req) {
    final auth = req.headers['authorization'] ?? '';
    final t = _token;
    if (t == null || t.isEmpty) return false;
    return auth == 'Bearer $t';
  }

  // ============================================================
  // /v1/models
  // ============================================================

  Future<shelf.Response> _handleModels(shelf.Request req) async {
    final cfg = _readConfig();
    if (cfg.apiBaseUrl.isEmpty) {
      return shelf.Response.internalServerError(
        body: jsonEncode({'error': 'AI 配置未填写'}),
        headers: _jsonHeaders,
      );
    }
    final upstream = _buildUpstreamUrl(cfg.apiBaseUrl, 'models');
    try {
      final resp = await http
          .get(
            Uri.parse(upstream),
            headers: {
              'Authorization': 'Bearer ${cfg.apiKey}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));
      return shelf.Response(
        resp.statusCode,
        body: resp.bodyBytes,
        headers: {
          ..._corsHeaders,
          'Content-Type': resp.headers['content-type'] ?? 'application/json',
        },
      );
    } catch (e) {
      return shelf.Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: _jsonHeaders,
      );
    }
  }

  // ============================================================
  // /v1/chat/completions
  // ============================================================

  Future<shelf.Response> _handleChat(shelf.Request req) async {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(await req.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      return shelf.Response.badRequest(
        body: jsonEncode({'error': 'invalid json: $e'}),
        headers: _jsonHeaders,
      );
    }

    // 记录客户端要流式还是非流式（NextChat 硬编码 stream=true）
    final clientWantsStream = body['stream'] == true;

    final cfg = _readConfig();
    if (cfg.apiBaseUrl.isEmpty || cfg.apiKey.isEmpty) {
      final err = {'error': 'AI 配置未填写（请在设置 → AI 助手中配置）'};
      if (clientWantsStream) {
        return _wrapAsSse(_buildErrorResponse(err['error']!), cfg.model);
      }
      return shelf.Response.internalServerError(
        body: jsonEncode(err),
        headers: _jsonHeaders,
      );
    }

    // 对上游：强制非流式
    body['stream'] = false;
    if (cfg.model.isNotEmpty) body['model'] = cfg.model;

    // 注入 tools + system prompt
    final toolDefs = AgentToolRegistry.instance.toolDefinitions;
    if (toolDefs.isNotEmpty) {
      body['tools'] = toolDefs;
      body['tool_choice'] = 'auto';
      _ensureSystemPrompt(body);
    }

    if (clientWantsStream) {
      return _streamChat(cfg, body);
    }

    // 非流式客户端继续使用兼容路径，保持旧调用方行为。
    body['stream'] = false;

    // 主循环（内部对上游都是非流式）
    final finalResponse = await _runToolLoop(cfg, body);
    if (finalResponse == null) {
      const errMsg = '上游请求失败，请检查 AI 配置';
      if (clientWantsStream) {
        return _wrapAsSse(_buildErrorResponse(errMsg), cfg.model);
      }
      return shelf.Response.internalServerError(
        body: jsonEncode({'error': errMsg}),
        headers: _jsonHeaders,
      );
    }

    // 按客户端期望返回
    if (clientWantsStream) {
      return _wrapAsSse(finalResponse, cfg.model);
    }
    return shelf.Response.ok(
      jsonEncode(finalResponse),
      headers: _jsonHeaders,
    );
  }

  shelf.Response _streamChat(_AiCfg cfg, Map<String, dynamic> body) {
    late final StreamController<List<int>> controller;
    late final AgentRuntime runtime;
    var started = false;
    var terminalSent = false;

    Future<void> startRuntime() async {
      if (started) return;
      started = true;
      try {
        await runtime
            .run(
              messages: _messagesOf(body),
              emit: (wire) {
                if (controller.isClosed || terminalSent) return;
                if (wire == 'data: [DONE]\n\n') terminalSent = true;
                controller.add(utf8.encode(wire));
              },
            )
            .timeout(const Duration(minutes: 15));
      } catch (error, stack) {
        runtime.interrupt();
        debugPrint('[AgentLlmServer] streaming runtime failed: $error\n$stack');
        if (!controller.isClosed && !terminalSent) {
          final payload = jsonEncode(<String, dynamic>{
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'index': 0,
                'delta': <String, dynamic>{
                  'content': 'AI 运行失败：$error',
                },
              },
            ],
          });
          controller.add(utf8.encode('data: $payload\n\n'));
          controller.add(utf8.encode('data: [DONE]\n\n'));
          terminalSent = true;
        }
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }

    controller = StreamController<List<int>>(
      onListen: () => unawaited(startRuntime()),
      onCancel: () => runtime.interrupt(),
    );
    runtime = AgentRuntime(
      clientFactory: () => AgentLlmClient(
        baseUrl: cfg.apiBaseUrl,
        apiKey: cfg.apiKey,
        model: cfg.model,
      ),
      tools: AgentToolRegistry.instance.toolDefinitions,
      extra: <String, dynamic>{
        for (final entry in body.entries)
          if (entry.key != 'messages' &&
              entry.key != 'tools' &&
              entry.key != 'tool_choice' &&
              entry.key != 'stream' &&
              entry.key != 'model')
            entry.key: entry.value,
      },
      maxLoops: cfg.maxToolCalls.clamp(1, 10),
    );

    return shelf.Response.ok(
      controller.stream,
      headers: _sseHeaders,
    );
  }

  /// 工具调用主循环
  Future<Map<String, dynamic>?> _runToolLoop(
    _AiCfg cfg,
    Map<String, dynamic> body,
  ) async {
    final maxToolRounds = cfg.maxToolCalls.clamp(1, 10);
    var round = 0;
    while (round <= maxToolRounds) {
      final finalReport = round == maxToolRounds;
      if (finalReport) {
        body
          ..remove('tools')
          ..remove('tool_choice');
        final messages = _messagesOf(body);
        if (messages.isNotEmpty && messages.last['role'] == 'tool') {
          messages.add({
            'role': 'user',
            'content':
                '（内部提示：工具调用轮数已达上限 $maxToolRounds。本轮不再提供工具，'
                '请基于已经获得的信息直接给出面向用户的最终回答；信息不足时如实说明。）',
          });
          body['messages'] = messages;
        }
        debugPrint(
          '[AgentLlmServer] 进入最终汇报轮 ($round/$maxToolRounds)',
        );
      }
      var resp = await _forwardOnce(cfg, body);
      if (resp == null && body['tool_choice'] is Map) {
        debugPrint('[AgentLlmServer] 具体 tool_choice 被拒，降级为 auto');
        body['tool_choice'] = 'auto';
        resp = await _forwardOnce(cfg, body);
      }
      if (resp == null) return null;

      final choices = resp['choices'];
      if (choices is! List || choices.isEmpty) return resp;
      final msg = (choices[0] as Map)['message'];
      final toolCalls = msg is Map ? msg['tool_calls'] : null;

      // 无 tool_calls
      if (toolCalls is! List || toolCalls.isEmpty) {
        if (round == 0) {
          final messages = _messagesOf(body);
          final matched = AgentToolRegistry.instance.matchFallback(messages);
          if (matched != null) {
            debugPrint(
              '[AgentLlmServer] 兜底触发: '
              '${matched.tool.name} ${matched.args}',
            );
            return _executeForcedTool(
              cfg,
              messages,
              matched.tool.name,
              matched.args,
            );
          }
        }
        return resp;
      }

      // 最终汇报轮仍返回工具调用时，剥掉后返回；理想路径是模型直接输出总结。
      if (finalReport) {
        debugPrint('[AgentLlmServer] 最终轮仍返回 tool_calls，剥掉返回');
        final cleanedMsg = msg is Map
            ? (Map<String, dynamic>.from(msg)..remove('tool_calls'))
            : msg;
        if (cleanedMsg is Map &&
            (cleanedMsg['content']?.toString().trim().isEmpty ?? true)) {
          cleanedMsg['content'] = '已达到工具调用上限，但模型没有返回最终总结。请缩小任务后重试。';
        }
        final newChoice = Map<String, dynamic>.from(choices[0] as Map)
          ..['message'] = cleanedMsg;
        return Map<String, dynamic>.from(resp)..['choices'] = [newChoice];
      }

      // 执行 tool_calls
      final messages = _messagesOf(body);
      body['messages'] = messages..add(Map<String, dynamic>.from(msg as Map));
      for (final tc in toolCalls) {
        if (tc is! Map) continue;
        final result = await ToolDispatcher.execute(
          Map<String, dynamic>.from(tc),
        );
        messages.add({
          'role': 'tool',
          'tool_call_id': result['tool_call_id'],
          'content': result['content'],
        });
      }
      body['messages'] = messages;
      round++;
    }
    return null;
  }

  // ============================================================
  // SSE 包装
  // ============================================================

  /// 把完整 JSON 响应包装成 SSE 流。
  ///
  /// 策略：一次性把完整 content 放进一个 delta 事件，NextChat 内部
  /// 有 requestAnimationFrame 打字机，会自己逐帧显示。这样比拆分成
  /// 多个事件更稳定（避免切坏 UTF-8 字符）。
  shelf.Response _wrapAsSse(Map<String, dynamic> data, String model) {
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      return shelf.Response.ok('data: [DONE]\n\n', headers: _sseHeaders);
    }

    final msg = (choices[0] as Map)['message'];
    final content = msg is Map ? (msg['content']?.toString() ?? '') : '';

    final id =
        data['id']?.toString() ??
        'chatcmpl-sse-${DateTime.now().millisecondsSinceEpoch}';
    final created =
        data['created'] ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final actualModel = data['model']?.toString() ?? model;

    final sb = StringBuffer();

    // 内容 chunk（一次性发送完整文本）
    if (content.isNotEmpty) {
      final chunk = {
        'id': id,
        'object': 'chat.completion.chunk',
        'created': created,
        'model': actualModel,
        'choices': [
          {
            'index': 0,
            'delta': {'role': 'assistant', 'content': content},
            'finish_reason': null,
          },
        ],
      };
      sb.write('data: ${jsonEncode(chunk)}\n\n');
    }

    // 结束 chunk
    final finalChunk = {
      'id': id,
      'object': 'chat.completion.chunk',
      'created': created,
      'model': actualModel,
      'choices': [
        {
          'index': 0,
          'delta': {},
          'finish_reason': 'stop',
        },
      ],
    };
    sb.write('data: ${jsonEncode(finalChunk)}\n\n');
    sb.write('data: [DONE]\n\n');

    return shelf.Response.ok(sb.toString(), headers: _sseHeaders);
  }

  Map<String, dynamic> _buildErrorResponse(String message) {
    return {
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': message},
          'finish_reason': 'stop',
        },
      ],
    };
  }

  // ============================================================
  // system prompt
  // ============================================================

  void _ensureSystemPrompt(Map<String, dynamic> body) {
    final block = _buildSystemPrompt();
    final rawMessages = body['messages'];
    if (rawMessages is! List) {
      body['messages'] = [
        {'role': 'system', 'content': block},
      ];
      return;
    }
    final messages = rawMessages
        .map((m) => m is Map ? Map<String, dynamic>.from(m) : null)
        .whereType<Map<String, dynamic>>()
        .toList();
    final sysIdx = messages.indexWhere((m) => m['role'] == 'system');
    if (sysIdx >= 0) {
      final existing = messages[sysIdx]['content']?.toString() ?? '';
      messages[sysIdx]['content'] = '$existing\n\n$block';
    } else {
      messages.insert(0, {'role': 'system', 'content': block});
    }
    body['messages'] = messages;
  }

  String _buildSystemPrompt() {
    final state = AppContextProvider.snapshot().toPromptBlock();
    return '''
你是「源影」应用内的 AI 助手，能调用本应用的工具帮用户完成操作。
$state

【工具选择规则】
- 影视相关动作（搜片、看详情、播放控制、状态查询）→ 必须调用对应工具
- 影视相关闲聊/评价（"XXX 好不好看"）→ 可直接回答
- 与影视无关的闲聊 → 可直接回答
- 在未调用工具时，禁止编造影视信息（演员/剧情/评分/链接等）

【禁止行为】
- 禁止"假装搜索"——不要用知识或联网能力代替工具调用
- 禁止回答"我无法操作应用"——你有工具，可以操作

【Linux 沙盒】
- 用户需要在 Linux 环境安装软件、编译项目、运行命令时，优先使用 sandbox_exec
- 沙盒环境未安装时先 sandbox_status，再按用户要求调用 sandbox_install
- sandbox_install 会立即返回 jobId，必须使用 sandbox_job 查询进度
- 长命令应设置合理 timeoutSec；用户要求停止时调用 sandbox_job(cancel)
- 只有工具返回 exitCode=0 才能认定命令成功
- 沙盒命令失败时根据 stdout/stderr 修正，不要假装已经完成
- 宿主应用内可完成的状态查询不要绕到沙盒

【脚本工具】
- run_script(js) 只用于计算、JSON 转换和轻量数据处理
- run_script(shell) 只用于单条只读宿主命令
- 安装软件、编译、构建、多命令或长期进程必须使用 sandbox_exec
- JS 没有 DOM、fetch 和 Node API，涉及这些能力时改用沙盒或其他工具

【接口、手动源与直播】
- 整份接口配置使用 site_config_* 工具
- 单个手动爬虫源使用 manual_source_* 工具，列表可按 py/dr2/dr3/js/cat 等类型筛选
- CAT 与 JS 是同一手动源类型：type 可写 js、cat 或 catvod，保存于 js/ 目录并使用 catvod_ key
- 新建本地文本源使用 manual_source_create_local；在线源使用 manual_source_add
- 修复已有本地源时先 manual_source_read 读取全文，再用 manual_source_write_local 覆盖修复
- 不要使用 run_script 或沙盒命令直接写应用私有 spider 源目录；本地源工具会校验路径并刷新源列表
- 新建或修复 DR3 源后可用 dr3_run 试跑 home/homeVod/category/search/detail/play/action
- 新建或修复 DR2 源后可用 dr2_run 试跑 home/homeVod/category/search/detail/play
- 新建或修复 CAT/JS 源后可用 cat_run 试跑 home/homeVod/category/search/detail/play
- dr2_run/dr3_run/cat_run 都支持 sourceId 试跑已扫描本地源，或 content 试跑未保存代码；两者二选一
- 源试跑使用独立运行时，不切换当前播放源；只有返回 ok=true 才能认定运行成功
- 直播配置使用 live_config_* 工具
- 弹幕 API 使用 danmaku_config_* 工具，自动匹配开关使用 danmaku_auto_match_set
- 删除接口、手动源、直播或弹幕配置前必须确认用户明确同意，工具调用必须传 confirm=true
- 修改前先获取列表，拿到稳定 key/sourceId 后再操作
- 不要为了管理接口配置去模拟点击设置页面

【输出格式】
- 使用中文回答，沿用 Markdown 展示重点、列表和步骤
- 代码块必须标注语言；配置、JSON 和命令保持可复制
- 涉及工具结果时只给关键数据、结论和必要路径，不要整段转储
- 工具失败时先根据 error_msg 修正和重试，不要直接把原始失败当最终答案
- 任务完成或确认无法完成后，给出简洁的最终汇报，不再继续调用工具
- 不要输出模拟的工具调用标签，也不要把 reasoning 内容当成用户答案重复一遍
''';
  }

  // ============================================================
  // 兜底执行
  // ============================================================

  Future<Map<String, dynamic>?> _executeForcedTool(
    _AiCfg cfg,
    List<Map<String, dynamic>> messages,
    String toolName,
    Map<String, dynamic> args,
  ) async {
    final callId = 'call_forced_${DateTime.now().millisecondsSinceEpoch}';

    final result = await ToolDispatcher.executeByName(callId, toolName, args);
    debugPrint('[AgentLlmServer] 强制结果: ${result['content']}');

    final newMessages = <Map<String, dynamic>>[
      ...messages,
      {
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': callId,
            'type': 'function',
            'function': {
              'name': toolName,
              'arguments': jsonEncode(args),
            },
          },
        ],
      },
      {
        'role': 'tool',
        'tool_call_id': callId,
        'content': result['content']?.toString() ?? '{}',
      },
    ];

    final resp = await _forwardOnce(cfg, {
      'model': cfg.model,
      'messages': newMessages,
      'stream': false,
    });

    if (resp != null) {
      final choices = resp['choices'];
      if (choices is List && choices.isNotEmpty) {
        final m = (choices[0] as Map)['message'];
        if (m is Map && m['tool_calls'] != null) {
          final cleaned = Map<String, dynamic>.from(m)..remove('tool_calls');
          final fixed = Map<String, dynamic>.from(choices[0] as Map)
            ..['message'] = cleaned;
          return Map<String, dynamic>.from(resp)..['choices'] = [fixed];
        }
      }
      return resp;
    }
    return _buildFallbackResponse(cfg.model, toolName, args);
  }

  Map<String, dynamic> _buildFallbackResponse(
    String model,
    String toolName,
    Map<String, dynamic> args,
  ) {
    final content = switch (toolName) {
      'search_video' => '已为你打开搜索：${args['keyword'] ?? ''}',
      'open_video' => '已打开视频详情：${args['vodId'] ?? ''}',
      'get_player_state' => '已读取当前播放状态',
      'get_app_state' => '已读取壳子状态',
      _ => '已执行：$toolName',
    };
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return {
      'id': 'chatcmpl-fallback-$now',
      'object': 'chat.completion',
      'created': now,
      'model': model,
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': content},
          'finish_reason': 'stop',
        },
      ],
    };
  }

  // ============================================================
  // 上游转发
  // ============================================================

  Future<Map<String, dynamic>?> _forwardOnce(
    _AiCfg cfg,
    Map<String, dynamic> body,
  ) async {
    final upstream = _buildUpstreamUrl(cfg.apiBaseUrl, 'chat/completions');
    try {
      debugPrint('[AgentLlmServer] → POST $upstream');
      final resp = await http
          .post(
            Uri.parse(upstream),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${cfg.apiKey}',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 60));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        debugPrint(
          '[AgentLlmServer] ← HTTP ${resp.statusCode}: ${resp.body}',
        );
        return null;
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (e) {
      debugPrint('[AgentLlmServer] ← 上游请求异常: $e');
      return null;
    }
  }

  List<Map<String, dynamic>> _messagesOf(Map<String, dynamic> body) {
    final raw = body['messages'];
    if (raw is! List) return [];
    return raw
        .map((m) => m is Map ? Map<String, dynamic>.from(m) : null)
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  String _buildUpstreamUrl(String base, String path) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$b/$path';
  }

  _AiCfg _readConfig() {
    if (Get.isRegistered<AiConfigController>()) {
      final c = Get.find<AiConfigController>().config.value;
      return _AiCfg(
        apiBaseUrl: c.apiBaseUrl.trim(),
        apiKey: c.apiKey.trim(),
        model: c.model.trim(),
        maxToolCalls: c.maxToolCalls,
      );
    }
    return const _AiCfg(
      apiBaseUrl: '',
      apiKey: '',
      model: '',
      maxToolCalls: 3,
    );
  }

  String _generateToken() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    return List.generate(32, (_) => chars[rand.nextInt(chars.length)]).join();
  }
}

class _AiCfg {
  final String apiBaseUrl;
  final String apiKey;
  final String model;
  final int maxToolCalls;
  const _AiCfg({
    required this.apiBaseUrl,
    required this.apiKey,
    required this.model,
    required this.maxToolCalls,
  });
}
