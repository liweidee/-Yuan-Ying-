/// 首页浏览器 L1：页内查找状态（从 BrowserController 拆出，保持单文件可维护）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:yuanying/modules/browser/controllers/browser_state.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:get/get.dart';

mixin BrowserFindController on GetxController {
  BrowserTabRuntime? get activeTab;
  Rx<BrowserOverlay> get overlay;

  final findVisible = false.obs;
  final findQuery = ''.obs;
  final findActive = 0.obs;
  final findTotal = 0.obs;

  void startFind() {
    overlay.value = BrowserOverlay.find;
    findVisible.value = true;
    findQuery.value = '';
    findActive.value = 0;
    findTotal.value = 0;
  }

  void find(String keyword) {
    findQuery.value = keyword;
    final tab = activeTab;
    if (keyword.trim().isEmpty) {
      unawaited(_clearMatches(tab));
      findActive.value = 0;
      findTotal.value = 0;
      return;
    }
    unawaited(_findAll(tab, keyword));
  }

  void findNext({required bool forward}) {
    if (findQuery.value.trim().isEmpty) return;
    unawaited(_findNext(activeTab, forward: forward));
  }

  void onFindResult(int active, int total) {
    findActive.value = active;
    findTotal.value = total;
  }

  void closeFind() {
    closeFindInternal();
    overlay.value = BrowserOverlay.none;
  }

  /// 清高亮与计数（切标签/返回键分层/关闭覆盖层共用）
  void closeFindInternal() {
    if (!findVisible.value) return;
    unawaited(_clearMatches(activeTab));
    findVisible.value = false;
    findQuery.value = '';
    findActive.value = 0;
    findTotal.value = 0;
  }

  Future<void> _findAll(BrowserTabRuntime? tab, String keyword) async {
    try {
      final find = tab?.find;
      if (find != null) {
        await find.findAll(find: keyword);
        return;
      }
      // Windows 0.6.0 implements the legacy channel on the WebView controller
      // but its native handler does not calculate matches.
      final result = await _evaluateFindScript(
        tab,
        _highlightFindScript(keyword),
      );
      if (result != null) onFindResult(result.$1, result.$2);
    } catch (error) {
      debugPrint('[browser] findAll failed: $error');
    }
  }

  Future<void> _findNext(
    BrowserTabRuntime? tab, {
    required bool forward,
  }) async {
    try {
      final find = tab?.find;
      if (find != null) {
        await find.findNext(forward: forward);
        return;
      }
      final result = await _evaluateFindScript(
        tab,
        _nextFindScript(forward: forward),
      );
      if (result != null) onFindResult(result.$1, result.$2);
    } catch (error) {
      debugPrint('[browser] findNext failed: $error');
    }
  }

  Future<void> _clearMatches(BrowserTabRuntime? tab) async {
    try {
      final find = tab?.find;
      if (find != null) {
        await find.clearMatches();
        return;
      }
      await _evaluateFindScript(tab, _clearFindScript);
    } catch (error) {
      debugPrint('[browser] clearMatches failed: $error');
    }
  }

  Future<(int, int)?> _evaluateFindScript(
    BrowserTabRuntime? tab,
    String script,
  ) async {
    final raw = await tab?.controller?.evaluateJavascript(source: script);
    final result = switch (raw) {
      String text => jsonDecode(text),
      Map<dynamic, dynamic> map => map,
      _ => null,
    };
    if (result is! Map) return null;
    final active = result['active'];
    final total = result['total'];
    if (active is! num || total is! num) return null;
    return (active.toInt(), total.toInt());
  }

  String _highlightFindScript(String keyword) {
    final escaped = jsonEncode(keyword);
    return '''
(() => {
  const KEY = 'browserFind';
  const ACTIVE_KEY = 'browserFindActive';
  if (window.__browserFind?.style) window.__browserFind.style.remove();
  if (CSS?.highlights) {
    CSS.highlights.delete(KEY);
    CSS.highlights.delete(ACTIVE_KEY);
  }
  const query = $escaped;
  const normalized = query.toLocaleLowerCase();
  const ranges = [];
  if (normalized && document.body) {
    const walker = document.createTreeWalker(
      document.body,
      NodeFilter.SHOW_TEXT,
      {
        acceptNode(node) {
          const tag = node.parentElement?.tagName;
          return !tag || /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA|INPUT)\$/.test(tag)
            ? NodeFilter.FILTER_REJECT
            : NodeFilter.FILTER_ACCEPT;
        },
      },
    );
    let node;
    while ((node = walker.nextNode())) {
      const text = node.nodeValue ?? '';
      const lower = text.toLocaleLowerCase();
      let offset = 0;
      while ((offset = lower.indexOf(normalized, offset)) >= 0) {
        const range = document.createRange();
        range.setStart(node, offset);
        range.setEnd(node, offset + query.length);
        ranges.push(range);
        offset += Math.max(query.length, 1);
      }
    }
  }
  const style = document.createElement('style');
  style.id = '__browser_find_style';
  style.textContent =
    '::highlight(' + KEY + '){background:#ffe082;color:#111}' +
    '::highlight(' + ACTIVE_KEY + '){background:#ff9800;color:#111}';
  document.documentElement.appendChild(style);
  window.__browserFind = { query, ranges, active: -1, style };
  if (CSS?.highlights && window.Highlight && ranges.length) {
    CSS.highlights.set(KEY, new Highlight(...ranges));
  }
  return JSON.stringify({ active: ranges.length ? 1 : 0, total: ranges.length });
})()
''';
  }

  String _nextFindScript({required bool forward}) =>
      '''
(() => {
  const state = window.__browserFind;
  if (!state || !state.ranges?.length) {
    return JSON.stringify({ active: 0, total: 0 });
  }
  const total = state.ranges.length;
  state.active = ((state.active + ($forward ? 1 : -1)) % total + total) % total;
  const activeRange = state.ranges[state.active];
  const target = activeRange.startContainer.parentElement || document.body;
  target?.scrollIntoView({ block: 'center', inline: 'nearest' });
  if (CSS?.highlights && window.Highlight) {
    CSS.highlights.set('browserFindActive', new Highlight(activeRange));
  }
  return JSON.stringify({ active: state.active + 1, total });
})()
''';

  static const String _clearFindScript = '''
(() => {
  window.__browserFind?.style?.remove();
  CSS?.highlights?.delete('browserFind');
  CSS?.highlights?.delete('browserFindActive');
  window.__browserFind = null;
  return true;
})()
''';
}
