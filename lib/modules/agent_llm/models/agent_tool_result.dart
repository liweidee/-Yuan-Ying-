// lib/modules/agent_llm/models/agent_tool_result.dart

/// 模型工具调用的统一结果。
///
/// 工具内部可以继续返回业务 Map，Dispatcher 会统一包装成该协议，
/// 使模型能稳定读取成功、错误和业务数据。
class AgentToolResult {
  const AgentToolResult._({
    required this.isSuccess,
    this.data,
    this.error,
  });

  const AgentToolResult.success(Object? data)
    : this._(isSuccess: true, data: data);

  const AgentToolResult.failure(String error)
    : this._(isSuccess: false, error: error);

  final bool isSuccess;
  final Object? data;
  final String? error;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'is_success': isSuccess,
    if (error != null) 'error_msg': error,
    if (data != null) 'verified_data': data,
  };

  /// 兼容工具直接返回旧的业务 Map。
  static AgentToolResult normalize(Object? value) {
    if (value is AgentToolResult) return value;
    if (value is Map) {
      final success = value['is_success'];
      if (success is bool) {
        final data = value['verified_data'] ?? value['result'];
        return success
            ? AgentToolResult.success(data)
            : AgentToolResult.failure(
                value['error_msg']?.toString() ?? '工具执行失败',
              );
      }
      final ok = value['ok'];
      if (ok is bool) {
        return ok
            ? AgentToolResult.success(value)
            : AgentToolResult.failure(
                value['error']?.toString() ?? '工具执行失败',
              );
      }
    }
    return AgentToolResult.success(value);
  }
}
