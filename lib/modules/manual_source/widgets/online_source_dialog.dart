import 'package:flutter/material.dart';

import '../models/manual_source_item.dart';
import '../models/online_source_draft.dart';

Future<OnlineSourceDraft?> showOnlineSourceDialog(
  BuildContext context, {
  ManualSourceItem? existing,
}) {
  return showDialog<OnlineSourceDraft>(
    context: context,
    builder: (_) => _OnlineSourceDialog(existing: existing),
  );
}

class _OnlineSourceDialog extends StatefulWidget {
  final ManualSourceItem? existing;

  const _OnlineSourceDialog({this.existing});

  @override
  State<_OnlineSourceDialog> createState() => _OnlineSourceDialogState();
}

class _OnlineSourceDialogState extends State<_OnlineSourceDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _apiCtrl;
  late final TextEditingController _extCtrl;
  late ManualSourceType _type;
  late bool _searchable;
  late bool _filterable;
  late bool _quickSearch;

  bool get _isEditing => widget.existing != null;
  bool get _isWeb => _type == ManualSourceType.html;
  List<ManualSourceType> get _onlineTypes => [
    ManualSourceType.t4,
    ...ManualSourceType.values.where((type) => type != ManualSourceType.t4),
  ];

  @override
  void initState() {
    super.initState();
    final source = widget.existing;
    _type = source?.type ?? ManualSourceType.t4;
    _nameCtrl = TextEditingController(text: source?.name ?? '');
    _apiCtrl = TextEditingController(
      text: source?.runtimeSite?['api']?.toString() ?? source?.path ?? '',
    );
    _extCtrl = TextEditingController(text: source?.ext ?? '');
    _searchable = (source?.searchable ?? 1) == 1;
    _filterable = (source?.filterable ?? 1) == 1;
    _quickSearch = (source?.quickSearch ?? 1) == 1;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _apiCtrl.dispose();
    _extCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _nameCtrl.text.trim().isNotEmpty &&
      OnlineSourceDraft(
        type: _type,
        name: _nameCtrl.text.trim(),
        api: _apiCtrl.text.trim(),
        ext: _extCtrl.text.trim(),
      ).hasValidConfiguration;

  @override
  Widget build(BuildContext context) {
    final draft = OnlineSourceDraft(
      type: _type,
      name: _nameCtrl.text.trim(),
      api: _apiCtrl.text.trim(),
      ext: _extCtrl.text.trim(),
      searchable: _searchable ? 1 : 0,
      filterable: _filterable ? 1 : 0,
      quickSearch: _quickSearch ? 1 : 0,
    );
    final cs = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(_isEditing ? '编辑在线源' : '在线添加'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<ManualSourceType>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: '源类型',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: _onlineTypes.map((type) {
                  return DropdownMenuItem(
                    value: type,
                    child: Text(type.dialogLabel),
                  );
                }).toList(),
                onChanged: _isEditing
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _type = value);
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '显示名称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              if (draft.usesAutomaticApi)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'API（自动生成）：${draft.automaticApi}\n${draft.helperText}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                )
              else
                TextField(
                  controller: _apiCtrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: draft.apiLabel,
                    hintText: _isWeb
                        ? 'https://example.com/'
                        : 'https://example.com/source',
                    helperText: draft.helperText,
                    helperMaxLines: 3,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              if (draft.acceptsExt) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _extCtrl,
                  minLines: 1,
                  maxLines: 4,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: draft.requiresExt
                        ? 'ext 爬虫文件 URL（必填）'
                        : 'ext 参数（可选）',
                    hintText: draft.requiresExt
                        ? 'https://example.com/spider.json'
                        : 'JSON、字符串、附加地址或脚本地址',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
              if (_isWeb) ...[
                const SizedBox(height: 10),
                Text(
                  '在线 Web 源直接加载远程首页，不读取本地配套 .js 文件。',
                  style: TextStyle(fontSize: 11, color: cs.outline),
                ),
              ],
              if (!_isWeb) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('可搜索'),
                  value: _searchable,
                  onChanged: (v) => setState(() => _searchable = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('可快搜'),
                  value: _quickSearch,
                  onChanged: (v) => setState(() => _quickSearch = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('可筛选'),
                  value: _filterable,
                  onChanged: (v) => setState(() => _filterable = v),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _canSubmit ? () => Navigator.pop(context, draft) : null,
          child: Text(_isEditing ? '保存' : '添加'),
        ),
      ],
    );
  }
}
