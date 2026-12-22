import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_controller.dart';
import 'package:yuanying/modules/hiker/controllers/hiker_rule_edit_controller.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';
import 'package:yuanying/modules/hiker/services/hiker_created_rule_prompt_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/views/hiker_code_editor_page.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_dev_assistant_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_manager_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_edit_fields.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_template_sheet.dart';

const ButtonStyle _updateDialogActionStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll<Size>(Size(44, 40)),
  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
    EdgeInsets.symmetric(horizontal: 8),
  ),
  visualDensity: VisualDensity(horizontal: -2, vertical: -1),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class HikerRuleEditPage extends StatefulWidget {
  const HikerRuleEditPage({
    super.key,
    this.rule,
    this.initialDraft,
    this.runtimeFactory,
    this.qjsPluginStateProvider,
  });

  final HikerRule? rule;
  final HikerRuleDraft? initialDraft;
  final HikerRuntimeService Function()? runtimeFactory;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;

  @override
  State<HikerRuleEditPage> createState() => _HikerRuleEditPageState();
}

class _HikerRuleEditPageState extends State<HikerRuleEditPage> {
  final _scrollController = ScrollController();
  final _listKey = GlobalKey();
  final _basicKey = GlobalKey();
  final _classKey = GlobalKey();
  final _parserKey = GlobalKey();
  final _otherKey = GlobalKey();

  late final String _tag;
  late final HikerRuleEditController controller;
  late final HikerRule? _initialRule;
  bool _isImportedDraft = false;

  bool _allowPop = false;
  bool _jumpBusy = false;

  final Map<String, bool> _sectionExpanded = {
    'basic': true,
    'class': false,
    'parser': true,
    'other': false,
  };

  static const _types = <String, String>{
    'all': '聚合',
    'video': '视频',
    'music': '音频',
    'live': '直播',
    'cartoon': '漫画',
    'read': '阅读',
    'picture': '图集',
    'news': '资讯',
    'tool': '工具',
    'other': '其它',
  };

  static const _styles = <String>[
    'text_1',
    'text_2',
    'text_3',
    'text_4',
    'text_5',
    'text_center_1',
    'movie_1',
    'movie_2',
    'movie_3',
    'movie_1_left_pic',
    'movie_1_vertical_pic',
    'movie_1_vertical_pic_blur',
    'movie_3_marquee',
    'pic_1',
    'pic_2',
    'pic_3',
    'pic_1_full',
    'pic_1_center',
    'pic_3_square',
    'pic_1_card',
    'pic_2_card',
    'icon_1_search',
    'icon_2',
    'icon_2_round',
    'icon_3_round_fill',
    'icon_3_fill',
    'icon_small_3',
    'icon_4',
    'icon_4_card',
    'icon_small_4',
    'icon_round_4',
    'icon_round_small_4',
    'icon_5',
    'icon_5_no_crop',
    'long_text',
    'rich_text',
    'avatar',
    'text_icon',
    'x5_webview_single',
    'video',
    'line',
    'line_blank',
    'blank_block',
    'big_blank_block',
    'big_big_blank_block',
    'flex_button',
    'scroll_button',
    'card_pic_2',
    'card_pic_3',
    'card_pic_3_center',
    'card_pic_1',
    'card_pic_2_2',
    'card_pic_2_2_left',
    'input',
    'icon_1_left_pic',
  ];

  @override
  void initState() {
    super.initState();
    final arguments = Get.arguments;
    _initialRule =
        widget.rule ??
        switch (arguments) {
          HikerRule value => value,
          Map value => value['rule'] as HikerRule?,
          _ => null,
        };
    final initialDraft =
        widget.initialDraft ??
        switch (arguments) {
          Map value => value['draft'] as HikerRuleDraft?,
          _ => null,
        };
    _isImportedDraft =
        arguments is Map && arguments['resultKind'] == 'imported';
    _tag = 'hiker_rule_edit_${identityHashCode(this)}';
    controller = Get.put(
      HikerRuleEditController(
        Get.find<HikerRuleStore>(),
        rule: _initialRule,
        initialDraft: initialDraft,
      ),
      tag: _tag,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    Get.delete<HikerRuleEditController>(tag: _tag, force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _requestPop();
      },
      child: Scaffold(
        extendBody: true,
        appBar: AppBar(
          leadingWidth: 56,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: '返回',
            onPressed: _requestPop,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(_initialRule == null ? '新增小程序' : '编辑小程序'),
          actions: [
            Obx(
              () => IconButton(
                tooltip: controller.saveLabel.value,
                onPressed: controller.saving.value ? null : _save,
                icon: controller.saving.value
                    ? const SizedBox.square(
                        dimension: 19,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
              ),
            ),
            IconButton(
              tooltip: '追加开发者签名',
              onPressed: _appendDeveloperName,
              icon: const Icon(Icons.person_outline),
            ),
            IconButton(
              tooltip: '更多',
              onPressed: _showMore,
              icon: const Icon(Icons.more_vert),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Material(
          color: colors.surfaceContainerLowest,
          child: ListView(
            key: _listKey,
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              12,
              12,
              12,
              HikerPageInsets.scrollBottom(
                context,
                fixedBarHeight: 68,
              ),
            ),
            children: [
              _basicSection(),
              const SizedBox(height: 12),
              _classSection(),
              const SizedBox(height: 12),
              _parserSection(),
              const SizedBox(height: 12),
              _otherSection(),
            ],
          ),
        ),
        bottomNavigationBar: Obx(
          () => HikerRuleBottomBar(
            updateLabel: controller.saveLabel.value,
            onJump: _showQuickJump,
            onPages: _managePages,
            onUpdate: _save,
            onTemplates: _chooseTemplate,
            onAssistant: _openAssistant,
          ),
        ),
      ),
    );
  }

  Widget _basicSection() {
    return KeyedSubtree(
      key: _basicKey,
      child: _EditSection(
        title: '基础规则',
        icon: Icons.tune_rounded,
        expanded: _sectionExpanded['basic']!,
        onToggle: () => setState(
          () => _sectionExpanded['basic'] = !_sectionExpanded['basic']!,
        ),
        children: [
          _field('title', '小程序名称', 'title'),
          _typeField(),
          _field('author', '小程序作者', 'author'),
          _versionField(),
          _field(
            'group',
            '小程序分组（名称前加①、②等序号可排序）',
            'group',
            actionIcon: Icons.arrow_drop_down,
            actionTooltip: '选择已有分组',
            onActionTap: _selectGroup,
          ),
          _field(
            'icon',
            '小程序图标地址（支持色值）',
            'icon',
            actionIcon: Icons.palette_outlined,
            actionTooltip: '选择图标颜色',
            onActionTap: _selectIconColor,
          ),
          _field(
            'url',
            '小程序链接（可不填，可只填搜索相关内容）',
            'url',
            onHashTap: () => _prefixEmptyRule('url'),
          ),
          _styleField('col_type', '显示样式'),
        ],
      ),
    );
  }

  Widget _classSection() {
    return KeyedSubtree(
      key: _classKey,
      child: _EditSection(
        title: '分类规则',
        icon: Icons.category_outlined,
        summary: '分类 · 地区 · 年代 · 排序',
        expanded: _sectionExpanded['class']!,
        onToggle: () => setState(
          () => _sectionExpanded['class'] = !_sectionExpanded['class']!,
        ),
        children: [
          _field('class_name', '分类名称', 'class_name'),
          _field('class_url', '分类替换词', 'class_url'),
          _field('area_name', '地区名称', 'area_name'),
          _field('area_url', '地区替换词', 'area_url'),
          _field('year_name', '年代名称', 'year_name'),
          _field('year_url', '年代替换词', 'year_url'),
          _field('sort_name', '排序名称', 'sort_name'),
          _field('sort_url', '排序替换词', 'sort_url'),
        ],
      ),
    );
  }

  Widget _parserSection() {
    return KeyedSubtree(
      key: _parserKey,
      child: _EditSection(
        title: '解析规则',
        icon: Icons.code_rounded,
        expanded: _sectionExpanded['parser']!,
        onToggle: () => setState(
          () => _sectionExpanded['parser'] = !_sectionExpanded['parser']!,
        ),
        children: [
          _codeField(
            'find_rule',
            '解析规则（列表;标题;图片;描述;链接）',
          ),
          _field(
            'search_url',
            '搜索链接（**作为占位符，支持/开头不写域名）',
            'search_url',
            onHashTap: () => _prefixEmptyRule('search_url'),
          ),
          _codeField(
            'searchFind',
            '搜索解析规则（列表;标题;链接;描述;详情;图片）',
          ),
          _styleField('detail_col_type', '二级列表显示样式'),
          _codeField(
            'detail_find_rule',
            '二级列表解析规则（列表;标题;图片;描述;链接）',
          ),
          _styleField('sdetail_col_type', '搜索二级列表显示样式'),
          _codeField(
            'sdetail_find_rule',
            '搜索二级列表解析规则（列表;标题;图片;描述;链接）',
          ),
          _codeField('last_chapter_rule', '最新章节解析规则'),
        ],
      ),
    );
  }

  Widget _otherSection() {
    return KeyedSubtree(
      key: _otherKey,
      child: _EditSection(
        title: '其它规则',
        icon: Icons.more_horiz_rounded,
        summary: '全局 UA · JS 预处理 · 网络代理',
        expanded: _sectionExpanded['other']!,
        onToggle: () => setState(
          () => _sectionExpanded['other'] = !_sectionExpanded['other']!,
        ),
        children: [
          HikerRuleDropdownField(
            label: '全局UA（以url里面的ua优先）',
            fieldName: 'ua',
            value: _normalizedUa(controller.draft.text('ua')),
            items: const [
              DropdownMenuItem(value: 'auto', child: Text('auto / 自动')),
              DropdownMenuItem(value: 'mobile', child: Text('mobile / 手机')),
              DropdownMenuItem(value: 'pc', child: Text('pc / 桌面')),
            ],
            onChanged: (value) {
              if (value != null) controller.updateField('ua', value);
            },
          ),
          _codeField(
            'preRule',
            'JS预处理（在解析规则和搜索解析规则执行前执行）',
          ),
          _field(
            'proxy',
            '网络请求代理（一行一个，替换词=>代理）',
            'proxy',
          ),
        ],
      ),
    );
  }

  Widget _field(
    String key,
    String label,
    String fieldName, {
    int minLines = 1,
    int maxLines = 1,
    TextInputType? keyboardType,
    VoidCallback? onHashTap,
    IconData? actionIcon,
    String? actionTooltip,
    VoidCallback? onActionTap,
  }) {
    return HikerRuleField(
      label: label,
      fieldName: fieldName,
      controller: controller.controllerFor(key),
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onHashTap: onHashTap,
      actionIcon: actionIcon,
      actionTooltip: actionTooltip,
      onActionTap: onActionTap,
      errorText: controller.validation.value?.errors[key],
    );
  }

  Widget _codeField(String key, String label) {
    return HikerRuleField(
      label: label,
      fieldName: key,
      controller: controller.controllerFor(key),
      code: true,
      onCodeTap: () => _editCode(key, label),
      errorText: controller.validation.value?.errors[key],
    );
  }

  Widget _typeField() {
    final value = controller.draft.type;
    final label = _types[value] ?? value;
    return HikerRulePickerField(
      label: '小程序类别',
      fieldName: 'type',
      value: value.isEmpty ? '' : '$label  ($value)',
      onTap: _selectType,
    );
  }

  Future<void> _selectType() async {
    final current = controller.draft.type;
    final selected = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              '请选择类别',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          Flexible(
            child: GridView.builder(
              key: const ValueKey('hiker-type-picker-grid'),
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: 40,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _types.length,
              itemBuilder: (context, index) {
                final entry = _types.entries.elementAt(index);
                return _HikerChoiceTile(
                  key: ValueKey('hiker-type-${entry.key}'),
                  label: '${entry.value}  (${entry.key})',
                  selected: entry.key == current,
                  onTap: () => Navigator.pop(context, entry.key),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (selected != null) {
      controller.updateField('type', selected);
      if (mounted) setState(() {});
    }
  }

  Widget _styleField(String key, String label) {
    final value = controller.draft.text(key);
    return HikerRulePickerField(
      label: label,
      fieldName: key,
      value: value,
      onTap: () => _selectDisplayStyle(key),
      errorText: controller.validation.value?.errors[key],
    );
  }

  Future<void> _selectDisplayStyle(String key) async {
    final current = controller.draft.text(key);
    final selected = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              '请选择显示样式',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          Flexible(
            child: GridView.builder(
              key: const ValueKey('hiker-style-picker-grid'),
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 40,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _styles.length,
              itemBuilder: (context, index) {
                final style = _styles[index];
                return _HikerChoiceTile(
                  key: ValueKey('hiker-style-$style'),
                  label: style,
                  selected: style == current,
                  onTap: () => Navigator.pop(context, style),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (selected != null) {
      controller.updateField(key, selected);
      if (mounted) setState(() {});
    }
  }

  Widget _versionField() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: _field(
              'version',
              '小程序版本',
              'version',
              keyboardType: TextInputType.number,
            ),
          ),
          TextButton(
            onPressed: controller.incrementVersion,
            child: const Text('+ 1'),
          ),
        ],
      ),
    );
  }

  Future<void> _editCode(String key, String label) async {
    final value = await showHikerCodeEditor(
      context,
      title: '$label · $key',
      initialValue: controller.controllerFor(key).text,
    );
    if (value != null) controller.updateField(key, value);
  }

  void _prefixEmptyRule(String key) {
    final current = controller.controllerFor(key).text;
    const prefix = 'hiker://empty##';
    final next = current.startsWith(prefix) ? current : '$prefix$current';
    controller.updateField(key, next);
  }

  Future<void> _selectGroup() async {
    final groups = Get.find<HikerRuleStore>().groups;
    final value = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) {
        final values = <({String label, String value})>[
          (label: '不分组', value: ''),
          for (final group in groups) (label: group, value: group),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                '请选择标签/分组',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            Flexible(
              child: GridView.builder(
                key: const ValueKey('hiker-group-picker-grid'),
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 40,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: values.length,
                itemBuilder: (context, index) {
                  final entry = values[index];
                  return _HikerChoiceTile(
                    key: ValueKey(
                      entry.value.isEmpty
                          ? 'hiker-group-none'
                          : 'hiker-group-${entry.value}',
                    ),
                    label: entry.label,
                    selected: entry.value == controller.draft.group,
                    onTap: () => Navigator.pop(context, entry.value),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
    if (value != null) controller.updateField('group', value);
  }

  Future<void> _selectIconColor() async {
    const palette = <String>[
      '#E53935',
      '#D81B60',
      '#8E24AA',
      '#5E35B1',
      '#3949AB',
      '#1E88E5',
      '#039BE5',
      '#00ACC1',
      '#00897B',
      '#43A047',
      '#7CB342',
      '#FDD835',
      '#FB8C00',
      '#F4511E',
      '#6D4B41',
      '#546E7A',
    ];
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('选择图标颜色'),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        content: SizedBox(
          width: 320,
          child: GridView.builder(
            key: const ValueKey('hiker-icon-color-grid'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisExtent: 52,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: palette.length,
            itemBuilder: (context, index) {
              final color = palette[index];
              return Center(
                child: InkWell(
                  key: ValueKey('hiker-icon-color-$color'),
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => Navigator.pop(context, color),
                  child: Tooltip(
                    message: color,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(
                          int.parse('FF${color.substring(1)}', radix: 16),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('清除颜色'),
          ),
        ],
      ),
    );
    if (value != null) controller.updateField('icon', value);
  }

  Future<void> _managePages() async {
    final result = await showHikerPageManager(
      context,
      pages: controller.pages,
    );
    if (result == null) return;
    final normalized = <String>{};
    for (final page in result) {
      if (!normalized.add(page.path.trim())) {
        SmartDialog.showToast('子页面 path 重复：${page.path}');
        return;
      }
    }
    controller.setPages(result);
  }

  Future<void> _chooseTemplate() async {
    final template = await showHikerRuleTemplateSheet(context);
    if (template == null) return;
    controller.applyTemplate(template);
    if (mounted) setState(() {});
    SmartDialog.showToast('已应用模板：${template.name}');
  }

  Future<void> _openAssistant() async {
    await showHikerDevAssistant(
      context,
      rule: controller.draft.toRule(),
      runtime:
          widget.runtimeFactory?.call() ??
          HikerRuntimeService(Get.find<HikerRuleStore>()),
    );
  }

  Future<void> _showQuickJump() async {
    if (_jumpBusy) return;
    _jumpBusy = true;
    try {
      final target = await showHikerAdaptiveBottomSheet<String>(
        context: context,
        builder: (context) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _jumpItem('基础规则', 'basic'),
              _jumpItem('分类规则', 'class'),
              _jumpItem('解析规则', 'parser'),
              _jumpItem('其它规则', 'other'),
            ],
          ),
        ),
      );
      if (target == null || !mounted) return;

      final key = switch (target) {
        'class' => _classKey,
        'parser' => _parserKey,
        'other' => _otherKey,
        _ => _basicKey,
      };

      if (_sectionExpanded[target] != true) {
        setState(() => _sectionExpanded[target] = true);
        await Future<void>.delayed(const Duration(milliseconds: 260));
      } else {
        await WidgetsBinding.instance.endOfFrame;
      }

      if (!mounted) return;
      await _centerTo(key);
    } finally {
      _jumpBusy = false;
    }
  }

  Widget _jumpItem(String title, String value) {
    return ListTile(
      leading: const Icon(Icons.arrow_downward),
      title: Text(title),
      onTap: () => Navigator.pop(context, value),
    );
  }

  Future<void> _centerTo(GlobalKey key) async {
    if (!_scrollController.hasClients) return;
    final targetContext = key.currentContext;
    if (targetContext == null) return;
    final targetBox = targetContext.findRenderObject();
    if (targetBox is! RenderBox || !targetBox.hasSize) return;
    final listContext = _listKey.currentContext;
    if (listContext == null) return;
    final listBox = listContext.findRenderObject();
    if (listBox is! RenderBox) return;

    final position = _scrollController.position;
    final dy = targetBox.localToGlobal(Offset.zero, ancestor: listBox).dy;
    final offset = (position.pixels + dy - 12).clamp(
      0.0,
      position.maxScrollExtent,
    );

    await _scrollController.animateTo(
      offset,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _showMore() async {
    final action = await showHikerAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 20),
        children: [
          ListTile(
            leading: const Icon(Icons.dashboard_customize_outlined),
            title: const Text('规则模板'),
            onTap: () => Navigator.pop(context, 'template'),
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('测试首页'),
            onTap: () => Navigator.pop(context, 'home'),
          ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('测试搜索'),
            onTap: () => Navigator.pop(context, 'search'),
          ),
          ListTile(
            leading: const Icon(Icons.text_fields),
            title: const Text('批量替换文本'),
            onTap: () => Navigator.pop(context, 'replace'),
          ),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('开发者手册'),
            onTap: () => Navigator.pop(context, 'manual'),
          ),
        ],
      ),
    );
    switch (action) {
      case 'template':
        await _chooseTemplate();
      case 'home':
        await _testRule(openSearch: false);
      case 'search':
        await _testRule(openSearch: true);
      case 'replace':
        await _replaceText();
      case 'manual':
        await Get.toNamed(AppPages.hikerDeveloperManual);
    }
  }

  Future<void> _testRule({required bool openSearch}) async {
    if (controller.draft.title.trim().isEmpty) {
      SmartDialog.showToast('请先填写小程序名称');
      return;
    }
    final ready = await ensureHikerQjsRuntimeReady(
      context,
      stateProvider: widget.qjsPluginStateProvider,
    );
    if (!mounted || !ready) return;
    await Get.toNamed(
      AppPages.hikerContent,
      arguments: {
        'rule': controller.draft.toRule(),
        'runtime': widget.runtimeFactory?.call(),
        'openSearch': openSearch,
      },
    );
  }

  Future<void> _replaceText() async {
    final oldText = await showHikerInputDialog(
      context,
      title: '批量替换文本',
      hint: '要查找的文本',
      initialValue: '',
      confirmText: '下一步',
    );
    if (oldText == null || oldText.isEmpty || !mounted) return;
    final newText = await showHikerInputDialog(
      context,
      title: '批量替换文本',
      hint: '替换为（可留空）',
      initialValue: '',
      confirmText: '替换',
    );
    if (newText == null || !mounted) return;
    for (final key in HikerRuleEditController.fieldLabels.keys) {
      final value = controller.controllerFor(key).text;
      if (value.contains(oldText)) {
        controller.updateField(key, value.replaceAll(oldText, newText));
      }
    }
    SmartDialog.showToast('已替换当前规则中的匹配文本');
  }

  Future<void> _appendDeveloperName() async {
    final store = Get.find<HikerRuleStore>();
    final name = await showHikerInputDialog(
      context,
      title: '开发者签名',
      initialValue: store.developerName,
      hint: '输入开发者名称',
      confirmText: '保存并追加',
    );
    final normalized = name?.trim() ?? '';
    if (!mounted || normalized.isEmpty) return;
    await store.setDeveloperName(normalized);
    final author = controller.controllerFor('author').text.trim();
    final next = author.isEmpty || author == normalized
        ? normalized
        : author.contains(normalized)
        ? author
        : '$author&$normalized';
    controller.updateField('author', next);
    SmartDialog.showToast('开发者签名已追加');
  }

  Future<void> _save() async {
    final validation = controller.validate();
    if (!validation.valid) {
      SmartDialog.showToast(validation.firstMessage);
      return;
    }
    final store = Get.find<HikerRuleStore>();
    final title = controller.draft.title.trim();
    final existing = store.rule(title);
    final ownTitle = controller.originalRule?.title;
    final overwritesOther = existing != null && ownTitle != title;
    final createsRule = controller.isNew && existing == null;
    try {
      if (existing == null) {
        await _finishSave(await controller.save(), created: createsRule);
        return;
      }
      final choice = await _showUpdateDialog(
        existing,
        overwritesOther: overwritesOther,
      );
      if (choice == null || !mounted) return;
      final saved = overwritesOther
          ? await controller.saveOverwritingExisting(
              existing,
              incrementVersion: choice.incrementVersion,
              preserveGroupAndIcon: choice.preserveGroupAndIcon,
              preserveTitleColor: choice.preserveTitleColor,
            )
          : await controller.save(
              incrementVersion: choice.incrementVersion,
              preserveGroupAndIcon: choice.preserveGroupAndIcon,
              preserveTitleColor: choice.preserveTitleColor,
            );
      await _finishSave(saved, created: false);
    } on Object catch (error) {
      SmartDialog.showToast('保存失败：$error');
    }
  }

  Future<void> _finishSave(HikerRule saved, {required bool created}) async {
    if (Get.isRegistered<HikerController>()) {
      final hiker = Get.find<HikerController>();
      await hiker.load();
      hiker.followGroupOf(saved);
    }
    final promptStore = Get.isRegistered<HikerCreatedRulePromptStore>()
        ? Get.find<HikerCreatedRulePromptStore>()
        : Get.put(HikerCreatedRulePromptStore(), permanent: true);
    final deferredToWorkspace = promptStore.hasPresentationHost;
    promptStore.reportSaved(
      saved,
      created: created,
      imported: _isImportedDraft,
    );
    if (!mounted) return;
    // 工作台接管时由它决定显示打开条还是普通 toast；没有工作台时保留
    // 独立编辑页自己的保存提示，避免任何场景丢失反馈。
    if (!deferredToWorkspace) {
      showHikerToast(HikerCreatedRulePromptStore.savedToastMessage);
    }
    _allowPop = true;
    Navigator.pop(context, saved);
  }

  Future<_HikerUpdateChoice?> _showUpdateDialog(
    HikerRule existing, {
    required bool overwritesOther,
  }) {
    final current = controller.draft;
    var preserve = true;
    final canPreserve =
        current.group != existing.group ||
        current.icon != existing.icon ||
        current.text('titleColor') != existing.titleColor;
    return showDialog<_HikerUpdateChoice>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final warning = existing.version > current.version
              ? '\n\n注意：当前版本 ${current.version} 小于已保存版本 '
                    '${existing.version}，更新后无法恢复。'
              : '';
          return AlertDialog(
            constraints: Style.dialogMaxWidthConstraints,
            actionsPadding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            actionsOverflowButtonSpacing: 2,
            title: const Text('温馨提示'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  overwritesOther
                      ? '已存在同名小程序，是否覆盖更新？$warning'
                      : '是否更新原小程序，更新后无法恢复！$warning',
                ),
                if (canPreserve) ...[
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: preserve,
                    title: const Text('保留原小程序分组、图标和字体颜色'),
                    onChanged: (value) {
                      setDialogState(() => preserve = value ?? false);
                    },
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                style: _updateDialogActionStyle,
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                style: _updateDialogActionStyle,
                onPressed: () => Navigator.pop(
                  context,
                  _HikerUpdateChoice(
                    incrementVersion: true,
                    preserveGroupAndIcon: preserve,
                    preserveTitleColor: preserve,
                  ),
                ),
                child: const Text('版本+1更新'),
              ),
              FilledButton(
                style: _updateDialogActionStyle,
                onPressed: () => Navigator.pop(
                  context,
                  _HikerUpdateChoice(
                    incrementVersion: false,
                    preserveGroupAndIcon: preserve,
                    preserveTitleColor: preserve,
                  ),
                ),
                child: const Text('仅更新'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _requestPop() async {
    if (_allowPop) return;
    if (!controller.notSaved.value) {
      _allowPop = true;
      Navigator.pop(context);
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        constraints: Style.dialogMaxWidthConstraints,
        title: const Text('未保存的内容'),
        content: const Text('当前规则还没有保存，确定退出编辑吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    _allowPop = true;
    Navigator.pop(context);
  }

  static String _normalizedUa(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized.contains('pc')) return 'pc';
    if (normalized.contains('mobile') || normalized.contains('android')) {
      return 'mobile';
    }
    return 'auto';
  }
}

class _HikerUpdateChoice {
  const _HikerUpdateChoice({
    required this.incrementVersion,
    required this.preserveGroupAndIcon,
    required this.preserveTitleColor,
  });

  final bool incrementVersion;
  final bool preserveGroupAndIcon;
  final bool preserveTitleColor;
}

class _HikerChoiceTile extends StatelessWidget {
  const _HikerChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fill = colors.surfaceContainerHigh.withValues(
      alpha: Theme.of(context).brightness == Brightness.dark ? 0.82 : 0.55,
    );
    return Material(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.72) : fill,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.onPrimaryContainer : colors.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditSection extends StatelessWidget {
  const _EditSection({
    required this.title,
    required this.icon,
    required this.children,
    required this.expanded,
    required this.onToggle,
    this.summary,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool expanded;
  final VoidCallback onToggle;
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: ValueKey('hiker-rule-section-$title'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: Style.mdRadius,
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: ClipRRect(
        borderRadius: Style.mdRadius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          icon,
                          size: 16,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (!expanded && summary != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  summary!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 22,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ClipRect(
              child: AnimatedAlign(
                alignment: Alignment.topCenter,
                heightFactor: expanded ? 1 : 0,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.outlineVariant.withValues(alpha: 0.4),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < children.length; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            children[i],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
