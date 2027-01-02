import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

const panDesktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const panMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

bool panUsesAppleWebStore([TargetPlatform? platform]) =>
    switch (platform ?? defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };

bool panCookiesSatisfyReadyWhen(
  String cookies,
  Map<dynamic, dynamic>? readyWhen,
) {
  if (cookies.trim().isEmpty) return false;
  if (readyWhen?['type']?.toString() != 'cookie_has') return true;
  final names = (readyWhen?['names'] as List? ?? const [])
      .map((e) => e.toString())
      .where((e) => e.isNotEmpty)
      .toList();
  if (names.isEmpty) return true;
  final present = cookies
      .split(';')
      .map((part) => part.split('=').first.trim())
      .where((name) => name.isNotEmpty)
      .toSet();
  return names.every(present.contains);
}

Duration panCookieSettleDelay({required bool onReadyUrl}) => onReadyUrl
    ? const Duration(milliseconds: 1500)
    : const Duration(seconds: 5);

InAppWebViewSettings panLoginWebSettings({
  String? provider,
  String? userAgent,
  bool desktopMode = true,
  bool isPopup = false,
  TargetPlatform? platform,
}) {
  final target = platform ?? defaultTargetPlatform;
  final apple = panUsesAppleWebStore(target);
  return InAppWebViewSettings(
    javaScriptEnabled: true,
    domStorageEnabled: true,
    allowFileAccess: false,
    allowContentAccess: false,
    useShouldOverrideUrlLoading: true,
    userAgent:
        userAgent ?? (desktopMode ? panDesktopUserAgent : panMobileUserAgent),
    preferredContentMode: desktopMode
        ? UserPreferredContentMode.DESKTOP
        : UserPreferredContentMode.MOBILE,
    useWideViewPort: true,
    loadWithOverviewMode: desktopMode,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
    thirdPartyCookiesEnabled: true,
    incognito:
        !apple &&
        !(provider == 'tianyi' && target == TargetPlatform.android) &&
        (!isPopup || target == TargetPlatform.windows),
    cacheEnabled: apple,
    saveFormData: false,
    supportZoom: true,
    builtInZoomControls: true,
    displayZoomControls: false,
    ignoresViewportScaleLimits: true,
    useOnRenderProcessGone: true,
    supportMultipleWindows: true,
    javaScriptCanOpenWindowsAutomatically: true,
  );
}

/// 与 Wenxi 桌面登录页一致的主文档视口修正脚本。
const panDesktopLoginViewportScript = r'''(() => {
  if (window.top !== window || location.protocol !== 'https:' ||
      window.__yuanyingPanDesktopViewport) return;
  window.__yuanyingPanDesktopViewport = true;
  const apply = () => {
    if (!document.head) return;
    const login = location.hostname === 'www.guangyapan.com' &&
      (location.hash.split('?')[0] === '#/oauth/login' ||
       location.pathname === '/oauth/login');
    const tianyiParent = location.origin === 'https://cloud.189.cn' &&
      location.pathname === '/web/login.html';
    const tianyi = tianyiParent || (location.origin === 'https://open.e.189.cn' &&
      location.pathname === '/api/logbox/separate/web/index.html');
    const content = login
      ? 'width=device-width,initial-scale=1,minimum-scale=0.5,maximum-scale=8,user-scalable=yes'
      : tianyi
      ? 'width=400,minimum-scale=0.1,maximum-scale=8,user-scalable=yes'
      : 'width=1280,minimum-scale=0.1,maximum-scale=8,user-scalable=yes';
    document.documentElement?.toggleAttribute('data-aster-guangya-login', login);
    document.documentElement?.toggleAttribute('data-aster-tianyi-login', tianyiParent);
    if (tianyiParent && !document.getElementById('aster-tianyi-login-layout')) {
      const style = document.createElement('style');
      style.id = 'aster-tianyi-login-layout';
      style.textContent = 'html[data-aster-tianyi-login] .main-contain{min-width:400px!important;width:100%!important;' +
        'display:flex!important;justify-content:center!important;align-items:flex-start!important;box-sizing:border-box;margin:0!important;padding:24px 0!important}' +
        'html[data-aster-tianyi-login] .main-contain>.main-center,html[data-aster-tianyi-login] .main-contain>.robot-bg{display:none!important}' +
        'html[data-aster-tianyi-login] .main-contain>.login-pannel{position:static!important;margin:0!important;transform:none!important;flex:none!important}' +
        'html[data-aster-tianyi-login] #J_narBar,html[data-aster-tianyi-login] .behind-content,' +
        'html[data-aster-tianyi-login] .footer-container,html[data-aster-tianyi-login] .ad-placeholder-blank{display:none!important}';
      document.head.appendChild(style);
    }
    if (login && !document.getElementById('aster-guangya-login-layout')) {
      const style = document.createElement('style');
      style.id = 'aster-guangya-login-layout';
      style.textContent = 'html[data-aster-guangya-login] #app{min-width:0!important;width:100%!important}' +
        'html[data-aster-guangya-login] #app>div{max-width:480px;margin-inline:auto;width:100%}';
      document.head.appendChild(style);
    }
    let tags = [...document.head.querySelectorAll('meta[name="viewport"]')];
    if (!tags.length) {
      const tag = document.createElement('meta');
      tag.name = 'viewport';
      document.head.appendChild(tag);
      tags = [tag];
    }
    for (const tag of tags) {
      if (tag.content !== content) tag.content = content;
    }
  };
  const install = () => {
    if (!document.head) return;
    apply();
    new MutationObserver(apply).observe(document.head, {
      childList: true, subtree: true, attributes: true,
      attributeFilter: ['name', 'content']
    });
  };
  if (document.head) install();
  else document.addEventListener('DOMContentLoaded', install, {once: true});
  window.addEventListener('hashchange', apply);
  window.addEventListener('popstate', apply);
})();''';

UserScript panDesktopLoginUserScript() => UserScript(
  source: panDesktopLoginViewportScript,
  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
  forMainFrameOnly: true,
);
