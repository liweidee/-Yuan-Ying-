import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_dev_dom_parser.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_script_builder.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';

Future<void> showHikerDevAssistant(
  BuildContext context, {
  required HikerRule rule,
  HikerRuntimeService? runtime,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    useSafeArea: false,
    builder: (context) => HikerDevAssistantSheet(rule: rule, runtime: runtime),
  );
}

class HikerDevAssistantSheet extends StatefulWidget {
  const HikerDevAssistantSheet({
    super.key,
    required this.rule,
    this.runtime,
  });

  final HikerRule rule;
  final HikerRuntimeService? runtime;

  @override
  State<HikerDevAssistantSheet> createState() => _HikerDevAssistantSheetState();
}

class _HikerDevAssistantSheetState extends State<HikerDevAssistantSheet> {
  late final url = TextEditingController(text: widget.rule.url);
  late final listRule = TextEditingController(
    text: _plainRule(widget.rule.findRule),
  );
  final nodeRule = TextEditingController();
  final source = TextEditingController();
  final search = TextEditingController();
  final codeScroll = ScrollController();

  bool loadingSource = false;
  String sourceBaseUrl = '';
  List<int> searchMatches = const [];
  int searchIndex = -1;

  @override
  void dispose() {
    url.dispose();
    listRule.dispose();
    nodeRule.dispose();
    source.dispose();
    search.dispose();
    codeScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF333333);
    const panel = Color(0xFF272727);
    const foreground = Color(0xFFF2F2F2);
    return Dialog.fullscreen(
      backgroundColor: background,
      child: IconTheme(
        data: const IconThemeData(color: foreground),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: foreground),
          child: Scaffold(
            backgroundColor: background,
            appBar: AppBar(
              backgroundColor: const Color(0xFF262626),
              foregroundColor: foreground,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              titleTextStyle: const TextStyle(
                color: foreground,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
              systemOverlayStyle: SystemUiOverlayStyle.light,
              leading: IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
              title: const Text('开发助手'),
              actions: [
                IconButton(
                  tooltip: '复制网址',
                  onPressed: _copySourceUrl,
                  icon: const Icon(Icons.content_copy_rounded),
                ),
                IconButton(
                  tooltip: '使用说明',
                  onPressed: _showHelp,
                  icon: const Icon(Icons.help_outline),
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: ColoredBox(
              key: const ValueKey('hiker-dev-safe-area-background'),
              color: const Color(0xFF262626),
              child: SafeArea(
                top: false,
                bottom: true,
                child: Column(
                  children: [
                    Expanded(
                      child: ColoredBox(
                        color: background,
                        child: Container(
                          key: const ValueKey('hiker-dev-source-module'),
                          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: Style.mdRadius,
                            border: Border.all(
                              color: const Color(0xFF4A4A4A),
                            ),
                          ),
                          child: Scrollbar(
                            controller: codeScroll,
                            thumbVisibility: true,
                            child: TextField(
                              key: const ValueKey('hiker-dev-source'),
                              controller: source,
                              scrollController: codeScroll,
                              maxLines: null,
                              expands: true,
                              textAlignVertical: TextAlignVertical.top,
                              keyboardType: TextInputType.multiline,
                              style: const TextStyle(
                                color: foreground,
                                fontFamily: 'monospace',
                                fontSize: 14,
                                height: 1.5,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.all(12),
                                hintText: '输入网址后获取源码，再依次执行列表规则、节点规则',
                                hintStyle: TextStyle(
                                  color: Color(0xFF9E9E9E),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      color: const Color(0xFF262626),
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SourceRuleRow(
                            key: const ValueKey('hiker-dev-url-row'),
                            controller: url,
                            hintText: '请输入网址（支持;post;GB2312;{headers}）',
                            buttonText: '获取源码',
                            busy: loadingSource,
                            onPressed: _fetchSource,
                          ),
                          const SizedBox(height: 6),
                          _SourceRuleRow(
                            key: const ValueKey('hiker-dev-list-row'),
                            controller: listRule,
                            hintText: '列表规则，例如 body&&.item',
                            buttonText: '执行规则',
                            onPressed: _executeListRule,
                          ),
                          const SizedBox(height: 6),
                          _SourceRuleRow(
                            key: const ValueKey('hiker-dev-node-row'),
                            controller: nodeRule,
                            hintText: '节点规则，从列表结果继续，例如 li&&a&&href',
                            buttonText: '执行规则',
                            onPressed: _executeNodeRule,
                          ),
                          const SizedBox(height: 6),
                          Container(
                            key: const ValueKey('hiker-dev-search-row'),
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFF202020),
                              borderRadius: Style.mdRadius,
                              border: Border.all(
                                color: const Color(0xFF4A4A4A),
                              ),
                            ),
                            child: Row(
                              children: [
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.search,
                                  color: Color(0xFFBDBDBD),
                                  size: 20,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: TextField(
                                    controller: search,
                                    maxLines: 1,
                                    textAlignVertical: TextAlignVertical.center,
                                    style: const TextStyle(
                                      color: foreground,
                                      fontSize: 13,
                                    ),
                                    onSubmitted: (_) => _findAll(),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 11,
                                      ),
                                      hintText: '搜索当前源码',
                                      hintStyle: TextStyle(
                                        color: Color(0xFF9E9E9E),
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  _searchLabel,
                                  style: const TextStyle(
                                    color: Color(0xFFBDBDBD),
                                    fontSize: 13,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '上一个',
                                  onPressed: searchMatches.isEmpty
                                      ? null
                                      : () => _moveSearch(-1),
                                  style: IconButton.styleFrom(
                                    foregroundColor: foreground,
                                    disabledForegroundColor: const Color(
                                      0xFF777777,
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 38,
                                    height: 38,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(
                                    Icons.keyboard_arrow_up,
                                    size: 22,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '下一个',
                                  onPressed: searchMatches.isEmpty
                                      ? null
                                      : () => _moveSearch(1),
                                  style: IconButton.styleFrom(
                                    foregroundColor: foreground,
                                    disabledForegroundColor: const Color(
                                      0xFF777777,
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 38,
                                    height: 38,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down,
                                    size: 22,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '清空搜索',
                                  onPressed: _clearSearch,
                                  style: IconButton.styleFrom(
                                    foregroundColor: foreground,
                                    disabledForegroundColor: const Color(
                                      0xFF777777,
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 38,
                                    height: 38,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _searchLabel {
    if (search.text.trim().isEmpty || searchMatches.isEmpty) return '0/0';
    return '${searchIndex + 1}/${searchMatches.length}';
  }

  Future<void> _fetchSource() async {
    final raw = url.text.trim();
    if (raw.isEmpty) {
      SmartDialog.showToast('还没输入网址呢！');
      return;
    }
    setState(() => loadingSource = true);
    try {
      final request = _normalizeRequest(raw);
      url.text = request.displayUrl;
      final response = await HttpClientFactory.http11Dio.get<List<int>>(
        request.url,
        options: Options(
          method: request.method,
          responseType: ResponseType.bytes,
          headers: request.headers,
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
      final bytes = response.data ?? const <int>[];
      _replaceSource(
        _decode(bytes, request.charset),
        baseUrl: request.url,
      );
    } on Object catch (error) {
      SmartDialog.showToast('获取网页源码失败：$error');
    } finally {
      if (mounted) setState(() => loadingSource = false);
    }
  }

  void _executeListRule() {
    final rule = listRule.text.trim();
    if (rule.isEmpty) {
      SmartDialog.showToast('还没输入列表规则呢！');
      return;
    }
    if (source.text.trim().isEmpty) {
      SmartDialog.showToast('请先获取源码');
      return;
    }
    final values = HikerDevDomParser.parseList(source.text, rule);
    if (values.isEmpty) {
      SmartDialog.showToast('列表规则没有匹配到节点');
      return;
    }
    _replaceSource(values.join('\n\n'), baseUrl: sourceBaseUrl);
    SmartDialog.showToast('已截取 ${values.length} 个节点');
  }

  void _executeNodeRule() {
    final rule = nodeRule.text.trim();
    if (rule.isEmpty) {
      SmartDialog.showToast('还没输入节点规则呢！');
      return;
    }
    if (source.text.trim().isEmpty) {
      SmartDialog.showToast('当前源码为空');
      return;
    }
    final value = HikerDevDomParser.parseNode(
      source.text,
      rule,
      baseUrl: sourceBaseUrl,
    );
    if (value.trim().isEmpty) {
      SmartDialog.showToast('节点规则没有匹配到内容');
      return;
    }
    _replaceSource(value, baseUrl: sourceBaseUrl);
  }

  void _replaceSource(String value, {required String baseUrl}) {
    sourceBaseUrl = baseUrl;
    source.text = _beautify(value);
    search.clear();
    searchMatches = const [];
    searchIndex = -1;
    if (mounted) setState(() {});
  }

  void _findAll() {
    final keyword = search.text.trim();
    if (keyword.isEmpty) {
      _clearSearch();
      return;
    }
    final text = source.text;
    final haystack = text.toLowerCase();
    final needle = keyword.toLowerCase();
    final matches = <int>[];
    var start = 0;
    while (start < haystack.length) {
      final index = haystack.indexOf(needle, start);
      if (index < 0) break;
      matches.add(index);
      start = index + needle.length;
    }
    setState(() {
      searchMatches = matches;
      searchIndex = matches.isEmpty ? -1 : 0;
    });
    if (matches.isNotEmpty) _selectSearchMatch();
  }

  void _moveSearch(int delta) {
    if (searchMatches.isEmpty) return;
    final length = searchMatches.length;
    setState(() {
      searchIndex = (searchIndex + delta + length) % length;
    });
    _selectSearchMatch();
  }

  void _selectSearchMatch() {
    if (searchIndex < 0 || searchIndex >= searchMatches.length) return;
    final start = searchMatches[searchIndex];
    final end = start + search.text.trim().length;
    source.selection = TextSelection(baseOffset: start, extentOffset: end);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !codeScroll.hasClients) return;
      final ratio = source.text.isEmpty ? 0.0 : start / source.text.length;
      codeScroll.animateTo(
        codeScroll.position.maxScrollExtent * ratio,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _clearSearch() {
    search.clear();
    source.selection = TextSelection.collapsed(offset: source.text.length);
    setState(() {
      searchMatches = const [];
      searchIndex = -1;
    });
  }

  Future<void> _copySourceUrl() async {
    final target = _normalizeRequest(url.text).url;
    if (target.isEmpty) {
      SmartDialog.showToast('还没输入网址呢！');
      return;
    }
    await Clipboard.setData(ClipboardData(text: target));
    SmartDialog.showToast('网址已复制，可在浏览器中打开');
  }

  Future<void> _showHelp() {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('开发助手使用说明'),
        content: const Text(
          '列表规则基于“获取源码”得到的源码。执行后会返回每个列表节点的 '
          'outerHTML，并覆盖当前编辑区。\n\n'
          '节点规则基于当前显示源码继续截取。因为列表节点本身也被保留，'
          '规则需要包含列表节点。例如列表规则为 body&&li，节点规则可写 '
          'li&&a&&href。\n\n'
          '搜索针对当前显示源码执行；点击上一个、下一个可定位匹配项。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  _PreparedRequest _normalizeRequest(String raw) {
    var display = raw.trim();
    for (final prefix in const [
      'webview://',
      'hiker://empty#',
      'hiker://empty##',
    ]) {
      if (display.startsWith(prefix)) {
        display = display.substring(prefix.length);
        break;
      }
    }
    display = display.replaceAll('*', '我').replaceAll('fypage', '1');
    if (!display.contains(';')) {
      display = '$display;{User-Agent@${HikerScriptBuilder.mobileUa}}';
    }
    final spec = HikerUrlCodec.parseRequest(display);
    final headers = <String, String>{...spec.headers};
    if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] = HikerScriptBuilder.mobileUa;
    }
    return _PreparedRequest(
      displayUrl: display,
      url: spec.url,
      method: spec.method,
      charset: spec.charset,
      headers: headers,
    );
  }

  static String _decode(List<int> bytes, String charset) {
    if (bytes.isEmpty) return '';
    final normalized = charset.toLowerCase();
    if (normalized == 'gbk' ||
        normalized == 'gb2312' ||
        normalized == 'gb18030') {
      return const GbkCodec(allowInvalid: true).decode(bytes);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static String _beautify(String value) {
    final trimmed = value.trim();
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        return const JsonEncoder.withIndent('  ').convert(jsonDecode(trimmed));
      } on FormatException {
        // Keep the source unchanged when it only looks like JSON.
      }
    }
    return value;
  }

  static String _plainRule(String value) {
    final trimmed = value.trim();
    return trimmed.startsWith('js:') ? trimmed.substring(3) : trimmed;
  }
}

class _SourceRuleRow extends StatelessWidget {
  const _SourceRuleRow({
    super.key,
    required this.controller,
    required this.hintText,
    required this.buttonText,
    required this.onPressed,
    this.busy = false,
  });

  final TextEditingController controller;
  final String hintText;
  final String buttonText;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.only(left: 10, right: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF202020),
        borderRadius: Style.mdRadius,
        border: Border.all(color: const Color(0xFF4A4A4A)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 1,
              textAlignVertical: TextAlignVertical.center,
              style: const TextStyle(
                color: Color(0xFFF2F2F2),
                fontFamily: 'monospace',
                fontSize: 13,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                hintText: hintText,
                hintStyle: const TextStyle(color: Color(0xFF9E9E9E)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            height: 34,
            child: FilledButton(
              onPressed: busy ? null : onPressed,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: const Color(0xFF3D3D3D),
                foregroundColor: const Color(0xFFF2F2F2),
              ),
              child: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(buttonText),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreparedRequest {
  const _PreparedRequest({
    required this.displayUrl,
    required this.url,
    required this.method,
    required this.charset,
    required this.headers,
  });

  final String displayUrl;
  final String url;
  final String method;
  final String charset;
  final Map<String, String> headers;
}
