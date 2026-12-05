class PushRoutePlan {
  const PushRoutePlan({
    required this.route,
    required this.arguments,
  });

  final String route;
  final Map<String, Object?> arguments;
}

class PushPlanResult {
  const PushPlanResult._({
    this.plan,
    this.errorCode,
    this.errorMessage,
  });

  const PushPlanResult.success(PushRoutePlan plan) : this._(plan: plan);

  const PushPlanResult.failure(String code, String message)
    : this._(errorCode: code, errorMessage: message);

  final PushRoutePlan? plan;
  final String? errorCode;
  final String? errorMessage;

  bool get isSuccess => plan != null;
}
