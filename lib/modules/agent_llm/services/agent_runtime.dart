// lib/modules/agent_llm/services/agent_runtime.dart

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:yuanying/modules/agent_llm/services/agent_llm_client.dart';
import 'package:yuanying/modules/agent_llm/services/agent_stream_parser.dart';
import 'package:yuanying/modules/agent_llm/services/tool_dispatcher.dart';

/// AI ReAct 运行时：流式转发、工具循环、最终汇报和中断。
class AgentRuntime {
  AgentRuntime({
    required AgentLlmClient Function() clientFactory,
    required List<Map<String, dynamic>> tools,
    Map<String, dynamic>? extra,
    this.maxLoops = 3,
  }) : _clientFactory = clientFactory,
       _tools = tools,
       _extra = extra ?? const <String, dynamic>{};

  static AgentRuntime? current;

  final AgentLlmClient Function() _clientFactory;
  final List<Map<String, dynamic>> _tools;
  final Map<String, dynamic> _extra;
  final int maxLoops;

  AgentLlmClient? _activeClient;
  bool _interrupted = false;
  bool _running = false;

  bool get running => _running;
  bool get interrupted => _interrupted;

  static void interruptCurrent() {
    current?.interrupt();
  }

  void interrupt() {
    _interrupted = true;
    _activeClient?.interrupt();
    unawaited(ToolDispatcher.cancelActive());
  }

  Future<void> run({
    required List<Map<String, dynamic>> messages,
    required void Function(String wire) emit,
  }) async {
    _running = true;
    current = this;
    final context = messages.map(Map<String, dynamic>.from).toList();
    try {
      for (var loop = 0; loop <= maxLoops; loop++) {
        if (_interrupted) break;
        final finalReport = loop == maxLoops;
        if (finalReport &&
            context.isNotEmpty &&
            context.last['role'] == 'tool') {
          context.add(<String, dynamic>{
            'role': 'user',
            'content':
                '（内部提示：工具调用轮数已达上限 $maxLoops。本轮不再提供工具，'
                '请基于已有信息直接给出最终回答；信息不足时如实说明。）',
          });
        }

        final toolCalls = <int, _ToolCallAccumulator>{};
        final client = _clientFactory();
        _activeClient = client;
        try {
          await for (final wire in client.stream(
            context,
            tools: finalReport ? null : _tools,
            extra: _extra,
          )) {
            final event = wire.event;
            if (event is AgentSseDone) continue;
            emit(wire.raw);
            if (event is AgentToolCallDelta) {
              final call = toolCalls.putIfAbsent(
                event.index,
                _ToolCallAccumulator.new,
              );
              if (event.id != null) call.id = event.id;
              if (event.name != null) call.name = event.name;
              call.arguments.write(event.argumentsDelta);
            } else if (event is AgentToolCallsDelta) {
              for (final delta in event.calls) {
                final call = toolCalls.putIfAbsent(
                  delta.index,
                  _ToolCallAccumulator.new,
                );
                if (delta.id != null) call.id = delta.id;
                if (delta.name != null) call.name = delta.name;
                call.arguments.write(delta.argumentsDelta);
              }
            }
          }
        } catch (error) {
          if (!_interrupted) {
            _emitNote(emit, '⚠️ LLM 调用失败：$error');
          }
          break;
        } finally {
          _activeClient = null;
        }

        if (_interrupted) break;
        if (toolCalls.isEmpty) break;
        if (finalReport) {
          _emitNote(emit, '⚠️ 已达到工具调用上限，已停止继续调用工具');
          break;
        }

        context.add(<String, dynamic>{
          'role': 'assistant',
          'content': null,
          'tool_calls': <Map<String, dynamic>>[
            for (final index in toolCalls.keys.toList()..sort())
              <String, dynamic>{
                'id': toolCalls[index]!.id ?? 'call_$index',
                'type': 'function',
                'function': <String, dynamic>{
                  'name': toolCalls[index]!.name ?? '',
                  'arguments': toolCalls[index]!.arguments.toString(),
                },
              },
          ],
        });

        for (final index in toolCalls.keys.toList()..sort()) {
          if (_interrupted) break;
          final call = toolCalls[index]!;
          final name = call.name ?? '';
          Map<String, dynamic> args = <String, dynamic>{};
          try {
            final decoded = jsonDecode(call.arguments.toString());
            if (decoded is Map) {
              args = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
          _emitNote(emit, '🔧 $name 执行中…');
          final result = await ToolDispatcher.execute(<String, dynamic>{
            'id': call.id ?? 'call_$index',
            'function': <String, dynamic>{
              'name': name,
              'arguments': jsonEncode(args),
            },
          });
          final content = result['content']?.toString() ?? '{}';
          final success = _resultSucceeded(content);
          _emitNote(
            emit,
            success ? '✅ 执行完成' : '⚠️ 执行失败，将根据结果修正重试',
          );
          context.add(<String, dynamic>{
            'role': 'tool',
            'tool_call_id': result['tool_call_id'],
            'content': content,
          });
        }
      }
    } finally {
      try {
        emit('data: [DONE]\n\n');
      } finally {
        _running = false;
        if (identical(current, this)) current = null;
      }
    }
  }

  void _emitNote(void Function(String wire) emit, String text) {
    final payload = jsonEncode(<String, dynamic>{
      'choices': <Map<String, dynamic>>[
        <String, dynamic>{
          'index': 0,
          'delta': <String, dynamic>{
            'content': '\n\n> $text\n\n',
          },
        },
      ],
    });
    emit('data: $payload\n\n');
  }

  bool _resultSucceeded(String content) {
    try {
      final decoded = jsonDecode(content);
      return decoded is Map && decoded['is_success'] == true;
    } catch (_) {
      debugPrint('[AgentRuntime] tool result is not JSON');
      return false;
    }
  }
}

class _ToolCallAccumulator {
  String? id;
  String? name;
  final StringBuffer arguments = StringBuffer();
}
