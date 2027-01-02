import 'package:yuanying/services/pan_driver/pan_driver_client.dart';

typedef PanLoginCompletion = Future<void> Function(PanLoginResult result);

class PanLoginAccount {
  const PanLoginAccount({required this.name});

  final String name;

  factory PanLoginAccount.fromJson(Map<dynamic, dynamic> json) =>
      PanLoginAccount(
        name: json['name']?.toString() ?? json['nickname']?.toString() ?? '',
      );
}

class PanLoginResult {
  const PanLoginResult({
    required this.credentials,
    required this.account,
  });

  final Map<String, dynamic> credentials;
  final PanLoginAccount account;
}

class PanLoginStep {
  const PanLoginStep._({
    required this.kind,
    this.flowId = '',
    this.web,
    this.message,
    this.data = const {},
    this.result,
  });

  final String kind;
  final String flowId;
  final Map<String, dynamic>? web;
  final String? message;
  final Map<String, dynamic> data;
  final PanLoginResult? result;

  bool get isDone => kind == 'done';
  bool get isWeb => kind == 'web';

  factory PanLoginStep.fromResponse(
    Map<String, dynamic> response, {
    String flowId = '',
  }) {
    final kind = response['kind']?.toString() ?? '';
    if (kind == 'done') {
      final rawCredentials = response['credentials'];
      final credentials = rawCredentials is Map
          ? Map<String, dynamic>.from(rawCredentials)
          : const <String, dynamic>{};
      if (credentials.isEmpty) {
        throw const PanDriverException(
          code: 'invalid_response',
          message: '登录完成但未返回有效凭据',
        );
      }
      final rawAccount = response['account'];
      return PanLoginStep._(
        kind: kind,
        flowId: response['flowId']?.toString() ?? flowId,
        result: PanLoginResult(
          credentials: credentials,
          account: PanLoginAccount.fromJson(
            rawAccount is Map ? rawAccount : const {},
          ),
        ),
      );
    }
    final web = response['web'];
    return PanLoginStep._(
      kind: kind,
      flowId: response['flowId']?.toString() ?? flowId,
      web: web is Map ? Map<String, dynamic>.from(web) : null,
      message: response['message']?.toString(),
      data: Map<String, dynamic>.from(response),
    );
  }
}

class PanLoginCoordinator {
  PanLoginCoordinator({PanDriverClient? client})
    : _client = client ?? PanDriverClient.instance;

  final PanDriverClient _client;
  String? _provider;
  String? _flowId;

  String? get activeFlowId => _flowId;

  Future<PanLoginStep> start(
    String provider,
    String mode, {
    Map<String, dynamic> input = const {},
  }) async {
    _provider = provider;
    _flowId = null;
    try {
      final data = await _client.loginStart(provider, mode, input: input);
      final step = PanLoginStep.fromResponse(data);
      if (!step.isDone) _flowId = step.flowId;
      return step;
    } on PanDriverException catch (error) {
      final web = error.web;
      if (error.code != 'need_web' || web == null) rethrow;
      final flowId = web['flowId']?.toString() ?? '';
      _flowId = flowId;
      return PanLoginStep._(
        kind: 'web',
        flowId: flowId,
        web: web,
        message: error.message,
        data: web,
      );
    }
  }

  Future<PanLoginStep> poll({
    required String flowId,
    Map<String, dynamic> input = const {},
  }) async {
    final provider = _provider;
    if (provider == null || _flowId != flowId) {
      throw const PanDriverException(
        code: 'flow_expired',
        message: '登录会话已失效，请重新开始',
      );
    }
    try {
      final data = await _client.loginPoll(
        provider,
        flowId,
        input: input,
      );
      final step = PanLoginStep.fromResponse(data, flowId: flowId);
      if (step.isDone) {
        _flowId = null;
        _provider = null;
      } else if (step.flowId.isNotEmpty) {
        _flowId = step.flowId;
      }
      return step;
    } on PanDriverException catch (error) {
      final web = error.web;
      if (error.code != 'need_web' || web == null) rethrow;
      return PanLoginStep._(
        kind: 'web',
        flowId: web['flowId']?.toString() ?? flowId,
        web: web,
        message: error.message,
        data: web,
      );
    }
  }

  void cancel() {
    _provider = null;
    _flowId = null;
  }
}
