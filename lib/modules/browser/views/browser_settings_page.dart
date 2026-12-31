import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/browser/controllers/browser_controller.dart';
import 'package:yuanying/modules/browser/models/browser_limits.dart';
import 'package:yuanying/modules/browser/models/search_engines.dart';
import 'package:yuanying/modules/browser/services/browser_prefs.dart';
import 'package:yuanying/modules/browser/widgets/browser_clearable_text_field.dart';
import 'package:yuanying/modules/browser/widgets/browser_sheet.dart';
import 'package:yuanying/modules/browser/widgets/clear_data_dialog.dart';
import 'package:yuanying/modules/browser/widgets/engine_picker_sheet.dart';

class BrowserSettingsPage extends StatefulWidget {
  const BrowserSettingsPage({super.key});

  @override
  State<BrowserSettingsPage> createState() => _BrowserSettingsPageState();
}

class _BrowserSettingsPageState extends State<BrowserSettingsPage> {
  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('浏览器设置')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          Style.safeSpace,
          Style.safeSpace,
          Style.safeSpace,
          MainBottomBarInsets.standaloneContentPadding(context),
        ),
        children: [
          _sectionTitle(theme, '搜索'),
          _card(
            children: [
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('搜索引擎'),
                subtitle: Text(
                  '地址栏输入关键词时使用：${BrowserPrefs.engine.name}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _pickEngine,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle(theme, '页面显示'),
          _card(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.desktop_windows_outlined),
                title: const Text('桌面版网站（默认）'),
                subtitle: const Text('站点级设置优先，可在浏览器菜单中单独切换本站'),
                value: BrowserPrefs.globalDesktop,
                onChanged: (value) {
                  final controller = Get.isRegistered<BrowserController>()
                      ? Get.find<BrowserController>()
                      : null;
                  if (controller != null) {
                    controller.setGlobalDesktop(value);
                  } else {
                    BrowserPrefs.globalDesktop = value;
                  }
                  _refresh();
                },
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.download_outlined),
                title: const Text('下载前询问'),
                subtitle: const Text('关闭后直接交给系统下载'),
                value: BrowserPrefs.downloadAsk,
                onChanged: (value) {
                  BrowserPrefs.downloadAsk = value;
                  _refresh();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle(theme, '起始页'),
          _card(
            children: [
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('起始页海报'),
                subtitle: Text(
                  BrowserPrefs.posterOnline ? '必应每日壁纸（在线，每天一换）' : '内置壁纸（随机）',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _pickPosterMode,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.height),
                title: const Text('起始页海报高度'),
                subtitle: Text(
                  '当前为浏览器可视区的 ${BrowserPrefs.posterHeightPercent}%',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _editPosterHeight,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('起始页地址'),
                subtitle: Text(
                  BrowserPrefs.startUrl.isEmpty
                      ? '未设置（显示浏览器起始页）'
                      : BrowserPrefs.startUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _editStartUrl,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle(theme, '隐私与数据'),
          _card(
            children: [
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('清除浏览数据'),
                subtitle: const Text('浏览记录、Cookie 与站点数据、缓存'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _clearData,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '浏览器与 Web 源互不影响。Web 源继续在底部“Web”入口中管理。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Future<void> _pickEngine() async {
    final current = BrowserPrefs.engine;
    final picked = await showAppSheetBox<SearchEngine>(
      context,
      builder: (_) => EnginePickerSheet(current: current),
    );
    if (picked == null || !mounted) return;

    SearchEngine selected = picked;
    if (picked.key == SearchEngines.customKey) {
      final template = await showCustomEngineDialog(
        context,
        BrowserPrefs.engineTemplate,
      );
      if (template == null || !mounted) return;
      selected = SearchEngine(
        key: SearchEngines.customKey,
        name: '自定义',
        template: template,
      );
    }

    final controller = Get.isRegistered<BrowserController>()
        ? Get.find<BrowserController>()
        : null;
    if (controller != null) {
      controller.selectEngine(selected);
    } else {
      BrowserPrefs.setEngine(selected);
    }
    _refresh();
  }

  Future<void> _pickPosterMode() async {
    final picked = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('起始页海报'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('内置壁纸（随机）'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('必应每日壁纸（在线，每天一换）'),
          ),
        ],
      ),
    );
    if (picked == null) return;
    BrowserPrefs.posterOnline = picked;
    if (Get.isRegistered<BrowserController>()) {
      Get.find<BrowserController>().notifyPosterModeChanged();
    }
    _refresh();
  }

  Future<void> _editStartUrl() async {
    final text = TextEditingController(text: BrowserPrefs.startUrl);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('浏览器起始页'),
        content: ClearableTextField(
          controller: text,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'https://example.com（留空显示起始页）',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(text.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value == null) return;
    BrowserPrefs.setStartUrl(value);
    _refresh();
  }

  Future<void> _editPosterHeight() async {
    var draft = BrowserPrefs.posterHeightPercent;
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('起始页海报高度'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$draft%',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Slider(
                value: draft.toDouble(),
                min: BrowserLimits.posterHeightPercentMin.toDouble(),
                max: BrowserLimits.posterHeightPercentMax.toDouble(),
                divisions:
                    BrowserLimits.posterHeightPercentMax -
                    BrowserLimits.posterHeightPercentMin,
                label: '$draft%',
                onChanged: (next) {
                  setDialogState(() => draft = next.round());
                },
              ),
              Text(
                '高度越低，最近访问和书签区域显示得越多。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(draft),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (value == null) return;
    BrowserPrefs.posterHeightPercent = value;
    if (Get.isRegistered<BrowserController>()) {
      Get.find<BrowserController>().notifyStartPageLayoutChanged();
    }
    _refresh();
  }

  Future<void> _clearData() async {
    final controller = Get.isRegistered<BrowserController>()
        ? Get.find<BrowserController>()
        : Get.put(BrowserController(), permanent: true);
    final targets = await showClearDataDialog(context);
    if (targets == null || targets.isEmpty) return;
    await controller.clearData(targets);
    if (mounted) {
      SmartDialog.showToast('已清除所选浏览数据');
      _refresh();
    }
  }
}
