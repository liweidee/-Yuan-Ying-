import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/agent_llm/services/agent_stream_parser.dart';

void main() {
  test('parses content and reasoning', () {
    expect(
      parseAgentSseData(
        '{"choices":[{"delta":{"content":"你好"}}]}',
      ),
      isA<AgentContentDelta>(),
    );
    expect(
      parseAgentSseData(
        '{"choices":[{"delta":{"reasoning_content":"思考"}}]}',
      ),
      isA<AgentReasoningDelta>(),
    );
  });

  test('parses tool call fragments', () {
    final event = parseAgentSseData(
      '{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1",'
      '"function":{"name":"sandbox_status","arguments":"{}"}}]}}]}',
    );
    expect(event, isA<AgentToolCallDelta>());
    final toolCall = event! as AgentToolCallDelta;
    expect(toolCall.id, 'call_1');
    expect(toolCall.name, 'sandbox_status');
    expect(toolCall.argumentsDelta, '{}');
  });

  test('parses done and malformed data safely', () {
    expect(parseAgentSseData('[DONE]'), isA<AgentSseDone>());
    expect(parseAgentSseData('{bad json'), isNull);
    expect(parseAgentSseData('{"choices":[]}'), isNull);
  });

  test('parses multiple tool calls in one delta', () {
    final event = parseAgentSseData(
      '{"choices":[{"delta":{"tool_calls":['
      '{"index":0,"id":"a","function":{"name":"sandbox_status",'
      '"arguments":"{}"}},'
      '{"index":1,"id":"b","function":{"name":"run_script",'
      '"arguments":"{}"}}]}}]}',
    );
    expect(event, isA<AgentToolCallsDelta>());
    expect((event! as AgentToolCallsDelta).calls.length, 2);
  });
}
