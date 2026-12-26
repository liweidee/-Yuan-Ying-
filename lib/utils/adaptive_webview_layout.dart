/// 内置 WebView 的页面排版，由实际发送给站点的 UA 决定。
///
/// 海阔规则会显式选择移动端或桌面 UA；服务端据此返回的 DOM 通常已经对应
/// 窄屏或固定宽度桌面布局。WebView 不能再把所有页面一律强行压成 100%。
enum WebViewContentProfile { mobile, desktop }

WebViewContentProfile webViewContentProfileForUserAgent(String userAgent) {
  final value = userAgent.trim();
  if (value.isNotEmpty &&
      RegExp(
        r'Android|iPhone|iPod|iPad|Mobile|Windows Phone|HarmonyOS',
        caseSensitive: false,
      ).hasMatch(value)) {
    return WebViewContentProfile.mobile;
  }
  return WebViewContentProfile.desktop;
}

/// 生成在 document-start/onLoadStop 都可重复执行的排版脚本。
///
/// - 移动页：`width=device-width`、页面宽 100%，禁止横向滚动并隐藏滚动条。
/// - 桌面页：不改 viewport/宽度，保留横向拖动，并把系统粗滚动条改成细的
///   半透明圆角条，避免 Windows 默认滚动条破坏页面观感。
String buildAdaptiveWebViewFitScript({
  required String userAgent,
  required String styleId,
}) {
  final mobile =
      webViewContentProfileForUserAgent(userAgent) ==
      WebViewContentProfile.mobile;
  return '''
(() => {
  const mobile = ${mobile ? 'true' : 'false'};
  const styleId = ${_jsString(styleId)};
  const apply = () => {
    const root = document.head || document.documentElement;
    if (!root) return;
    if (mobile) {
      let viewport = document.querySelector('meta[name="viewport"]');
      if (!viewport) {
        viewport = document.createElement('meta');
        viewport.name = 'viewport';
        root.appendChild(viewport);
      }
      viewport.setAttribute(
        'content',
        'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no'
      );
    }
    let style = document.getElementById(styleId);
    if (!style) {
      style = document.createElement('style');
      style.id = styleId;
      root.appendChild(style);
    }
    style.textContent = mobile
      ? `
        html, body {
          width: 100% !important;
          max-width: 100% !important;
          overflow-x: hidden !important;
          overscroll-behavior-x: none !important;
          scrollbar-width: none !important;
        }
        html::-webkit-scrollbar,
        body::-webkit-scrollbar,
        *::-webkit-scrollbar {
          width: 0 !important;
          height: 0 !important;
          display: none !important;
        }
      `
      : `
        html {
          scrollbar-width: thin !important;
          scrollbar-color: rgba(128, 136, 148, .48) transparent !important;
        }
        ::-webkit-scrollbar {
          width: 8px !important;
          height: 8px !important;
        }
        ::-webkit-scrollbar-track {
          background: transparent !important;
        }
        ::-webkit-scrollbar-thumb {
          background: rgba(128, 136, 148, .46) !important;
          border: 2px solid transparent !important;
          border-radius: 999px !important;
          background-clip: content-box !important;
        }
        ::-webkit-scrollbar-thumb:hover {
          background: rgba(105, 113, 126, .68) !important;
          border: 2px solid transparent !important;
          background-clip: content-box !important;
        }
        ::-webkit-scrollbar-corner {
          background: transparent !important;
        }
      `;
  };
  apply();
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', apply, {once: true});
  }
})();
''';
}

String _jsString(String value) {
  return '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';
}
