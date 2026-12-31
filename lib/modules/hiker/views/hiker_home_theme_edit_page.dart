import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_editor_parts.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_theme_preview.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_interaction_theme.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_theme_module_card.dart';

class HikerHomeThemeEditPage extends StatefulWidget {
  const HikerHomeThemeEditPage({
    super.key,
    required this.theme,
    this.occupiedNames = const <String>{},
  });

  final HikerHomeTheme theme;
  final Set<String> occupiedNames;

  @override
  State<HikerHomeThemeEditPage> createState() => _HikerHomeThemeEditPageState();
}

class _HikerHomeThemeEditPageState extends State<HikerHomeThemeEditPage> {
  late final TextEditingController _themeName;
  late final Map<String, TextEditingController> _settings;
  late List<HikerHomeModule> _modules;
  late bool _hitokotoSwitch;
  late bool _yiYanTextBold;
  late String _yiYanTextPosition;
  bool _showSettings = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _themeName = TextEditingController(text: widget.theme.name);
    _modules = List<HikerHomeModule>.of(widget.theme.modules);
    _hitokotoSwitch = widget.theme.settingEnabled('hitokotoSwitch');
    _yiYanTextBold = widget.theme.settingEnabled('yiYanTextBold');
    final savedPosition =
        widget.theme.valueOfSetting('yiYanTextPosition')?.toString() ??
        'topLeft';
    _yiYanTextPosition = _yiYanPositions.containsKey(savedPosition)
        ? savedPosition
        : 'topLeft';
    _settings = <String, TextEditingController>{
      for (final definition in HikerHomeTheme.settingDefinitions)
        if (!definition.hidden &&
            definition.kind != HikerHomeSettingKind.boolean)
          definition.key: TextEditingController(
            text: widget.theme.valueOfSetting(definition.key)?.toString() ?? '',
          ),
    };
  }

  static const Map<String, String> _yiYanPositions = <String, String>{
    'topLeft': '左上',
    'topCenter': '上中',
    'topRight': '右上',
    'middleLeft': '左中',
    'center': '中中',
    'middleRight': '右中',
    'bottomLeft': '左下',
    'bottomCenter': '下中',
    'bottomRight': '右下',
  };

  @override
  void dispose() {
    _themeName.dispose();
    for (final controller in _settings.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return HikerInteractionTheme(
      child: Scaffold(
        extendBody: !_showSettings,
        appBar: AppBar(
          title: const Text('编辑主题'),
          actions: [
            TextButton(
              onPressed: _save,
              style: TextButton.styleFrom(
                foregroundColor: colors.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.w600),
              ),
              child: const Text('保存'),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: _showSettings ? _buildSettings() : _buildModules(),
        bottomNavigationBar: _showSettings
            ? null
            : HikerThemeEditorBottomBar(onAdd: _showAddMenu),
      ),
    );
  }

  Widget _buildEditorChrome(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 1, 12, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _themeName.text,
                      key: const ValueKey('hiker-theme-editor-name'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_modules.length} 个页面元素',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '重命名主题',
                onPressed: _renameTheme,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          HikerHomeThemeModeTabs(
            settings: _showSettings,
            onChanged: (value) => setState(() => _showSettings = value),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: colors.error, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _renameTheme() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => HikerHomeThemeNameDialog(
        initialValue: _themeName.text,
        validator: (value) {
          if (value.isEmpty || value.length > 25) return '请输入 1–25 个字符';
          if (widget.occupiedNames.contains(value)) {
            return '主题名称已存在：$value';
          }
          return null;
        },
      ),
    );
    if (name == null || !mounted) return;
    setState(() {
      _themeName.text = name;
      _error = null;
    });
  }

  Widget _modulePreview(HikerHomeTheme snapshot) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 1, 12, 10),
      child: DecoratedBox(
        key: const ValueKey('hiker-theme-editor-preview-card'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: Style.mdRadius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.48),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Row(
            children: [
              SizedBox(
                width: 122,
                height: 92,
                child: HikerHomeThemePreview(
                  key: const ValueKey('hiker-theme-editor-live-preview'),
                  theme: snapshot,
                  variant: HikerHomeThemePreviewVariant.wide,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '实时预览',
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '修改会立刻同步到首页',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => _showLargePreview(snapshot),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('放大查看'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLargePreview(HikerHomeTheme snapshot) {
    final colors = Theme.of(context).colorScheme;
    return showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        snapshot.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭预览',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 320,
                  child: HikerHomeThemePreview(
                    theme: snapshot,
                    variant: HikerHomeThemePreviewVariant.large,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '这是当前配置的结构预览，实际效果以首页为准。',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettings() {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      key: const PageStorageKey('hiker-home-theme-settings'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        0,
        10,
        0,
        MainBottomBarInsets.standaloneContentPadding(context),
      ),
      children: [
        _buildEditorChrome(colors),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Text(
                  '当前主题设置',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '仅保存到「${_themeName.text}」',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        HikerHomeThemeSettingsCard(
          title: '展示',
          icon: Icons.palette_outlined,
          children: [
            SwitchListTile(
              key: const ValueKey('hiker-home-setting-hitokotoSwitch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('一言开关'),
              subtitle: const Text(
                r'供引用 #{top_Pic} 或 ${myYiYan} 的主题模板使用',
              ),
              value: _hitokotoSwitch,
              onChanged: (value) => setState(() => _hitokotoSwitch = value),
            ),
            _settingField('topPic'),
            _settingField('avatarPic'),
            _settingField('logoType'),
          ],
        ),
        const SizedBox(height: 10),
        HikerHomeThemeSettingsCard(
          title: '内容',
          icon: Icons.auto_awesome_outlined,
          children: [
            _settingField('myYiYan', minLines: 2, maxLines: 4),
            _settingField(
              'yiYanTextSize',
              keyboardType: TextInputType.number,
            ),
            _settingField('yiYanTextColor'),
            SwitchListTile(
              key: const ValueKey('hiker-home-setting-yiYanTextBold'),
              contentPadding: EdgeInsets.zero,
              title: const Text('一言文字加粗'),
              subtitle: const Text('默认加粗，与海阔大卡片标题一致'),
              value: _yiYanTextBold,
              onChanged: (value) => setState(() => _yiYanTextBold = value),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: DropdownButtonFormField<String>(
                key: const ValueKey(
                  'hiker-home-setting-yiYanTextPosition',
                ),
                initialValue: _yiYanTextPosition,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '一言文字位置',
                  helperText: '仅对叠加在封面上的大卡片生效；图片卡片使用左/中/右对齐',
                  helperMaxLines: 2,
                  isDense: true,
                ),
                items: [
                  for (final entry in _yiYanPositions.entries)
                    DropdownMenuItem<String>(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _yiYanTextPosition = value);
                  }
                },
              ),
            ),
            _settingField(
              'maxHomeCount',
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        const SizedBox(height: 10),
        HikerHomeThemeSettingsCard(
          title: '自定义常量',
          icon: Icons.data_object_rounded,
          children: [_settingField('myVariables')],
        ),
      ],
    );
  }

  Widget _settingField(
    String key, {
    int minLines = 1,
    int maxLines = 2,
    TextInputType? keyboardType,
  }) {
    final colors = Theme.of(context).colorScheme;
    final definition = HikerHomeTheme.settingDefinitionMap[key]!;
    final border = OutlineInputBorder(
      borderRadius: Style.mdRadius,
      borderSide: BorderSide(
        color: colors.outlineVariant.withValues(alpha: 0.7),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: TextField(
        key: ValueKey('hiker-home-setting-$key'),
        controller: _settings[key],
        minLines: minLines,
        maxLines: maxLines,
        keyboardType: keyboardType ?? TextInputType.text,
        decoration: InputDecoration(
          labelText: definition.title,
          helperText: _settingHint(key),
          helperMaxLines: 4,
          filled: true,
          fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.45),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: colors.primary, width: 1.5),
          ),
          isDense: true,
        ),
      ),
    );
  }

  String? _settingHint(String key) {
    return switch (key) {
      'myYiYan' => r'模板常量 ${myYiYan}，用 || 分隔多条；主题明确引用时才会显示',
      'topPic' => '支持 HTTP 和 hiker://images/*；海阔默认封面为 home_bg',
      'logoType' =>
        '推荐全宽样式：card_pic_1（圆角单列大卡片）、'
            'pic_1_full（全宽原图）；两种都支持显示一言',
      'yiYanTextSize' => '10–48，默认 16；大卡片叠在封面内，图片卡片标题在图片下方',
      'yiYanTextColor' => '#RRGGBB 或 #AARRGGBB，例如 #FFFFFF、#FFE53935',
      'myVariables' => r'只是文本，不会自动执行；模块写 ${myVariables} 时才会替换',
      _ => null,
    };
  }

  Widget _buildModules() {
    final colors = Theme.of(context).colorScheme;
    final snapshot = _themeSnapshot();
    return ReorderableListView.builder(
      key: const PageStorageKey('hiker-home-theme-modules'),
      padding: EdgeInsets.only(
        bottom: HikerPageInsets.scrollBottom(
          context,
          fixedBarHeight: 68,
        ),
      ),
      buildDefaultDragHandles: false,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          _buildEditorChrome(colors),
          _modulePreview(snapshot),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 1, 14, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Expanded(
                  child: Text(
                    '页面编排',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _modules.isEmpty ? '从下方添加元素' : '长按拖动排序',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          if (_modules.isEmpty)
            HikerHomeThemeEmptyModules(colors: colors)
          else
            const SizedBox(height: 1),
        ],
      ),
      itemCount: _modules.length,
      onReorderItem: (oldIndex, newIndex) {
        setState(() {
          final item = _modules.removeAt(oldIndex);
          _modules.insert(newIndex, item);
        });
      },
      itemBuilder: (context, index) {
        final module = _modules[index];
        final group = HikerHomeTheme.isGroup(module);
        return Padding(
          key: ValueKey('theme-module-$index-${module.name}'),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: HikerThemeModuleCard(
            index: index,
            module: module,
            onEdit: () => _editModule(index),
            onToggle: (value) => _setRootStatus(index, value),
            onMoveUp: index == 0 ? null : () => _moveRoot(index, index - 1),
            onMoveDown: index == _modules.length - 1
                ? null
                : () => _moveRoot(index, index + 1),
            onMove: () => _moveRootToGroup(index),
            onDelete: () => _deleteRoot(index),
            onChildTap: group
                ? (childIndex) => _editChild(index, childIndex)
                : null,
            onAddChild: group ? () => _addChild(index) : null,
            onManageChildren: group && module.children.isNotEmpty
                ? () => _manageChildren(index)
                : null,
          ),
        );
      },
    );
  }

  HikerHomeTheme _themeSnapshot() {
    return widget.theme.copyWith(
      name: _themeName.text.trim(),
      modules: List<HikerHomeModule>.unmodifiable(_modules),
      settings: _settingsSnapshot(),
    );
  }

  Map<String, dynamic> _settingsSnapshot() {
    final settings = <String, dynamic>{...widget.theme.settings};
    for (final definition in HikerHomeTheme.settingDefinitions) {
      if (definition.hidden) continue;
      settings[definition.key] = switch (definition.kind) {
        HikerHomeSettingKind.boolean =>
          definition.key == 'yiYanTextBold' ? _yiYanTextBold : _hitokotoSwitch,
        HikerHomeSettingKind.integer =>
          int.tryParse(_settings[definition.key]?.text.trim() ?? '') ??
              widget.theme.settingInt(
                definition.key,
                fallback: definition.defaultValue as int,
              ),
        HikerHomeSettingKind.text => switch (definition.key) {
          'yiYanTextColor' => _settings[definition.key]?.text.trim() ?? '',
          'yiYanTextPosition' => _yiYanTextPosition,
          _ => _settings[definition.key]?.text ?? '',
        },
      };
    }
    return settings;
  }

  Future<void> _showAddMenu() async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text(
              '添加页面元素',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bookmark_add_outlined),
            title: const Text('书签'),
            subtitle: const Text('添加普通书签、卡片或图标元素'),
            onTap: () => Navigator.pop(context, 'bookmark'),
          ),
          ListTile(
            leading: const Icon(Icons.touch_app_outlined),
            title: const Text('快捷语法'),
            subtitle: const Text('使用 Fold、Switch、Tab 或内置快捷语法'),
            onTap: () => Navigator.pop(context, 'quick'),
          ),
          ListTile(
            leading: const Icon(Icons.code_rounded),
            title: const Text('代码块'),
            subtitle: const Text('执行 JavaScript 并返回元素数组'),
            onTap: () => Navigator.pop(context, 'code'),
          ),
          ListTile(
            leading: const Icon(Icons.folder_special_outlined),
            title: const Text('书签组'),
            subtitle: const Text('创建可嵌套、可折叠或组成 Tab 的元素组'),
            onTap: () => Navigator.pop(context, 'group'),
          ),
          ListTile(
            leading: const Icon(Icons.add_box_outlined),
            title: const Text('更多组件'),
            subtitle: const Text('从内容收藏、历史、搜索框等预设添加'),
            onTap: () => Navigator.pop(context, 'presets'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'bookmark':
        await _addModule(0);
      case 'quick':
        await _addModule(1);
      case 'code':
        await _addModule(2);
      case 'group':
        await _addGroup();
      case 'presets':
        await _showPresetSheet();
    }
  }

  Future<void> _manageChildren(int groupIndex) async {
    final colors = Theme.of(context).colorScheme;
    await showHikerAdaptiveBottomSheet<void>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final group = _modules[groupIndex];
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [
              ListTile(
                title: Text(
                  '管理「${group.name}」',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text('${group.children.length} 个组内元素'),
              ),
              if (group.children.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      '组内还没有元素',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (
                  var childIndex = 0;
                  childIndex < group.children.length;
                  childIndex++
                )
                  ListTile(
                    key: ValueKey(
                      'hiker-theme-managed-child-$groupIndex-$childIndex',
                    ),
                    leading: Icon(
                      hikerThemeModuleIcon(group.children[childIndex]),
                    ),
                    title: Text(
                      group.children[childIndex].displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      hikerThemeModuleSummary(group.children[childIndex]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: '子元素操作',
                      onSelected: (action) async {
                        switch (action) {
                          case 'edit':
                            Navigator.pop(sheetContext);
                            await _editChild(groupIndex, childIndex);
                          case 'up':
                            if (childIndex > 0) {
                              _moveChild(
                                groupIndex,
                                childIndex,
                                childIndex - 1,
                              );
                              setSheetState(() {});
                            }
                          case 'down':
                            if (childIndex < group.children.length - 1) {
                              _moveChild(
                                groupIndex,
                                childIndex,
                                childIndex + 1,
                              );
                              setSheetState(() {});
                            }
                          case 'move':
                            Navigator.pop(sheetContext);
                            await _moveChildToGroup(groupIndex, childIndex);
                          case 'toggle':
                            _toggleChild(groupIndex, childIndex);
                            setSheetState(() {});
                          case 'delete':
                            Navigator.pop(sheetContext);
                            await _deleteChild(groupIndex, childIndex);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(value: 'edit', child: Text('修改')),
                        PopupMenuItem(
                          value: 'up',
                          enabled: childIndex > 0,
                          child: const Text('上移'),
                        ),
                        PopupMenuItem(
                          value: 'down',
                          enabled: childIndex < group.children.length - 1,
                          child: const Text('下移'),
                        ),
                        const PopupMenuItem(
                          value: 'move',
                          child: Text('移动到…'),
                        ),
                        const PopupMenuItem(
                          value: 'toggle',
                          child: Text('开启 / 关闭'),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('删除'),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('在组内添加元素'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _addChild(groupIndex);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _setRootStatus(int index, bool value) {
    final item = _modules[index];
    setState(() => _modules[index] = item.copyWith(status: value));
  }

  Future<void> _showPresetSheet() async {
    final template = await showHikerAdaptiveBottomSheet<HikerHomeModule>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final entry in _presets)
            ListTile(
              leading: Icon(entry.icon),
              title: Text(entry.label),
              subtitle: Text(entry.module.type),
              onTap: () => Navigator.pop(context, entry.module),
            ),
        ],
      ),
    );
    if (template == null || !mounted) return;
    final name = _uniqueName(template.name);
    final created = template.copyWith(name: name);
    final edited = await _showModuleDialog(created, replacingName: null);
    if (edited != null) setState(() => _modules.add(edited));
  }

  Future<void> _addModule(int pattern) async {
    final seed = _blankModule(pattern);
    final edited = await _showModuleDialog(seed, replacingName: null);
    if (edited != null) setState(() => _modules.add(edited));
  }

  Future<void> _addChild(int groupIndex) async {
    final existing = _modules[groupIndex].children;
    final seed = _blankModule(0);
    final edited = await _showModuleDialog(
      seed,
      replacingName: null,
      additionalNames: existing,
    );
    if (edited == null) return;
    setState(() {
      final group = _modules[groupIndex];
      _modules[groupIndex] = group.copyWith(
        children: [...group.children, edited],
      );
    });
  }

  Future<void> _addGroup() async {
    final name = _uniqueName('书签组');
    final group = await _showGroupDialog(
      HikerHomeModule(name: name, pattern: 3, foldStatus: true),
      replacingName: null,
    );
    if (group != null) setState(() => _modules.add(group));
  }

  Future<void> _editModule(int index) async {
    final current = _modules[index];
    final updated = current.pattern == 3
        ? await _showGroupDialog(current, replacingName: current.name)
        : await _showModuleDialog(current, replacingName: current.name);
    if (updated != null) setState(() => _modules[index] = updated);
  }

  Future<void> _editChild(int groupIndex, int childIndex) async {
    final current = _modules[groupIndex].children[childIndex];
    final updated = await _showModuleDialog(
      current,
      replacingName: current.name,
    );
    if (updated == null) return;
    setState(() {
      final group = _modules[groupIndex];
      final children = List<HikerHomeModule>.of(group.children);
      children[childIndex] = updated;
      _modules[groupIndex] = group.copyWith(children: children);
    });
  }

  Future<HikerHomeModule?> _showModuleDialog(
    HikerHomeModule initial, {
    required String? replacingName,
    Iterable<HikerHomeModule> additionalNames = const <HikerHomeModule>[],
  }) async {
    final created = await showDialog<HikerHomeModule>(
      context: context,
      builder: (context) => _ModuleDialog(
        initial: initial,
        roots: [..._modules, ...additionalNames],
        replacingName: replacingName,
      ),
    );
    return created;
  }

  Future<HikerHomeModule?> _showGroupDialog(
    HikerHomeModule initial, {
    required String? replacingName,
  }) {
    return showDialog<HikerHomeModule>(
      context: context,
      builder: (context) => _GroupDialog(
        initial: initial,
        roots: _modules,
        replacingName: replacingName,
      ),
    );
  }

  HikerHomeModule _blankModule(int pattern) {
    final name = switch (pattern) {
      1 => _uniqueName('快捷语法'),
      2 => _uniqueName('代码块'),
      _ => _uniqueName('书签'),
    };
    return HikerHomeModule(name: name, pattern: pattern);
  }

  String _uniqueName(String desired) {
    var candidate = desired;
    var index = 2;
    while (HikerHomeTheme.validateModuleName(
          candidate,
          roots: _modules,
        ) !=
        null) {
      candidate = '$desired$index';
      index++;
    }
    return candidate;
  }

  void _moveRoot(int from, int to) {
    setState(() {
      final item = _modules.removeAt(from);
      _modules.insert(to, item);
    });
  }

  void _moveChild(int groupIndex, int from, int to) {
    setState(() {
      final group = _modules[groupIndex];
      final children = List<HikerHomeModule>.of(group.children);
      final item = children.removeAt(from);
      children.insert(to, item);
      _modules[groupIndex] = group.copyWith(children: children);
    });
  }

  Future<void> _moveRootToGroup(int rootIndex) async {
    final from = _modules[rootIndex];
    final targets = <String?>[
      null,
      for (final item in _modules)
        if (item.pattern == 3 && item.name != from.name) item.name,
    ];
    final choice = await _chooseTarget('移动到', targets);
    if (choice == null) return;
    final target = choice.value;
    setState(() {
      final item = _modules.removeAt(rootIndex);
      if (target == null) {
        _modules.add(item);
      } else {
        final groupIndex = _modules.indexWhere(
          (group) => group.pattern == 3 && group.name == target,
        );
        final group = _modules[groupIndex];
        _modules[groupIndex] = group.copyWith(
          children: [...group.children, item],
        );
      }
    });
  }

  Future<void> _moveChildToGroup(int groupIndex, int childIndex) async {
    final source = _modules[groupIndex];
    final targets = <String?>[
      null,
      for (final item in _modules)
        if (item.pattern == 3 && item.name != source.name) item.name,
    ];
    final choice = await _chooseTarget('移动到', targets);
    if (choice == null) return;
    final target = choice.value;
    if (target == source.name) return;
    setState(() {
      final children = List<HikerHomeModule>.of(source.children);
      final item = children.removeAt(childIndex);
      _modules[groupIndex] = source.copyWith(children: children);
      if (target == null) {
        _modules.add(item);
      } else {
        final targetIndex = _modules.indexWhere(
          (group) => group.pattern == 3 && group.name == target,
        );
        final group = _modules[targetIndex];
        _modules[targetIndex] = group.copyWith(
          children: [...group.children, item],
        );
      }
    });
  }

  Future<_TargetChoice?> _chooseTarget(
    String title,
    List<String?> targets,
  ) async {
    if (targets.length == 1) return _TargetChoice(targets.single);
    return showHikerAdaptiveBottomSheet<_TargetChoice>(
      context: context,
      borderRadius: Style.mdRadius,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          for (final target in targets)
            ListTile(
              title: Text(target ?? '未分组（主题根目录）'),
              leading: Icon(
                target == null ? Icons.home_outlined : Icons.folder_outlined,
              ),
              onTap: () => Navigator.pop(
                context,
                _TargetChoice(target),
              ),
            ),
        ],
      ),
    );
  }

  void _toggleChild(int groupIndex, int childIndex) {
    final group = _modules[groupIndex];
    final children = List<HikerHomeModule>.of(group.children);
    final item = children[childIndex];
    children[childIndex] = item.copyWith(status: !item.status);
    setState(() => _modules[groupIndex] = group.copyWith(children: children));
  }

  Future<void> _deleteRoot(int index) async {
    final item = _modules[index];
    final confirmed = await _confirmDelete(
      item.pattern == 3
          ? '删除书签组「${item.name}」及组内 ${item.children.length} 个元素？'
          : '删除元素「${item.name}」？',
    );
    if (confirmed == true && mounted) {
      setState(() => _modules.removeAt(index));
    }
  }

  Future<void> _deleteChild(int groupIndex, int childIndex) async {
    final item = _modules[groupIndex].children[childIndex];
    final confirmed = await _confirmDelete('删除元素「${item.name}」？');
    if (confirmed != true || !mounted) return;
    setState(() {
      final group = _modules[groupIndex];
      final children = List<HikerHomeModule>.of(group.children)
        ..removeAt(childIndex);
      _modules[groupIndex] = group.copyWith(children: children);
    });
  }

  Future<bool?> _confirmDelete(String message) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('确认删除'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _save() {
    final name = _themeName.text.trim();
    if (name.isEmpty || name.length > 25) {
      setState(() => _error = '主题名称长度应为 1–25 个字符');
      return;
    }
    if (widget.occupiedNames.contains(name)) {
      setState(() => _error = '主题名称已存在：$name');
      return;
    }
    final names = <HikerHomeModule>[];
    for (final module in _modules) {
      final invalid = HikerHomeTheme.validateModuleName(
        module.name,
        roots: names,
      );
      if (invalid != null) {
        setState(() => _error = invalid);
        return;
      }
      names.add(module.copyWith(children: const <HikerHomeModule>[]));
      if (module.pattern == 3) {
        for (final child in module.children) {
          final childInvalid = HikerHomeTheme.validateModuleName(
            child.name,
            roots: names,
          );
          if (childInvalid != null) {
            setState(() => _error = childInvalid);
            return;
          }
          names.add(child.copyWith(children: const <HikerHomeModule>[]));
        }
      }
    }
    final count = int.tryParse(_settings['maxHomeCount']!.text.trim());
    if (count == null || count < 1 || count > 100) {
      setState(() => _error = '常用小程序加载数应为 1–100');
      return;
    }
    final yiYanTextSize = int.tryParse(
      _settings['yiYanTextSize']!.text.trim(),
    );
    if (yiYanTextSize == null || yiYanTextSize < 10 || yiYanTextSize > 48) {
      setState(() => _error = '一言字号应为 10–48');
      return;
    }
    final yiYanTextColor = _settings['yiYanTextColor']!.text.trim();
    if (!RegExp(
      r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
    ).hasMatch(yiYanTextColor)) {
      setState(() => _error = '一言颜色应为 #RRGGBB 或 #AARRGGBB');
      return;
    }
    final settings = _settingsSnapshot();
    Navigator.pop(
      context,
      widget.theme.copyWith(
        name: name,
        modules: List<HikerHomeModule>.unmodifiable(_modules),
        settings: settings,
        updatedAt: DateTime.now(),
      ),
    );
  }
}

class _TargetChoice {
  const _TargetChoice(this.value);
  final String? value;
}

class _ModuleDialog extends StatefulWidget {
  const _ModuleDialog({
    required this.initial,
    required this.roots,
    required this.replacingName,
  });

  final HikerHomeModule initial;
  final List<HikerHomeModule> roots;
  final String? replacingName;

  @override
  State<_ModuleDialog> createState() => _ModuleDialogState();
}

class _ModuleDialogState extends State<_ModuleDialog> {
  late final Map<String, TextEditingController> _fields;
  String? _error;

  int get pattern => widget.initial.pattern;

  @override
  void initState() {
    super.initState();
    _fields = {
      'name': TextEditingController(text: widget.initial.name),
      'title': TextEditingController(text: widget.initial.title),
      'url': TextEditingController(text: widget.initial.url),
      'icon': TextEditingController(text: widget.initial.icon),
      'desc': TextEditingController(text: widget.initial.desc),
      'type': TextEditingController(
        text: widget.initial.type.isEmpty
            ? 'icon_small_4'
            : widget.initial.type,
      ),
      'code': TextEditingController(text: widget.initial.code),
    };
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = pattern == 2;
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      title: Text(
        code
            ? '代码块'
            : pattern == 1
            ? '快捷语法'
            : '书签元素',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field('name', 'ID 名称（中文、英文、数字、下划线）'),
              if (code)
                _field('code', '代码：立即执行函数并 return Array', maxLines: 8)
              else ...[
                _field('title', '标题 title'),
                _field('url', pattern == 1 ? '功能性语法' : '链接 url', maxLines: 3),
                _field('icon', '图标地址 icon'),
                _field('desc', '描述 desc'),
                _field('type', '组件类型 col_type'),
              ],
              if (pattern == 1)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '支持 <Fold>、<Switch>、<Tab> 等海阔快速语法',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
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
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }

  Widget _field(String key, String label, {int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: ValueKey('hiker-home-module-$key'),
        controller: _fields[key],
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  void _submit() {
    final name = _fields['name']!.text.trim();
    final error = HikerHomeTheme.validateModuleName(
      name,
      roots: widget.roots,
      replacingName: widget.replacingName,
    );
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(
      context,
      widget.initial.copyWith(
        name: name,
        title: _fields['title']!.text.trim(),
        url: _fields['url']!.text.trim(),
        icon: _fields['icon']!.text.trim(),
        desc: _fields['desc']!.text.trim(),
        type: _fields['type']!.text.trim().isEmpty
            ? 'icon_small_4'
            : _fields['type']!.text.trim(),
        code: _fields['code']!.text,
      ),
    );
  }
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({
    required this.initial,
    required this.roots,
    required this.replacingName,
  });

  final HikerHomeModule initial;
  final List<HikerHomeModule> roots;
  final String? replacingName;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final TextEditingController _name;
  late final TextEditingController _mark;
  late bool _foldStatus;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial.name);
    _mark = TextEditingController(text: widget.initial.mark);
    _foldStatus = widget.initial.foldStatus;
  }

  @override
  void dispose() {
    _name.dispose();
    _mark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      title: const Text('书签组'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('hiker-home-group-name'),
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'ID 名称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _mark,
              decoration: const InputDecoration(
                labelText: '标识（同标识的组组成一个 Tab）',
                border: OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('默认展开'),
              value: _foldStatus,
              onChanged: (value) => setState(() => _foldStatus = value),
            ),
            if (_error != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            final error = HikerHomeTheme.validateModuleName(
              name,
              roots: widget.roots,
              replacingName: widget.replacingName,
            );
            if (error != null) {
              setState(() => _error = error);
              return;
            }
            Navigator.pop(
              context,
              widget.initial.copyWith(
                name: name,
                mark: _mark.text.trim(),
                foldStatus: _foldStatus,
              ),
            );
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _PresetEntry {
  const _PresetEntry(this.label, this.icon, this.module);
  final String label;
  final IconData icon;
  final HikerHomeModule module;
}

const _presets = <_PresetEntry>[
  _PresetEntry(
    '内容收藏',
    Icons.favorite_outline,
    HikerHomeModule(
      name: '收藏',
      title: '收藏',
      url: 'hiker://collection',
      icon: 'hiker://images/collection',
      type: 'icon_5',
    ),
  ),
  _PresetEntry(
    '内容历史',
    Icons.history,
    HikerHomeModule(
      name: '历史',
      title: '历史',
      url: 'hiker://history',
      icon: 'hiker://images/home_history2',
      type: 'icon_5',
    ),
  ),
  _PresetEntry(
    '搜索框',
    Icons.search,
    HikerHomeModule(
      name: '搜索框',
      url: 'hiker://search',
      icon: 'hiker://images/search',
      type: 'icon_1_search',
    ),
  ),
  _PresetEntry(
    '常用小程序',
    Icons.widgets_outlined,
    HikerHomeModule(
      name: '常用小程序',
      pattern: 2,
      code: 'var rules=getLastRules(maxHomeCount); rules',
    ),
  ),
  _PresetEntry(
    '分割线',
    Icons.horizontal_rule,
    HikerHomeModule(
      name: 'line_blank',
      notes: 'line_blank',
      type: 'line_blank',
    ),
  ),
  _PresetEntry(
    '文本',
    Icons.notes,
    HikerHomeModule(name: '文本', title: '文本', type: 'text_1'),
  ),
];
