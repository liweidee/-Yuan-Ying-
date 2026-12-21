part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的无状态网络参数和响应编解码。
abstract final class HikerHostNetworkCodec {
  static String sameOriginReferer(Uri uri) {
    if (!uri.hasAuthority || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '';
    }
    return '${uri.scheme}://${uri.authority}/';
  }

  static bool isTlsHandshakeFailure(DioException error) {
    final nested = error.error;
    final text = '${error.message}\n$nested'.toLowerCase();
    return nested is HandshakeException ||
        text.contains('handshakeexception') ||
        text.contains('connection terminated during handshake');
  }

  /// 部分站点会主动断开空闲/复用的 HTTP 连接，OkHttp 会重试，Dart 默认不会。
  /// 这里只对幂等的 GET/HEAD 重试，避免 POST 被重复提交。
  static bool isRetryableConnectionClose(DioException error) {
    final nested = error.error;
    final text = '${error.message}\n$nested'.toLowerCase();
    return text.contains('connection closed before full header') ||
        text.contains('connection closed while receiving data') ||
        text.contains('connection reset by peer') ||
        text.contains('connection terminated unexpectedly') ||
        text.contains('empty reply from server');
  }

  static String decodeResponse(List<int> bytes, String? contentType) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3));
    }
    var charset = RegExp(
      r'''charset\s*=\s*["']?([^;"'\s]+)''',
      caseSensitive: false,
    ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
    if (charset == null) {
      final preview = latin1.decode(
        bytes.take(1024).toList(growable: false),
      );
      charset = RegExp(
        r'''charset\s*=\s*["']?([^"'\s/>]+)''',
        caseSensitive: false,
      ).firstMatch(preview)?.group(1)?.toLowerCase();
    }
    if (charset == 'gbk' || charset == 'gb2312' || charset == 'gb18030') {
      try {
        return utf8.decode(bytes);
      } on FormatException {
        return const GbkCodec(allowInvalid: true).decode(bytes);
      }
    }
    if (charset == 'iso-8859-1' || charset == 'latin1') {
      return latin1.decode(bytes);
    }
    if (charset != null) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return const GbkCodec(allowInvalid: true).decode(bytes);
    }
  }

  static Map<String, String> stringHeaders(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) entry.key.toString(): entry.value.toString(),
    };
  }

  static Duration timeout(Map<String, dynamic> options) {
    final value = options['timeout'];
    final milliseconds = value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '');
    if (milliseconds == null || milliseconds <= 0) {
      // Hiker 883 的 JS fetch 默认超时为 10 秒。
      return const Duration(seconds: 10);
    }
    return Duration(milliseconds: milliseconds);
  }
}
