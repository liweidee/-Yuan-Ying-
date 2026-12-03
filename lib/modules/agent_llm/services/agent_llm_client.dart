// lib/modules/agent_llm/services/agent_llm_client.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:yuanying/modules/agent_llm/services/agent_stream_parser.dart';

class AgentLlmWire {
  const AgentLlmWire(this.raw, this.event);
  final String raw;
  final AgentSseEvent? event;
}

class AgentLlmException implements Exception {
  const AgentLlmException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// OpenAI 兼容流式客户端。每个实例持有一个独立连接，可被主动中止。
class AgentLlmClient {
  AgentLlmClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
  });

  final String baseUrl;
  final String apiKey;
  final String model;

  HttpClientRequest? _request;
  bool _interrupted = false;

  bool get interrupted => _interrupted;

  void interrupt() {
    _interrupted = true;
    try {
      _request?.abort();
    } catch (_) {}
  }

  Stream<AgentLlmWire> stream(
    List<Map<String, dynamic>> messages, {
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extra,
  }) async* {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.openUrl(
        'POST',
        Uri.parse(_endpointOf(baseUrl)),
      );
      _request = request;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'text/event-stream')
        ..contentType = ContentType.json;
      if (apiKey.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $apiKey',
        );
      }
      final bytes = utf8.encode(
        jsonEncode(<String, dynamic>{
          ...?extra,
          'model': model,
          'messages': messages,
          'stream': true,
          if (tools != null && tools.isNotEmpty) 'tools': tools,
        }),
      );
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await utf8.decoder.bind(response).join();
        throw AgentLlmException(
          '上游 API ${response.statusCode}：${_errorSnippet(body)}',
        );
      }
      await for (final line
          in response
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())) {
        if (_interrupted) break;
        final trimmed = line.trim();
        if (!trimmed.startsWith('data:')) continue;
        final payload = trimmed.substring(5).trim();
        yield AgentLlmWire(
          'data: $payload\n\n',
          _parseSafely(payload),
        );
      }
    } on SocketException {
      if (!_interrupted) rethrow;
    } finally {
      _request = null;
      client.close(force: true);
    }
  }

  static String _endpointOf(String base) {
    final normalized = base.trim().replaceAll(RegExp(r'/+$'), '');
    return '$normalized/chat/completions';
  }

  static AgentSseEvent? _parseSafely(String payload) {
    try {
      return parseAgentSseData(payload);
    } catch (_) {
      return null;
    }
  }

  static String _errorSnippet(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        final message = error is Map ? error['message'] : error;
        final text = message?.toString().trim();
        if (text != null && text.isNotEmpty) {
          return text.length > 300 ? '${text.substring(0, 300)}…' : text;
        }
      }
    } catch (_) {}
    final text = body.trim();
    return text.length > 300 ? '${text.substring(0, 300)}…' : text;
  }
}
