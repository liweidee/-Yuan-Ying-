typedef RemoteTokenRequest<T> = Future<T> Function(String token);
typedef RemoteTokenRefresher = Future<String?> Function(
  String requestUrl,
  String rejectedToken,
);

/// 登录态失效，且自动重新登录未能恢复会话。
class RemoteAuthException implements Exception {
  const RemoteAuthException([this.message = '登录已过期，请重新登录']);

  final String message;

  @override
  String toString() => message;
}

/// 对使用 Bearer/Token 的远端请求执行一次透明的重新登录重试。
///
/// 只有首次请求被判定为登录失效时才调用 [onUnauthorized]。刷新成功后会使用
/// 新 token 重试一次；刷新失败、返回空 token，或重试仍然未授权时才抛出
/// [RemoteAuthException]，避免页面把普通网络错误误报为登录过期。
abstract final class RemoteTokenSession {
  static Future<T> request<T>({
    required String token,
    required String requestUrl,
    required RemoteTokenRequest<T> send,
    required bool Function(T response) isUnauthorized,
    RemoteTokenRefresher? onUnauthorized,
  }) async {
    final firstResponse = await send(token);
    if (!isUnauthorized(firstResponse)) return firstResponse;

    final refreshedToken = await onUnauthorized?.call(requestUrl, token);
    if (refreshedToken == null ||
        refreshedToken.isEmpty ||
        refreshedToken == token) {
      throw const RemoteAuthException();
    }

    final retriedResponse = await send(refreshedToken);
    if (isUnauthorized(retriedResponse)) {
      throw const RemoteAuthException();
    }
    return retriedResponse;
  }
}
