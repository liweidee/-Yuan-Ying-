import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

Future<bool?> showHikerGroupManager(
  BuildContext context,
  HikerRuleStore store,
) {
  return showHikerDraggableBottomSheet<bool>(
    context: context,
    builder: (context, scrollController) => HikerGroupManagerSheet(
      store: store,
      scrollController: scrollController,
    ),
  );
}

class HikerGroupManagerSheet extends StatefulWidget {
  const HikerGroupManagerSheet({
    super.key,
    required this.store,
    required this.scrollController,
    this.embedded = false,
    this.onDone,
  });

  final HikerRuleStore store;
  final ScrollController? scrollController;
  final bool embedded;
  final VoidCallback? onDone;

  @override
  State<HikerGroupManagerSheet> createState() => _HikerGroupManagerSheetState();
}

class _HikerGroupManagerSheetState extends State<HikerGroupManagerSheet> {
  late List<String> groups = widget.store.groups;
  bool changed = false;
  Future<void>? _pendingOrderWrite;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (!widget.embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 10, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '分组管理',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '完成',
                  onPressed: _complete,
                  icon: const Icon(Icons.check),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '拖动右侧手柄调整分组显示顺序',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: groups.isEmpty
              ? ListView(
                  controller: widget.scrollController,
                  children: const [
                    SizedBox(
                      height: 180,
                      child: Center(
                        child: Text('还没有分组，为小程序设置分组后会自动显示'),
                      ),
                    ),
                  ],
                )
              : ReorderableListView.builder(
                  scrollController: widget.scrollController,
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                  buildDefaultDragHandles: false,
                  itemCount: groups.length,
                  onReorderItem: _reorder,
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    final count = widget.store.allRules
                        .where((rule) => rule.group == group)
                        .length;
                    return ListTile(
                      key: ValueKey('hiker-group-$group'),
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(group),
                      subtitle: Text('$count 个小程序'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: '分组操作',
                            onSelected: (value) {
                              if (value == 'rename') _renameGroup(group);
                              if (value == 'delete') _deleteGroup(group);
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text('重命名'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('删除分组'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _renameGroup(String group) async {
    final value = await showHikerInputDialog(
      context,
      title: '重命名分组',
      initialValue: group,
      hint: '新的分组名称',
      confirmText: '保存',
    );
    final next = value?.trim() ?? '';
    if (next.isEmpty || next == group) return;
    if (HikerRuleStore.normalizeGroupName(next).isEmpty) {
      SmartDialog.showToast('“全部”是默认分组，不能作为自定义分组名');
      return;
    }
    if (groups.contains(next)) {
      SmartDialog.showToast('分组已存在');
      return;
    }
    final success = await widget.store.renameGroup(group, next);
    if (!mounted) return;
    if (!success) {
      SmartDialog.showToast('分组重命名失败');
      return;
    }
    setState(() {
      groups = widget.store.groups;
      changed = true;
    });
  }

  Future<void> _deleteGroup(String group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('删除分组'),
        content: Text('删除「$group」后，组内小程序会移到未分组，不会删除小程序。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除分组'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.store.deleteGroup(group);
    if (!mounted) return;
    setState(() {
      groups = widget.store.groups;
      changed = true;
    });
  }

  void _reorder(int oldIndex, int newIndex) {
    final next = [...groups];
    final value = next.removeAt(oldIndex);
    next.insert(newIndex, value);
    setState(() {
      groups = next;
      changed = true;
    });
    _pendingOrderWrite = widget.store.setGroupOrder(next);
  }

  Future<void> _complete() async {
    final pending = _pendingOrderWrite;
    if (pending != null) await pending;
    final onDone = widget.onDone;
    if (onDone != null) {
      onDone();
      return;
    }
    if (mounted) Navigator.pop(context, changed);
  }
}
