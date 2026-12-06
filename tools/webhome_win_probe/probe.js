(function () {
  'use strict';
  var panelId = '__win_webhome_probe';
  var results = [];

  function rec(name, ok, detail) {
    results.push({
      name: name,
      ok: !!ok,
      detail: detail == null ? '' : String(detail)
    });
  }

  function render(status) {
    var old = document.getElementById(panelId);
    if (old) old.remove();
    var pass = results.filter(function (item) { return item.ok; }).length;
    var failed = results.length - pass;
    var panel = document.createElement('section');
    panel.id = panelId;
    panel.style.cssText = [
      'position:fixed',
      'left:12px',
      'right:12px',
      'top:12px',
      'z-index:2147483647',
      'max-height:48vh',
      'overflow:auto',
      'margin:0',
      'padding:12px',
      'border:2px solid ' + (failed ? '#d93025' : '#138a48'),
      'border-radius:10px',
      'background:' + (failed ? '#fff1f0' : '#effbf3'),
      'color:' + (failed ? '#8a1c1c' : '#0b5f34'),
      'font:12px/1.45 Consolas,monospace',
      'box-shadow:0 6px 24px rgba(0,0,0,.28)'
    ].join(';');

    var title = document.createElement('div');
    title.style.cssText =
      'display:flex;align-items:center;gap:12px;margin-bottom:8px';
    var heading = document.createElement('strong');
    heading.textContent =
      '源影 WebHome 自检 · ' + (status || 'running') +
      ' · PASS=' + pass + ' FAIL=' + failed;
    heading.style.cssText = 'flex:1;font:700 14px/1.3 sans-serif';
    var close = document.createElement('button');
    close.type = 'button';
    close.textContent = '关闭';
    close.style.cssText =
      'border:1px solid currentColor;border-radius:6px;' +
      'background:transparent;color:inherit;padding:3px 9px;cursor:pointer';
    close.onclick = function () { panel.remove(); };
    title.appendChild(heading);
    title.appendChild(close);

    var body = document.createElement('pre');
    body.style.cssText = 'margin:0;white-space:pre-wrap;word-break:break-word';
    body.textContent = results.map(function (item) {
      return (item.ok ? 'PASS ' : 'FAIL ') + item.name +
        (item.detail ? ' :: ' + item.detail : '');
    }).join('\n');

    panel.appendChild(title);
    panel.appendChild(body);
    (document.body || document.documentElement).appendChild(panel);
    document.documentElement.setAttribute(
      'data-win-webhome-probe',
      failed ? 'fail' : 'pass'
    );
    try {
      console.log('[webhome-selftest] ' + heading.textContent + '\n' +
        body.textContent);
    } catch (_) {}
  }

  function cssValue(name) {
    try {
      return getComputedStyle(document.documentElement)
        .getPropertyValue(name).trim();
    } catch (_) {
      return '';
    }
  }

  function boolDetail(value) {
    return value === true ? 'true' : String(value);
  }

  // 先同步显示，确保可以区分“扩展未注入”和“后续 API 检查失败”。
  rec('扩展脚本已执行', true, new Date().toLocaleTimeString());
  render('running');

  (async function run() {
    try {
      rec('window.__fmExt', window.__fmExt === true, boolDetail(window.__fmExt));
      rec(
        'fm / ds 命名空间',
        !!window.fm && !!window.ds,
        'fm=' + !!window.fm + ', ds=' + !!window.ds
      );
      rec(
        'GM 包装函数',
        ['GM_addStyle', 'GM_log', 'GM_getValue', 'GM_setValue',
          'GM_deleteValue', 'GM_xmlhttpRequest'].every(function (name) {
          return typeof window[name] === 'function';
        }),
        typeof window.GM_getValue
      );

      if (window.GM_addStyle) {
        var style1 = window.GM_addStyle('#__win_webhome_probe{outline:0}');
        var style2 = window.GM_addStyle('#__win_webhome_probe{outline:0}');
        rec('GM_addStyle 幂等', style1 === style2);
      }

      if (window.fm) {
        rec(
          'fm.res 标准代理',
          typeof window.fm.res === 'function' &&
            String(window.fm.res('https://example.com/a.jpg'))
              .indexOf('/webResource') >= 0,
          typeof window.fm.res === 'function'
            ? window.fm.res('https://example.com/a.jpg')
            : 'missing'
        );
      }

      if (window.fm && window.fm.ui && window.fm.ui.getViewport) {
        var viewport = await window.fm.ui.getViewport();
        rec(
          'fm.ui.getViewport',
          !!viewport &&
            typeof viewport.width === 'number' &&
            typeof viewport.height === 'number' &&
            !!viewport.chromeMode,
          viewport && JSON.stringify({
            width: viewport.width,
            height: viewport.height,
            chromeMode: viewport.chromeMode,
            statusBarHeight: viewport.statusBarHeight
          })
        );
      } else {
        rec('fm.ui.getViewport', false, 'missing');
      }

      if (window.fm && window.fm.ext && window.fm.ext.info) {
        var info = await window.fm.ext.info();
        rec(
          'fm.ext.info',
          !!info && info.enabled === true && info.matched === true &&
            info.ready === true,
          info && JSON.stringify({
            enabled: info.enabled,
            matched: info.matched,
            ready: info.ready,
            siteKey: info.siteKey
          })
        );
      } else {
        rec('fm.ext.info', false, 'missing');
      }

      if (window.fm && window.fm.site) {
        var site = await window.fm.site();
        rec(
          'fm.site',
          !!site && !!site.key && site.type === 3,
          site && JSON.stringify({ key: site.key, type: site.type })
        );
      } else {
        rec('fm.site', false, 'missing');
      }

      rec(
        'viewport CSS 变量',
        !!cssValue('--fm-chrome-mode'),
        cssValue('--fm-chrome-mode') || 'missing'
      );
    } catch (error) {
      rec('自检异常', false, error && (error.stack || error));
    }
    render('done');
  })();
})();
