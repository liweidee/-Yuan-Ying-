enum PanLoginMethod { sms, password, web, manual }

/// 源影真正实现并验收过的宿主登录方式。
///
/// 驱动 `loginModes` 只是协议能力，不能直接生成 UI。这里按 Wenxi 的
/// `PasswordLoginFlow` / WebLoginPage 平台分流做交集：只有驱动支持且宿主
/// 有完整登录页与状态机的入口才会显示，避免伪造按钮或把高级桥接方式
/// 错当成普通表单。
class PanLoginRoute {
  const PanLoginRoute({
    required this.provider,
    required this.defaultMethod,
    required this.methods,
    this.manualMode,
  });

  final String provider;
  final PanLoginMethod defaultMethod;
  final List<PanLoginMethod> methods;

  /// 直填凭据时交给驱动的 mode：`cookie` 或 `token`。
  final String? manualMode;

  bool get supportsManual =>
      manualMode != null && methods.contains(PanLoginMethod.manual);

  String label(PanLoginMethod method) {
    if (provider == 'baidu' && method == PanLoginMethod.sms) {
      return '手机号或扫码登录';
    }
    return switch (method) {
      PanLoginMethod.sms => '手机号登录',
      PanLoginMethod.password => '账号密码登录',
      PanLoginMethod.web => '网页登录',
      PanLoginMethod.manual =>
        manualMode == 'cookie' ? '填写 Cookie' : '填写 Token',
    };
  }

  String switchLabel(PanLoginMethod method) {
    if (provider == 'baidu' && method == PanLoginMethod.sms) {
      return '切换手机号或扫码登录';
    }
    return switch (method) {
      PanLoginMethod.sms => '切换手机号登录',
      PanLoginMethod.password => '切换账号密码登录',
      PanLoginMethod.web => '网页登录',
      PanLoginMethod.manual => manualMode == 'cookie' ? '手动提交' : '填写凭据',
    };
  }
}

PanLoginRoute resolvePanLoginRoute({
  required String provider,
  required List<String> driverModes,
}) {
  final modes = driverModes.toSet();
  bool has(String mode) => modes.contains(mode);

  final manualMode = has('cookie')
      ? 'cookie'
      : has('token')
      ? 'token'
      : null;

  late final PanLoginMethod defaultMethod;
  final preferred = <PanLoginMethod>[];
  switch (provider) {
    case 'quark':
    case 'wopan':
      defaultMethod = PanLoginMethod.sms;
      preferred.addAll(const [
        PanLoginMethod.sms,
        PanLoginMethod.web,
        PanLoginMethod.manual,
      ]);
    case 'guangya':
      defaultMethod = PanLoginMethod.sms;
      preferred.addAll(const [
        PanLoginMethod.sms,
        PanLoginMethod.password,
        PanLoginMethod.web,
        PanLoginMethod.manual,
      ]);
    case 'xunlei':
      defaultMethod = PanLoginMethod.password;
      preferred.addAll(const [
        PanLoginMethod.password,
        PanLoginMethod.sms,
        PanLoginMethod.web,
      ]);
    case '123':
    case 'lanzou':
    case 'tianyi':
    case 'ctfile':
    case 'feijipan':
    case 'pikpak':
    case 'ilanzou':
      defaultMethod = PanLoginMethod.password;
      preferred.addAll(const [
        PanLoginMethod.password,
        PanLoginMethod.web,
        PanLoginMethod.manual,
      ]);
    case 'baidu':
      defaultMethod = PanLoginMethod.sms;
      preferred.addAll(const [
        PanLoginMethod.sms,
        PanLoginMethod.web,
        PanLoginMethod.manual,
      ]);
    case 'aliyun':
    case 'uc':
    case 'c139':
    case '115':
    case 'weiyun':
    default:
      defaultMethod = has('password')
          ? PanLoginMethod.password
          : has('web')
          ? PanLoginMethod.web
          : has('sms')
          ? PanLoginMethod.sms
          : PanLoginMethod.manual;
      preferred.addAll(const [
        PanLoginMethod.password,
        PanLoginMethod.web,
        PanLoginMethod.sms,
        PanLoginMethod.manual,
      ]);
  }

  bool available(PanLoginMethod method) => switch (method) {
    PanLoginMethod.sms => has('sms'),
    PanLoginMethod.password => has('password'),
    PanLoginMethod.web => has('web'),
    PanLoginMethod.manual => manualMode != null,
  };

  var methods = preferred.where(available).toList(growable: false);
  if (methods.isEmpty && has('web')) {
    methods = const [PanLoginMethod.web];
  }
  if (methods.isEmpty) {
    throw StateError('pan-driver 未声明可用的登录方式：$provider');
  }
  final selected = methods.contains(defaultMethod)
      ? defaultMethod
      : methods.first;
  return PanLoginRoute(
    provider: provider,
    defaultMethod: selected,
    methods: List.unmodifiable(methods),
    manualMode: manualMode,
  );
}
