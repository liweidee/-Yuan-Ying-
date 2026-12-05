import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/agent_llm/models/agent_tool_result.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/tool_dispatcher.dart';

void main() {
  tearDown(AgentToolRegistry.instance.clear);

  test('normalizes legacy ok map', () {
    final result = AgentToolResult.normalize(<String, dynamic>{
      'ok': true,
      'value': 1,
    });
    expect(result.isSuccess, isTrue);
    expect((result.data as Map)['value'], 1);
  });

  test('normalizes explicit success and failure', () {
    final success = AgentToolResult.normalize(<String, dynamic>{
      'is_success': true,
      'verified_data': <String, dynamic>{'value': 2},
    });
    expect(success.isSuccess, isTrue);
    expect((success.data as Map)['value'], 2);

    final failure = AgentToolResult.normalize(<String, dynamic>{
      'is_success': false,
      'error_msg': 'boom',
    });
    expect(failure.isSuccess, isFalse);
    expect(failure.error, 'boom');
  });

  test('serializes stable protocol', () {
    final json =
        jsonDecode(
              jsonEncode(const AgentToolResult.success(42).toJson()),
            )
            as Map<String, dynamic>;
    expect(json['is_success'], isTrue);
    expect(json['verified_data'], 42);
  });

  test('cancels the active tool handler once', () async {
    var calls = 0;
    ToolDispatcher.setActiveCancelHandler(() async {
      calls++;
    });
    await ToolDispatcher.cancelActive();
    await ToolDispatcher.cancelActive();
    expect(calls, 1);
  });

  test('returns a stable failure when a tool times out', () async {
    AgentToolRegistry.instance.register(
      AgentTool(
        name: 'slow_test',
        description: 'slow',
        parameters: const <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        timeout: const Duration(milliseconds: 10),
        execute: (_) => Future<Object?>.delayed(
          const Duration(milliseconds: 100),
          () => 'late',
        ),
      ),
    );
    final result = await ToolDispatcher.execute(<String, dynamic>{
      'id': 'slow',
      'function': <String, dynamic>{
        'name': 'slow_test',
        'arguments': '{}',
      },
    });
    expect(result['content'], contains('工具执行超时'));
  });
}
