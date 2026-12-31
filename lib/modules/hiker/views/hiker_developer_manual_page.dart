import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:url_launcher/url_launcher.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_manual.dart';
import 'package:yuanying/modules/hiker/services/hiker_manual_service.dart';

class HikerDeveloperManualPage extends StatefulWidget {
  const HikerDeveloperManualPage({super.key, this.service});

  final HikerManualService? service;

  @override
  State<HikerDeveloperManualPage> createState() =>
      _HikerDeveloperManualPageState();
}

class _HikerDeveloperManualPageState extends State<HikerDeveloperManualPage> {
  final _searchController = TextEditingController();
  late final HikerManualService _service =
      widget.service ?? HikerManualService();
  late Future<HikerManualCatalog> _catalog;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _catalog = _service.load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_searching ? '搜索开发者手册' : '开发者手册'),
        actions: [
          IconButton(
            tooltip: _searching ? '退出搜索' : '搜索全部手册',
            onPressed: _toggleSearch,
            icon: Icon(_searching ? Icons.close : Icons.search),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: FutureBuilder<HikerManualCatalog>(
        future: _catalog,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            );
          }
          if (snapshot.hasError || snapshot.data == null) {
            return _ManualError(
              message: '开发者手册加载失败：${snapshot.error}',
              onRetry: () => setState(() => _catalog = _service.load()),
            );
          }
          final catalog = snapshot.data!;
          if (_searching) {
            return _buildSearch(catalog);
          }
          return _buildCatalog(catalog);
        },
      ),
    );
  }

  Widget _buildCatalog(HikerManualCatalog catalog) {
    final colors = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: catalog.categories.length,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            color: colors.surfaceContainerLowest,
            child: Text(
              '海阔视界 · ${catalog.categories.length} 个分类 · '
              '${catalog.sectionCount} 个章节 · ${catalog.recordCount} 条内容',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          Material(
            color: colors.surface,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final category in catalog.categories)
                  Tab(text: category.name),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                for (final category in catalog.categories)
                  _ManualCategoryView(category: category),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch(HikerManualCatalog catalog) {
    final hits = catalog.search(_searchController.text);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: TextField(
            controller: _searchController,
            autofocus: true,
            decoration: InputDecoration(
              hintText: '搜索 API、组件、JS、路由和规则写法',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空',
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close),
                    ),
              filled: true,
              isDense: true,
              border: const OutlineInputBorder(
                borderRadius: Style.mdRadius,
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: _searchController.text.trim().isEmpty
              ? const Center(child: Text('输入关键词搜索全部开发者手册'))
              : hits.isEmpty
              ? const Center(child: Text('没有匹配内容'))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    MainBottomBarInsets.standaloneContentPadding(context),
                  ),
                  itemCount: hits.length,
                  itemBuilder: (context, index) {
                    final hit = hits[index];
                    return Card(
                      margin: EdgeInsets.only(
                        bottom: index == hits.length - 1 ? 0 : 10,
                      ),
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${hit.category.name} · '
                                    '${hit.section.title}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: '复制本章节',
                                  onPressed: () => _copySection(hit.section),
                                  icon: const Icon(
                                    Icons.copy_all_outlined,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                            for (final record in hit.section.records)
                              _ManualRecord(raw: record),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) _searchController.clear();
    });
  }

  Future<void> _copySection(HikerManualSection section) async {
    final text = [
      section.title,
      ...section.records.map(_plainText),
    ].where((value) => value.trim().isNotEmpty).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    SmartDialog.showToast('本章节已复制');
  }
}

class _ManualCategoryView extends StatelessWidget {
  const _ManualCategoryView({required this.category});

  final HikerManualCategory category;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        12,
        10,
        12,
        MainBottomBarInsets.standaloneContentPadding(context),
      ),
      itemCount: category.sections.length,
      itemBuilder: (context, index) {
        final section = category.sections[index];
        final colors = Theme.of(context).colorScheme;
        return Card(
          margin: EdgeInsets.only(
            bottom: index == category.sections.length - 1 ? 0 : 10,
          ),
          elevation: 0,
          color: colors.surfaceContainerHigh.withValues(alpha: .45),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        section.title,
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '复制本章节',
                      onPressed: () async {
                        final text = [
                          section.title,
                          ...section.records.map(_plainText),
                        ].where((value) => value.trim().isNotEmpty).join('\n');
                        await Clipboard.setData(ClipboardData(text: text));
                        SmartDialog.showToast('本章节已复制');
                      },
                      icon: const Icon(Icons.copy_all_outlined, size: 20),
                    ),
                  ],
                ),
                const Divider(height: 10),
                for (final record in section.records)
                  _ManualRecord(raw: record),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ManualRecord extends StatefulWidget {
  const _ManualRecord({required this.raw});

  final String raw;

  @override
  State<_ManualRecord> createState() => _ManualRecordState();
}

class _ManualRecordState extends State<_ManualRecord> {
  late final html_dom.DocumentFragment _fragment = html_parser.parseFragment(
    _cleanManualMarkup(widget.raw),
  );
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6, right: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7, right: 8),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary.withValues(alpha: .7),
              ),
            ),
          ),
          Expanded(
            child: SelectableText.rich(
              TextSpan(
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 14,
                  height: 1.55,
                ),
                children: _spans(_fragment.nodes),
              ),
            ),
          ),
          IconButton(
            tooltip: '复制本条',
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: _plainText(_cleanManualMarkup(widget.raw))),
              );
              SmartDialog.showToast('已复制');
            },
            icon: const Icon(Icons.content_copy, size: 17),
          ),
        ],
      ),
    );
  }

  List<InlineSpan> _spans(List<html_dom.Node> nodes) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is html_dom.Text) {
        spans.add(TextSpan(text: node.text));
        continue;
      }
      if (node is! html_dom.Element) continue;
      final tag = node.localName;
      if (tag == 'br') {
        spans.add(const TextSpan(text: '\n'));
        continue;
      }
      final children = _spans(node.nodes);
      if (tag == 'a') {
        final href = node.attributes['href'];
        if (href != null && href.trim().isNotEmpty) {
          final recognizer = TapGestureRecognizer()
            ..onTap = () => _openLink(href);
          _recognizers.add(recognizer);
          spans.add(
            TextSpan(
              children: children,
              recognizer: recognizer,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          );
          continue;
        }
      }
      final emphasized = tag == 'big' || tag == 'strong' || tag == 'b';
      final block = tag == 'p' || tag == 'div' || tag == 'li';
      spans.add(
        TextSpan(
          children: [
            ...children,
            if (block) const TextSpan(text: '\n'),
          ],
          style: emphasized
              ? const TextStyle(fontWeight: FontWeight.w600)
              : null,
        ),
      );
    }
    return spans;
  }

  Future<void> _openLink(String href) async {
    final uri = Uri.tryParse(href);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      SmartDialog.showToast('无法打开链接：$href');
    }
  }
}

class _ManualError extends StatelessWidget {
  const _ManualError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.menu_book_outlined, size: 42),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}

String _plainText(String value) {
  value = _cleanManualMarkup(value);
  if (!value.contains('<')) return value;
  return html_parser.parseFragment(value).text ?? '';
}

String _cleanManualMarkup(String value) {
  return value.replaceFirst(RegExp(r'^[\u201c\u201d]+'), '');
}
