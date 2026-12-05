import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/agent_llm/services/agent_llm_client.dart';
import 'package:yuanying/modules/agent_llm/services/agent_runtime.dart';
import 'package:yuanying/modules/agent_llm/services/agent_stream_parser.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';

class _MockClient extends AgentLlmClient {
  _MockClient(this.turns)
    : super(baseUrl: 'http://mock/v1', apiKey: 'k', model: 'm');

  final List<List<String>> turns;
  final List<List<Map<String, dynamic>>> captures = [];

  @override
  Stream<AgentLlmWire> stream(
    List<Map<String, dynamic>> messages, {
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extra,
  }) {
    captures.add(messages.map(Map<String, dynamic>.from).toList());
    final payloads = turns.removeAt(0);
    return Stream<AgentLlmWire>.fromIterable(
      payloads.map((payload) {
        return AgentLlmWire(
          'data: $payload\n\n',
          payload == '[DONE]'
              ? const AgentSseDone()
              : parseAgentSseData(payload),
        );
      }),
    );
  }
}

void main() {
  tearDown(() {
    AgentToolRegistry.instance.clear();
    AgentRuntime.current = null;
  });

  test('streams content and emits one done marker', () async {
    final client = _MockClient([
      [
        '{"choices":[{"delta":{"content":"hello"}}]}',
        '[DONE]',
      ],
    ]);
    final runtime = AgentRuntime(
      clientFactory: () => client,
      tools: const <Map<String, dynamic>>[],
    );
    final output = <String>[];
    await runtime.run(
      messages: <Map<String, dynamic>>[
        <String, dynamic>{'role': 'user', 'content': 'hi'},
      ],
      emit: output.add,
    );
    expect(output.join(), contains('hello'));
    expect(output.where((line) => line == 'data: [DONE]\n\n').length, 1);
    expect(runtime.running, isFalse);
    expect(AgentRuntime.current, isNull);
  });

  test('executes tool and feeds result into next turn', () async {
    AgentToolRegistry.instance.register(
      AgentTool(
        name: 'test_echo',
        description: 'echo',
        parameters: const <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        execute: (args) async => <String, dynamic>{'ok': true, 'value': 'x'},
      ),
    );
    final client = _MockClient([
      [
        '{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1",'
            '"function":{"name":"test_echo","arguments":"{}"}}]}}]}',
        '[DONE]',
      ],
      [
        '{"choices":[{"delta":{"content":"done"}}]}',
        '[DONE]',
      ],
    ]);
    final runtime = AgentRuntime(
      clientFactory: () => client,
      tools: AgentToolRegistry.instance.toolDefinitions,
    );
    await runtime.run(
      messages: <Map<String, dynamic>>[
        <String, dynamic>{'role': 'user', 'content': 'run'},
      ],
      emit: (_) {},
    );
    expect(client.captures.length, 2);
    expect(client.captures.last.last['role'], 'tool');
    expect(client.captures.last.last['content'], contains('"is_success":true'));
  });
}
