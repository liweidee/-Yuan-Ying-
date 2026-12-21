import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

Future<String?> showHikerCodeEditor(
  BuildContext context, {
  required String title,
  required String initialValue,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => HikerCodeEditorDialog(
        title: title,
        initialValue: initialValue,
      ),
    ),
  );
}

class HikerCodeEditorDialog extends StatefulWidget {
  const HikerCodeEditorDialog({
    super.key,
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<HikerCodeEditorDialog> createState() => _HikerCodeEditorDialogState();
}

enum _EditorAction { paste, copyAll, replace, clear, templates }

class _HikerCodeEditorDialogState extends State<HikerCodeEditorDialog> {
  static const _background = Color(0xFF333333);
  static const _toolbar = Color(0xFF262626);
  static const _panel = Color(0xFF202020);
  static const _border = Color(0xFF4A4A4A);
  static const _foreground = Color(0xFFF2F2F2);
  static const _secondary = Color(0xFF9E9E9E);
  static const _disabled = Color(0xFF8A8A8A);

  final controller = TextEditingController();
  final scrollController = ScrollController();
  final editorFocus = FocusNode();
  final searchController = TextEditingController();
  final searchFocus = FocusNode();
  final undoController = UndoHistoryController();

  bool _showSearch = false;
  List<int> _matches = const [];
  int _matchIndex = -1;

  @override
  void initState() {
    super.initState();
    controller.text = widget.initialValue;
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    controller.addListener(_handleCodeChanged);
  }

  @override
  void dispose() {
    controller
      ..removeListener(_handleCodeChanged)
      ..dispose();
    scrollController.dispose();
    editorFocus.dispose();
    searchController.dispose();
    searchFocus.dispose();
    undoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _toolbar,
        foregroundColor: _foreground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: const TextStyle(
          color: _foreground,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: _showSearch ? '关闭搜索' : '搜索文本',
            onPressed: _toggleSearch,
            icon: Icon(_showSearch ? Icons.search_off : Icons.search),
          ),
          PopupMenuButton<_EditorAction>(
            tooltip: '编辑工具',
            onSelected: _handleAction,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _EditorAction.paste,
                child: Text('粘贴'),
              ),
              PopupMenuItem(
                value: _EditorAction.copyAll,
                child: Text('复制全部'),
              ),
              PopupMenuItem(
                value: _EditorAction.replace,
                child: Text('查找并替换'),
              ),
              PopupMenuItem(
                value: _EditorAction.templates,
                child: Text('代码块模板'),
              ),
              PopupMenuItem(
                value: _EditorAction.clear,
                child: Text('清空代码'),
              ),
            ],
          ),
          IconButton(
            tooltip: '应用代码',
            onPressed: () => Navigator.pop(context, controller.text),
            icon: const Icon(Icons.check),
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: ColoredBox(
        color: _background,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Scrollbar(
            controller: scrollController,
            thumbVisibility: true,
            child: TextField(
              key: const ValueKey('hiker-code-editor-field'),
              controller: controller,
              focusNode: editorFocus,
              scrollController: scrollController,
              undoController: undoController,
              autofocus: true,
              maxLines: null,
              expands: true,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              cursorColor: _foreground,
              style: const TextStyle(
                color: _foreground,
                fontFamily: 'monospace',
                fontSize: 14,
                height: 1.5,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '在此输入 JavaScript 或选择器规则',
                hintStyle: TextStyle(color: _secondary),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: ColoredBox(
        key: const ValueKey('hiker-code-safe-area-background'),
        color: _panel,
        child: IconTheme(
          data: const IconThemeData(color: _foreground),
          child: SafeArea(
            top: false,
            child: _showSearch ? _buildSearchBar() : _buildSnippetBar(),
          ),
        ),
      ),
    );
  }

  Widget _buildSnippetBar() {
    return Container(
      key: const ValueKey('hiker-code-snippet-bar'),
      height: 52,
      decoration: const BoxDecoration(
        color: _panel,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Row(
        children: [
          ValueListenableBuilder<UndoHistoryValue>(
            valueListenable: undoController,
            builder: (context, value, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '撤销',
                  onPressed: value.canUndo ? undoController.undo : null,
                  color: _foreground,
                  disabledColor: _disabled,
                  icon: const Icon(Icons.undo_rounded, size: 20),
                ),
                IconButton(
                  tooltip: '重做',
                  onPressed: value.canRedo ? undoController.redo : null,
                  color: _foreground,
                  disabledColor: _disabled,
                  icon: const Icon(Icons.redo_rounded, size: 20),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1, color: _border),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '快捷插入',
              style: TextStyle(color: _secondary, fontSize: 12),
            ),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 9),
              itemCount: _quickSnippets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final snippet = _quickSnippets[index];
                return ActionChip(
                  key: ValueKey('hiker-code-snippet-$index'),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: const Color(0xFF383838),
                  side: const BorderSide(color: _border),
                  label: Text(
                    snippet.label,
                    style: const TextStyle(
                      color: _foreground,
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                  onPressed: () => _insertSnippet(snippet.value),
                );
              },
            ),
          ),
          IconButton(
            tooltip: '更多代码块',
            onPressed: _showTemplates,
            color: _foreground,
            icon: const Icon(Icons.widgets_outlined, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final count = _matches.isEmpty
        ? '0/0'
        : '${_matchIndex + 1}/${_matches.length}';
    return Container(
      key: const ValueKey('hiker-code-search-bar'),
      height: 52,
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: const BoxDecoration(
        color: _panel,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('hiker-code-search-field'),
              controller: searchController,
              focusNode: searchFocus,
              style: const TextStyle(color: _foreground, fontSize: 13),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜索代码',
                hintStyle: TextStyle(color: _secondary),
              ),
              onChanged: (_) => _findAll(selectFirst: false),
              onSubmitted: (_) => _findAll(selectFirst: true),
            ),
          ),
          Text(
            count,
            key: const ValueKey('hiker-code-search-count'),
            style: const TextStyle(color: _secondary, fontSize: 12),
          ),
          IconButton(
            tooltip: '上一个',
            onPressed: () => _moveMatch(-1),
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
          ),
          IconButton(
            tooltip: '下一个',
            onPressed: () => _moveMatch(1),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          IconButton(
            tooltip: '关闭搜索',
            onPressed: _toggleSearch,
            icon: const Icon(Icons.close, size: 20),
          ),
        ],
      ),
    );
  }

  void _handleCodeChanged() {
    if (!_showSearch || searchController.text.isEmpty) return;
    _findAll(selectFirst: false);
  }

  void _toggleSearch() {
    setState(() {
      _showSearch = !_showSearch;
      if (!_showSearch) {
        searchController.clear();
        _matches = const [];
        _matchIndex = -1;
        editorFocus.requestFocus();
      }
    });
    if (_showSearch) searchFocus.requestFocus();
  }

  void _findAll({required bool selectFirst}) {
    final query = searchController.text;
    final matches = <int>[];
    if (query.isNotEmpty) {
      var offset = 0;
      while (offset <= controller.text.length) {
        final index = controller.text.indexOf(query, offset);
        if (index < 0) break;
        matches.add(index);
        offset = index + query.length;
      }
    }
    setState(() {
      _matches = matches;
      _matchIndex = matches.isEmpty
          ? -1
          : selectFirst
          ? 0
          : _matchIndex.clamp(0, matches.length - 1);
    });
    if (_matchIndex >= 0) _selectMatch(_matchIndex);
  }

  void _moveMatch(int delta) {
    if (_matches.isEmpty) return;
    final next = (_matchIndex + delta).clamp(0, _matches.length - 1);
    setState(() => _matchIndex = next);
    _selectMatch(next);
  }

  void _selectMatch(int index) {
    final start = _matches[index];
    controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: start + searchController.text.length,
    );
    editorFocus.requestFocus();
  }

  Future<void> _handleAction(_EditorAction action) async {
    switch (action) {
      case _EditorAction.paste:
        await _paste();
      case _EditorAction.copyAll:
        await _copyAll();
      case _EditorAction.replace:
        await _replaceAll();
      case _EditorAction.clear:
        controller.clear();
        editorFocus.requestFocus();
      case _EditorAction.templates:
        await _showTemplates();
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _insertSnippet(text);
  }

  Future<void> _copyAll() async {
    await Clipboard.setData(ClipboardData(text: controller.text));
    SmartDialog.showToast('已复制全部代码');
  }

  Future<void> _replaceAll() async {
    final find = TextEditingController(text: searchController.text);
    final replace = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('查找并替换'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: find,
              autofocus: true,
              decoration: const InputDecoration(labelText: '查找内容'),
            ),
            TextField(
              controller: replace,
              decoration: const InputDecoration(labelText: '替换为'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('全部替换'),
          ),
        ],
      ),
    );
    final key = find.text;
    final value = replace.text;
    find.dispose();
    replace.dispose();
    if (accepted != true || key.isEmpty) return;
    final count = key.allMatches(controller.text).length;
    if (count == 0) {
      SmartDialog.showToast('没有找到要替换的内容');
      return;
    }
    controller.text = controller.text.replaceAll(key, value);
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    if (_showSearch) {
      searchController.text = value;
      _findAll(selectFirst: true);
    }
    SmartDialog.showToast('已替换 $count 处');
  }

  Future<void> _showTemplates() async {
    final snippet = await showHikerAdaptiveBottomSheet<_EditorSnippet>(
      context: context,
      builder: (context) => ListView(
        key: const ValueKey('hiker-code-template-sheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              '代码块模板',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          for (final snippet in _templateSnippets)
            ListTile(
              title: Text(snippet.label),
              subtitle: Text(
                snippet.value.trim().split('\n').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.add_rounded),
              onTap: () => Navigator.pop(context, snippet),
            ),
        ],
      ),
    );
    if (snippet != null) _insertSnippet(snippet.value);
  }

  void _insertSnippet(String snippet) {
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    final next = controller.text.replaceRange(start, end, snippet);
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    editorFocus.requestFocus();
  }
}

class _EditorSnippet {
  const _EditorSnippet(this.label, this.value);

  final String label;
  final String value;
}

const _quickSnippets = <_EditorSnippet>[
  _EditorSnippet('&&', '&&'),
  _EditorSnippet('Text', 'Text'),
  _EditorSnippet('Html', 'Html'),
  _EditorSnippet('getResCode()', 'getResCode()'),
  _EditorSnippet('request(', 'request('),
  _EditorSnippet('parseDomForHtml', 'parseDomForHtml'),
  _EditorSnippet('MY_URL', 'MY_URL'),
  _EditorSnippet('MY_PARAMS', 'MY_PARAMS'),
  _EditorSnippet('setResult(', 'setResult('),
  _EditorSnippet(r'$().rule', r'$().rule(()=>{});'),
  _EditorSnippet('@rule=', '@rule='),
  _EditorSnippet('@lazyRule=', '@lazyRule='),
];

const _templateSnippets = <_EditorSnippet>[
  _EditorSnippet(
    'JavaImporter',
    '''let javaImport = new JavaImporter();
javaImport.importPackage(
    Packages.com.example.hikerview.utils
);
with(javaImport) {

}''',
  ),
  _EditorSnippet(
    'lazyRule',
    '''lazyRule(() => {

})''',
  ),
  _EditorSnippet(
    'rule',
    '''rule(() => {

})''',
  ),
  _EditorSnippet(
    'request + headers',
    '''request(, {
    headers: {

    }
});''',
  ),
  _EditorSnippet(
    'fetch + headers',
    '''fetch(, {
    headers: {

    }
});''',
  ),
  _EditorSnippet(
    'X5 组件',
    '''{
  col_type: 'x5_webview_single',
  url: '',
  desc: '',
  title: ''
}''',
  ),
  _EditorSnippet(
    'X5 组件 + extra',
    '''{
  col_type: 'x5_webview_single',
  url: '',
  desc: '',
  title: '',
  extra: {

  }
}''',
  ),
  _EditorSnippet(
    'push 单条结果',
    '''push({
  title: '',
  desc: '',
  url: '',
  col_type: 'text_1'
});''',
  ),
];
