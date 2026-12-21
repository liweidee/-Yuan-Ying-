import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

Future<List<HikerPageRule>?> showHikerPageManager(
  BuildContext context, {
  required List<HikerPageRule> pages,
}) {
  return showHikerDraggableBottomSheet<List<HikerPageRule>>(
    context: context,
    builder: (context, scrollController) => HikerPageManagerSheet(
      initialPages: pages,
      scrollController: scrollController,
    ),
  );
}

class HikerPageManagerSheet extends StatefulWidget {
  const HikerPageManagerSheet({
    super.key,
    required this.initialPages,
    required this.scrollController,
  });

  final List<HikerPageRule> initialPages;
  final ScrollController scrollController;

  @override
  State<HikerPageManagerSheet> createState() => _HikerPageManagerSheetState();
}

class _HikerPageManagerSheetState extends State<HikerPageManagerSheet> {
  late final List<HikerPageRule> pages = List.of(widget.initialPages);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '子页面管理',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      pages.isEmpty ? '暂无子页面' : '共 ${pages.length} 个子页面',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: () => Navigator.pop(context, pages),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  minimumSize: const Size(0, 36),
                ),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 0, 12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(right: 16),
            child: Row(
              children: [
                _presetChip(
                  '二级',
                  'detail',
                  Icons.view_list_outlined,
                  description: '列表页',
                ),
                const SizedBox(width: 8),
                _presetChip(
                  '引擎',
                  'engine',
                  Icons.settings_suggest_outlined,
                  description: '功能模块',
                ),
                const SizedBox(width: 8),
                _presetChip(
                  '站点配置',
                  'config',
                  Icons.tune_rounded,
                  description: '配置模块',
                ),
                const SizedBox(width: 8),
                _customChip(),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: pages.isEmpty
              ? ListView(
                  controller: widget.scrollController,
                  children: [
                    SizedBox(
                      height: 150,
                      child: Center(
                        child: Text(
                          '还没有子页面',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.all(12),
                  itemCount: pages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final page = pages[index];
                    return ListTile(
                      tileColor: colors.surfaceContainerHighest.withValues(
                        alpha: .35,
                      ),
                      shape: const RoundedRectangleBorder(
                        borderRadius: Style.mdRadius,
                      ),
                      leading: const Icon(Icons.description_outlined),
                      title: Text(
                        page.name.isEmpty ? page.path : page.name,
                      ),
                      subtitle: Text(
                        [
                          page.path,
                          page.raw['description']?.toString() ?? '',
                          page.colType.isEmpty ? '继承列表样式' : page.colType,
                        ].where((value) => value.isNotEmpty).join(' · '),
                      ),
                      onTap: () => _edit(index),
                      trailing: IconButton(
                        tooltip: '删除子页面',
                        onPressed: () => setState(() => pages.removeAt(index)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _presetChip(
    String title,
    String path,
    IconData icon, {
    required String description,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: () => _addPreset(
          title,
          path,
          description: description,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: colors.onSurfaceVariant),
              const SizedBox(width: 5),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customChip() {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.55),
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: () => _addPreset('', '', blank: true),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_rounded,
                size: 15,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(width: 5),
              Text(
                '自定义页面',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _addPreset(
    String title,
    String path, {
    bool blank = false,
    String description = '',
  }) {
    final ruleTemplate = switch (path) {
      'detail' => 'js:setResult([]);',
      'engine' => 'js:\n// 子页面模块入口\n\$.exports = {};',
      'config' => 'js:\n// 站点配置模块入口\n\$.exports = {baseUrl: ""};',
      _ => '',
    };
    final colType = path == 'detail' ? 'movie_3' : '';
    _add(
      HikerPageRule(
        name: blank ? '' : title,
        path: path,
        rule: blank ? '' : ruleTemplate,
        colType: blank ? '' : colType,
        params: const {},
        raw: {
          'name': blank ? '' : title,
          'path': path,
          'rule': blank ? '' : ruleTemplate,
          'col_type': blank ? '' : colType,
          if (description.isNotEmpty) 'description': description,
        },
      ),
    );
  }

  Future<void> _add(HikerPageRule page) async {
    final updated = await showDialog<HikerPageRule>(
      context: context,
      builder: (context) => HikerPageRuleEditDialog(page: page),
    );
    if (updated == null || !mounted) return;
    setState(() => pages.add(updated));
  }

  Future<void> _edit(int index) async {
    final updated = await showDialog<HikerPageRule>(
      context: context,
      builder: (context) => HikerPageRuleEditDialog(page: pages[index]),
    );
    if (updated == null || !mounted) return;
    setState(() => pages[index] = updated);
  }
}

class HikerPageRuleEditDialog extends StatefulWidget {
  const HikerPageRuleEditDialog({super.key, required this.page});

  final HikerPageRule page;

  @override
  State<HikerPageRuleEditDialog> createState() =>
      _HikerPageRuleEditDialogState();
}

class _HikerPageRuleEditDialogState extends State<HikerPageRuleEditDialog> {
  late final name = TextEditingController(text: widget.page.name);
  late final path = TextEditingController(text: widget.page.path);
  late final rule = TextEditingController(text: widget.page.rule);
  late final colType = TextEditingController(text: widget.page.colType);
  late final params = TextEditingController(
    text: widget.page.params.isEmpty ? '' : jsonEncode(widget.page.params),
  );

  String? error;

  @override
  void dispose() {
    name.dispose();
    path.dispose();
    rule.dispose();
    colType.dispose();
    params.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: const Text('编辑子页面'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: '名称 name'),
              ),
              TextField(
                controller: path,
                decoration: const InputDecoration(labelText: '路径 path'),
              ),
              TextField(
                controller: colType,
                decoration: const InputDecoration(
                  labelText: '列表样式 col_type',
                ),
              ),
              TextField(
                controller: params,
                decoration: const InputDecoration(
                  labelText: '参数 params（JSON，可选）',
                ),
              ),
              TextField(
                controller: rule,
                minLines: 8,
                maxLines: 14,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                  labelText: '页面规则 rule',
                  errorText: error,
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('确定')),
      ],
    );
  }

  void _save() {
    final normalizedPath = path.text.trim();
    if (normalizedPath.isEmpty) {
      setState(() => error = 'path 不能为空');
      return;
    }
    if (rule.text.trim().isEmpty) {
      setState(() => error = '页面规则不能为空');
      return;
    }

    Map<String, String> parsedParams = const {};
    if (params.text.trim().isNotEmpty) {
      try {
        final value = jsonDecode(params.text);
        if (value is! Map) throw const FormatException('params 必须是对象');
        parsedParams = {
          for (final entry in value.entries)
            entry.key.toString(): entry.value?.toString() ?? '',
        };
      } on Object {
        setState(() => error = 'params 必须是 JSON 对象');
        return;
      }
    }

    Navigator.pop(
      context,
      HikerPageRule(
        name: name.text.trim(),
        path: normalizedPath,
        rule: rule.text.trim(),
        colType: colType.text.trim(),
        params: parsedParams,
        raw: {
          ...widget.page.raw,
          'name': name.text.trim(),
          'path': normalizedPath,
          'rule': rule.text.trim(),
          'col_type': colType.text.trim(),
          'params': parsedParams,
        },
      ),
    );
  }
}
