import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/debug_log_service.dart';

void main() {
  test('requestId 配对慢响应并保留完整结构化记录', () {
    final service = DebugLogService()..enabled.value = true;
    final requestId = service.logRequest(
      method: 'GET',
      url: 'https://example.com/api/home',
      headers: const {
        'Authorization': 'Bearer secret',
        'Accept': 'application/json',
      },
      source: 't4',
    );

    service.logResponse(
      requestId: requestId,
      method: 'GET',
      url: 'https://example.com/api/home',
      statusCode: 200,
      responseHeaders: const {'content-type': 'application/json'},
      responseBody: '{"ok":true}',
      responseSize: 11,
      durationMs: 8500,
      source: 't4',
    );

    final records = service.recentEntries;
    expect(records, hasLength(1));
    expect(records.single.requestId, requestId);
    expect(records.single.statusCode, 200);
    expect(records.single.durationMs, 8500);
    expect(
      records.single.responseHeaders,
      containsPair('content-type', 'application/json'),
    );
    expect(
      records.single.toJson()['headers'],
      containsPair('Authorization', '***'),
    );
  });

  test('旧调用不带 requestId 时仍按来源链路配对', () {
    final service = DebugLogService()
      ..enabled.value = true
      ..logRequest(
        method: 'GET',
        url: 'https://example.com/list',
        source: 'drpy2',
      )
      ..logResponse(
        method: 'GET',
        url: 'https://example.com/list',
        statusCode: 500,
        error: 'server error',
        source: 'drpy2',
      );

    expect(service.recentEntries, hasLength(1));
    expect(service.recentEntries.single.statusCode, 500);
    expect(service.recentEntries.single.error, 'server error');
  });

  test('flush 不会清掉仍在等待响应的请求', () async {
    final service = DebugLogService()..enabled.value = true;
    final requestId = service.logRequest(
      method: 'GET',
      url: 'https://example.com/slow',
      source: 't4',
    );
    await service.flushPending();
    expect(service.recentEntries, isEmpty);

    service.logResponse(
      requestId: requestId,
      method: 'GET',
      url: 'https://example.com/slow',
      statusCode: 200,
      durationMs: 12000,
      source: 't4',
    );
    expect(service.recentEntries, hasLength(1));
    expect(service.recentEntries.single.requestId, requestId);
    expect(service.recentEntries.single.durationMs, 12000);
  });

  test('实时内存预览截断大响应，不改变磁盘记录构造', () {
    final entry = DebugLogEntry(
      timestamp: DateTime.now(),
      method: 'GET',
      url: 'https://example.com/large',
      responseBody: 'x' * 50000,
      source: 't4',
    );
    final preview = entry.forRecentPreview();
    expect(preview.responseBody!.length, lessThan(33000));
    expect(preview.responseBody, contains('truncated'));
    expect(entry.responseBody!.length, 50000);
    expect(entry.toJson()['responseBody'], hasLength(50000));
  });
}
