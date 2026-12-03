// lib/modules/agent_llm/services/capabilities/script_capability.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';

/// 宿主侧轻量脚本能力。
///
/// JS 使用现有 flutter_js；Shell 仅允许单条只读命令。需要包管理器、
/// 编译、多命令或长期进程的任务必须使用 sandbox_exec。
class ScriptCapability extends AgentCapability {
  static const Set<String> _allowedShellCommands = <String>{
    'ls',
    'cat',
    'echo',
    'pwd',
    'date',
    'uname',
    'whoami',
    'hostname',
    'df',
    'du',
    'id',
    'stat',
    'wc',
    'head',
    'tail',
    'which',
    'where',
    'netstat',
    'ipconfig',
    'ifconfig',
    'ping',
    'curl',
  };

  static final RegExp _privateHost = RegExp(
    r'^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|localhost$)',
  );

  @override
  String get id => 'script';

  @override
  String get displayName => '宿主脚本';

  @override
  String get summary => '执行轻量 JS 或单条只读宿主命令';

  @override
  void register(AgentToolRegistry registry) {
    registry.register(_buildRunScript());
  }

  AgentTool _buildRunScript() {
    return AgentTool(
      name: 'run_script',
      description: '执行轻量 JS 或单条只读宿主命令',
      usageGuide: '''
【什么时候用】
- JS：计算、JSON 处理、小规模数据转换
- shell：查询当前目录、文件、系统信息或本机网络

【什么时候不用】
- 安装软件、编译、构建、长时间任务 → sandbox_exec
- 多命令、管道、重定向 → sandbox_exec
- JS 无 DOM、fetch、Node API；不可执行异步网络请求

【参数】
- language：js / shell
- code：JS 源码或单条宿主命令

【限制】
- shell 只允许只读命令白名单
- curl 仅允许 localhost 和局域网
- 超时 10 秒，输出最多 64KB
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'language': <String, dynamic>{
            'type': 'string',
            'description': 'js / shell',
          },
          'code': <String, dynamic>{
            'type': 'string',
            'description': '脚本源码或单条只读命令',
          },
        },
        'required': <String>['language', 'code'],
      },
      execute: (args) async {
        final language =
            args['language']?.toString().trim().toLowerCase() ?? '';
        final code = args['code']?.toString() ?? '';
        if (code.trim().isEmpty) return _failure('code 不能为空');
        return switch (language) {
          'js' => _runJs(code),
          'shell' => _runShell(code),
          _ => _failure('language 仅支持 js / shell'),
        };
      },
      timeout: const Duration(seconds: 20),
    );
  }

  Future<Map<String, dynamic>> _runJs(String code) async {
    JavascriptRuntime? runtime;
    try {
      runtime = getJavascriptRuntime();
      final encodedCode = jsonEncode(code);
      final wrapped =
          '''
(function(){
  var logs=[];
  function add(level,args){
    try{logs.push(level+': '+Array.prototype.map.call(args,String).join(' '));}
    catch(e){logs.push(level+': [unprintable]');}
  }
  var console={
    log:function(){add('log',arguments);},
    warn:function(){add('warn',arguments);},
    error:function(){add('error',arguments);}
  };
  try{
    var result=eval($encodedCode);
    return JSON.stringify({ok:true,result:result,log:logs.join('\\n')});
  }catch(e){
    return JSON.stringify({ok:false,error:String(e),log:logs.join('\\n')});
  }
})()
''';
      final evaluated = await runtime
          .evaluateAsync(wrapped)
          .timeout(const Duration(seconds: 10));
      if (evaluated.isError) {
        return _failure(evaluated.stringResult);
      }
      final decoded = jsonDecode(evaluated.stringResult);
      if (decoded is! Map || decoded['ok'] != true) {
        return _failure(
          decoded is Map ? '${decoded['error']}' : 'JS 返回格式异常',
        );
      }
      return <String, dynamic>{
        'is_success': true,
        'verified_data': <String, dynamic>{
          'result': _safePrint(decoded['result']),
          'log': decoded['log']?.toString() ?? '',
        },
      };
    } on TimeoutException {
      return _failure('JS 执行超时（10 秒）');
    } catch (error) {
      return _failure('JS 执行失败：$error');
    } finally {
      try {
        runtime?.dispose();
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _runShell(String command) async {
    final text = command.trim();
    if (RegExp(r'[|;&`$><\n]').hasMatch(text)) {
      return _failure('Shell 仅支持单条只读命令，不支持管道、重定向和多命令');
    }
    final parts = text.split(RegExp(r'\s+'))
      ..removeWhere((item) => item.isEmpty);
    if (parts.isEmpty) return _failure('命令为空');
    final executable = parts.first.toLowerCase();
    if (!_allowedShellCommands.contains(executable)) {
      return _failure('命令 $executable 不在只读白名单');
    }
    if (executable == 'curl') {
      final urls = parts.where((item) => item.startsWith('http')).toList();
      if (urls.isEmpty) return _failure('curl 必须指定 URL');
      for (final url in urls) {
        final host = Uri.tryParse(url)?.host ?? '';
        if (!_privateHost.hasMatch(host)) {
          return _failure('curl 仅允许 localhost 和局域网地址');
        }
      }
    }
    try {
      final result = await Process.run(
        parts.first,
        parts.sublist(1),
      ).timeout(const Duration(seconds: 10));
      final output = '${result.stdout}\n${result.stderr}'.trim();
      return <String, dynamic>{
        'is_success': result.exitCode == 0,
        if (result.exitCode != 0) 'error_msg': 'exit ${result.exitCode}',
        'verified_data': <String, dynamic>{
          'output': _clip(output),
        },
      };
    } on TimeoutException {
      return _failure('命令执行超时（10 秒）');
    } catch (error) {
      return _failure('命令执行失败：$error');
    }
  }

  String _safePrint(Object? value) {
    try {
      if (value == null) return '';
      return value is String ? value : jsonEncode(value);
    } catch (error) {
      debugPrint('[ScriptCapability] result encode failed: $error');
      return value.toString();
    }
  }

  String _clip(String value) {
    const max = 64 * 1024;
    return value.length > max ? '${value.substring(0, max)}…（已截断）' : value;
  }

  Map<String, dynamic> _failure(String message) => <String, dynamic>{
    'is_success': false,
    'error_msg': message,
  };
}
