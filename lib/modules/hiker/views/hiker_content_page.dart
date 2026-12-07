import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_content_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_list_renderer.dart';

class HikerContentPage extends StatefulWidget {
  const HikerContentPage({super.key, this.rule, this.runtime});

  final HikerRule? rule;
  final HikerRuntimeService? runtime;

  @override
  State<HikerContentPage> createState() => _HikerContentPageState();
}

class _HikerContentPageState extends State<HikerContentPage> {
  late final HikerContentController controller;
  late final String _tag;

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    final rule =
        widget.rule ??
        (arguments is Map ? arguments['rule'] as HikerRule? : null);
    final runtime =
        widget.runtime ??
        (arguments is Map
            ? arguments['runtime'] as HikerRuntimeService?
            : null);
    if (rule == null) {
      throw StateError('HikerContentPage 缺少小程序规则');
    }
    _tag = 'hiker_content_${rule.title}_${identityHashCode(this)}';
    controller = Get.put(
      HikerContentController(
        rule,
        Get.find<HikerRuleStore>(),
        runtime: runtime,
      ),
      tag: _tag,
    );
  }

  @override
  void dispose() {
    Get.delete<HikerContentController>(tag: _tag, force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (controller.history.isNotEmpty) {
          await controller.goBack();
          return;
        }
        if (mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Obx(() => Text(controller.displayTitle)),
          actions: [
            IconButton(
              tooltip: '搜索',
              onPressed: () => _showSearch(controller.rule),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: '刷新',
              onPressed: controller.refreshPage,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: Obx(() {
          if (controller.loading.value && controller.items.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            );
          }
          if (controller.error.value.isNotEmpty) {
            return _HikerError(
              message: controller.error.value,
              warnings: controller.warnings,
              onRetry: controller.refreshPage,
            );
          }
          return RefreshIndicator(
            onRefresh: controller.refreshPage,
            child: CustomScrollView(
              slivers: [
                if (controller.warnings.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _WarningBar(warnings: controller.warnings),
                  ),
                SliverToBoxAdapter(
                  child: _HeaderFilters(controller: controller),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 24),
                  sliver: SliverToBoxAdapter(
                    child: controller.items.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(top: 80),
                            child: Center(
                              child: Text(
                                '这个页面没有返回内容',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : HikerListRenderer(
                            items: controller.items,
                            onOpen: controller.openItem,
                            onInput: controller.executeInput,
                            onLoadMore: controller.loadNextPage,
                          ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Future<void> _showSearch(HikerRule rule) async {
    final editor = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('搜索 ${rule.displayTitle}'),
        content: ClearableTextField(
          controller: editor,
          autofocus: true,
          decoration: InputDecoration(
            hintText: rule.searchFind.trim().isEmpty ? '当前小程序未配置搜索' : '输入关键词',
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editor.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
    editor.dispose();
    if (value == null || value.trim().isEmpty) return;
    await controller.search(value);
  }
}

class _HeaderFilters extends StatelessWidget {
  const _HeaderFilters({required this.controller});

  final HikerContentController controller;

  @override
  Widget build(BuildContext context) {
    final rule = controller.rule;
    final rows = <Widget>[];
    void addRow(
      String label,
      String names,
      String urls,
      String selected,
      void Function(String name, String url) onSelect,
    ) {
      final items = _splitValues(names);
      if (items.isEmpty) return;
      final targets = _splitValues(urls);
      rows.add(
        _FilterRow(
          label: label,
          values: [
            (name: '全部', url: ''),
            for (var index = 0; index < items.length; index++)
              (
                name: items[index],
                url: index < targets.length ? targets[index] : items[index],
              ),
          ],
          selected: selected,
          onSelect: onSelect,
        ),
      );
    }

    addRow(
      '分类',
      rule.className,
      rule.classUrl,
      controller.className,
      controller.selectClass,
    );
    addRow(
      '地区',
      rule.areaName,
      rule.areaUrl,
      controller.areaName,
      controller.selectArea,
    );
    addRow(
      '年份',
      rule.yearName,
      rule.yearUrl,
      controller.yearName,
      controller.selectYear,
    );
    addRow(
      '排序',
      rule.sortName,
      rule.sortUrl,
      controller.sortName,
      controller.selectSort,
    );
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  static List<String> _splitValues(String value) {
    return value
        .split(RegExp(r'[,，]'))
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.onSelect,
  });

  final String label;
  final List<({String name, String url})> values;
  final String selected;
  final void Function(String name, String url) onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(label, style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = values[index];
                return ChoiceChip(
                  label: Text(item.name),
                  selected: item.name == '全部'
                      ? selected.isEmpty
                      : selected == item.name,
                  onSelected: (_) => onSelect(item.name, item.url),
                  visualDensity: VisualDensity.compact,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WarningBar extends StatelessWidget {
  const _WarningBar({required this.warnings});

  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        warnings.take(3).join('；'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: colors.onTertiaryContainer),
      ),
    );
  }
}

class _HikerError extends StatelessWidget {
  const _HikerError({
    required this.message,
    required this.warnings,
    required this.onRetry,
  });

  final String message;
  final List<String> warnings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: colors.error, size: 44),
            const SizedBox(height: 12),
            const Text('小程序页面执行失败'),
            const SizedBox(height: 8),
            SelectableText(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
            if (warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                warnings.take(4).join('\n'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
