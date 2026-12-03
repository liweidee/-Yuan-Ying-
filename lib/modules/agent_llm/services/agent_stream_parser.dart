// lib/modules/agent_llm/services/agent_stream_parser.dart

import 'dart:convert';

sealed class AgentSseEvent {
  const AgentSseEvent();
}

class AgentContentDelta extends AgentSseEvent {
  const AgentContentDelta(this.text);
  final String text;
}

class AgentReasoningDelta extends AgentSseEvent {
  const AgentReasoningDelta(this.text);
  final String text;
}

class AgentToolCallDelta extends AgentSseEvent {
  const AgentToolCallDelta({
    required this.index,
    this.id,
    this.name,
    this.argumentsDelta = '',
  });

  final int index;
  final String? id;
  final String? name;
  final String argumentsDelta;
}

class AgentToolCallsDelta extends AgentSseEvent {
  const AgentToolCallsDelta(this.calls);
  final List<AgentToolCallDelta> calls;
}

class AgentSseFinish extends AgentSseEvent {
  const AgentSseFinish(this.reason);
  final String reason;
}

class AgentSseDone extends AgentSseEvent {
  const AgentSseDone();
}

AgentSseEvent? parseAgentSseData(String payload) {
  final text = payload.trim();
  if (text.isEmpty) return null;
  if (text == '[DONE]') return const AgentSseDone();
  dynamic decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final choices = decoded['choices'];
  if (choices is! List || choices.isEmpty) return null;
  final choice = choices.first;
  if (choice is! Map) return null;
  final delta = choice['delta'];
  if (delta is Map) {
    final content = delta['content'];
    if (content is String && content.isNotEmpty) {
      return AgentContentDelta(content);
    }
    final reasoning = delta['reasoning_content'] ?? delta['reasoning'];
    if (reasoning is String && reasoning.isNotEmpty) {
      return AgentReasoningDelta(reasoning);
    }
    final toolCalls = delta['tool_calls'];
    if (toolCalls is List && toolCalls.isNotEmpty) {
      final parsed = <AgentToolCallDelta>[];
      for (final toolCall in toolCalls) {
        if (toolCall is! Map) continue;
        final function = toolCall['function'];
        parsed.add(
          AgentToolCallDelta(
            index: (toolCall['index'] as num?)?.toInt() ?? 0,
            id: toolCall['id']?.toString(),
            name: function is Map ? function['name']?.toString() : null,
            argumentsDelta: function is Map && function['arguments'] is String
                ? function['arguments'] as String
                : function is Map && function['arguments'] is Map
                ? jsonEncode(function['arguments'])
                : '',
          ),
        );
      }
      if (parsed.length == 1) return parsed.single;
      if (parsed.isNotEmpty) return AgentToolCallsDelta(parsed);
    }
  }
  final finish = choice['finish_reason'];
  if (finish is String && finish.isNotEmpty) {
    return AgentSseFinish(finish);
  }
  return null;
}
