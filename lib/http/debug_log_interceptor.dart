import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:get/get.dart';
import 'package:yuanying/services/debug_log_service.dart';

const String debugLogRequestIdKey = '_debugLogRequestId';
const String debugLogStartedAtKey = '_debugLogStartedAtUs';

class DebugLogInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.uri.scheme.startsWith('http') &&
        Get.isRegistered<DebugLogService>()) {
      // ===== 从 extra 读取来源，默认为 't4' =====
      final source = options.extra['source'] as String? ?? 't4';

      final requestId = DebugLogService.instance.logRequest(
        method: options.method,
        url: options.uri.toString(),
        headers: options.headers.map((k, v) => MapEntry(k, v.toString())),
        requestBody: _getRequestBody(options),
        source: source,
      );
      options.extra[debugLogRequestIdKey] = requestId;
      options.extra[debugLogStartedAtKey] =
          DateTime.now().microsecondsSinceEpoch;
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (response.requestOptions.uri.scheme.startsWith('http') &&
        Get.isRegistered<DebugLogService>()) {
      final source = response.requestOptions.extra['source'] as String? ?? 't4';

      DebugLogService.instance.logResponse(
        url: response.requestOptions.uri.toString(),
        method: response.requestOptions.method,
        requestId:
            response.requestOptions.extra[debugLogRequestIdKey] as String?,
        responseHeaders: response.headers.map.map(
          (key, value) => MapEntry(key, value.join(',')),
        ),
        statusCode: response.statusCode,
        responseBody: _getResponseBody(response),
        responseSize: response.data is List<int>
            ? (response.data as List<int>).length
            : null,
        durationMs: _durationMs(response.requestOptions),
        source: source,
      );
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.requestOptions.uri.scheme.startsWith('http') &&
        Get.isRegistered<DebugLogService>()) {
      final source = err.requestOptions.extra['source'] as String? ?? 't4';

      DebugLogService.instance.logResponse(
        url: err.requestOptions.uri.toString(),
        method: err.requestOptions.method,
        requestId: err.requestOptions.extra[debugLogRequestIdKey] as String?,
        responseHeaders: err.response?.headers.map.map(
          (key, value) => MapEntry(key, value.join(',')),
        ),
        statusCode: err.response?.statusCode,
        responseBody: err.response == null
            ? null
            : _getResponseBody(err.response!),
        durationMs: _durationMs(err.requestOptions),
        error: '${err.type.name}: ${err.message ?? err.error ?? 'unknown'}',
        source: source,
      );
    }
    handler.next(err);
  }

  String? _getRequestBody(RequestOptions options) {
    if (options.data == null) return null;
    if (options.data is String) return options.data as String;
    if (options.data is Map || options.data is List) {
      try {
        return jsonEncode(options.data);
      } catch (_) {
        return options.data.toString();
      }
    }
    if (options.data is FormData) {
      return '[FormData]';
    }
    return '[binary data]';
  }

  String? _getResponseBody(Response response) {
    if (response.data == null) return null;
    if (response.data is String) return response.data as String;
    if (response.data is Map || response.data is List) {
      try {
        return jsonEncode(response.data);
      } catch (_) {
        return response.data.toString();
      }
    }
    if (response.data is List<int>) {
      return '[binary data, ${(response.data as List<int>).length} bytes]';
    }
    return response.data.toString();
  }

  int? _durationMs(RequestOptions options) {
    final startedAt = options.extra[debugLogStartedAtKey];
    if (startedAt is! int) return null;
    return ((DateTime.now().microsecondsSinceEpoch - startedAt) / 1000).round();
  }
}
