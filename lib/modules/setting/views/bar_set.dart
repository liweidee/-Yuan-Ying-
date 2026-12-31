import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/models/common/enum_with_label.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/core/constants/storage_keys.dart';

class BarSetPage extends StatefulWidget {
  const BarSetPage({super.key});

  @override
  State<BarSetPage> createState() => _BarSetPageState();
}

class _BarSetPageState extends State<BarSetPage> {
  late final String key;
  late final String title;
  late final List<({EnumWithLabel item, bool enabled})> list;
  late final List defaultBars; // 编辑页打开时的全部枚举快照
  late int _maxSlots;

  @override
  void initState() {
    super.initState();
    final Map<String, dynamic> args = Get.arguments;
    key = args['key'];
    title = args['title'];
    _maxSlots = SettingPref.mobileNavMaxSlots;
    final List? cache = StorageManager.getSetting<List>(key);
    defaultBars = args['defaultBars'] as List;
    list = defaultBars
        .map(
          (e) => (
            item: e as EnumWithLabel,
            enabled: cache?.contains((e as Enum).index) ?? true,
          ),
        )
        .toList();
    if (cache != null && cache.isNotEmpty) {
      final cacheIndex = {for (final (k, v) in cache.indexed) v: k};
      list.sort((a, b) {
        final indexA = cacheIndex[(a.item as Enum).index] ?? cacheIndex.length;
        final indexB = cacheIndex[(b.item as Enum).index] ?? cacheIndex.length;
        return indexA.compareTo(indexB);
      });
    }
    for (var i = 0; i < list.length; i++) {
      if (_isSetting(list[i])) {
        list[i] = (item: list[i].item, enabled: true);
      }
    }
  }

  bool _isSetting(({EnumWithLabel item, bool enabled}) entry) {
    return entry.item is NavigationBarType &&
        entry.item == NavigationBarType.setting;
  }

  void saveEdit() {
    final List<int> sorted = list
        .where((e) => e.enabled)
        .map((e) => (e.item as Enum).index)
        .toList();
    final settingIndex = (NavigationBarType.setting as Enum).index;
    if (!sorted.contains(settingIndex)) {
      sorted.add(settingIndex);
    }
    StorageManager.setSetting(key, sorted);

    // 编辑导航栏时，记录"本次保存时全部可见枚举值"快照
    if (key == SettingBoxKey.navBarSort) {
      final List<int> seen = defaultBars.map((e) => (e as Enum).index).toList();
      StorageManager.setSetting(SettingBoxKey.navBarSeenValues, seen);
      SettingPref.mobileNavMaxSlots = _maxSlots;
    }

    // 通知 MainController 刷新导航栏
    if (Get.isRegistered<MainController>()) {
      final c = Get.find<MainController>();
      c.setNavBarConfig(preserveSelection: true);
      c.navStyleVersion.value++; // 强制 UI 重绘
    }
    SmartDialog.showToast('保存成功');
  }

  void onReset() {
    Get.back();
    StorageManager.deleteSetting(key);
    // 重置导航栏时同步清空快照
    if (key == SettingBoxKey.navBarSort) {
      StorageManager.deleteSetting(SettingBoxKey.navBarSeenValues);
      StorageManager.deleteSetting(SettingBoxKey.mobileNavMaxSlots);
    }
    // 通知 MainController 刷新导航栏
    if (Get.isRegistered<MainController>()) {
      final c = Get.find<MainController>();
      c.setNavBarConfig(preserveSelection: true);
      c.navStyleVersion.value++; // 强制 UI 重绘
    }
    SmartDialog.showToast('重置成功');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text('$title编辑'),
        actions: [
          TextButton(onPressed: onReset, child: const Text('重置')),
          TextButton(onPressed: saveEdit, child: const Text('保存')),
          const SizedBox(width: 12),
        ],
      ),
      body: ReorderableListView(
        onReorderItem: (oldIndex, newIndex) {
          if (oldIndex < 0 || oldIndex >= list.length) return;
          final item = list.removeAt(oldIndex);
          list.insert(newIndex.clamp(0, list.length), item);
          setState(() {});
        },
        padding: EdgeInsets.only(
          top: 8,
          bottom: MainBottomBarInsets.standaloneContentPadding(context),
        ),
        header: key == SettingBoxKey.navBarSort
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('移动端最多显示'),
                    const SizedBox(height: 8),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 5, label: Text('5')),
                        ButtonSegment(value: 6, label: Text('6')),
                        ButtonSegment(value: 7, label: Text('7')),
                        ButtonSegment(value: 8, label: Text('8')),
                      ],
                      selected: {_maxSlots},
                      onSelectionChanged: (values) {
                        setState(() {
                          _maxSlots = values.first;
                        });
                      },
                    ),
                  ],
                ),
              )
            : null,
        footer: Padding(
          padding: const EdgeInsets.only(right: 34, top: 10),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              '*长按拖动排序；设置不可隐藏',
              style: TextStyle(color: colorScheme.outline, fontSize: 12),
            ),
          ),
        ),
        children: list
            .map(
              (e) => CheckboxListTile(
                key: ValueKey(e.item.hashCode),
                value: e.enabled,
                onChanged: _isSetting(e)
                    ? null
                    : (bool? value) {
                        final index = list.indexOf(e);
                        list[index] = (item: e.item, enabled: value ?? true);
                        setState(() {});
                      },
                title: Text(e.item.label),
                subtitle: _isSetting(e) ? const Text('不可隐藏，可拖动排序') : null,
                secondary: const Icon(Icons.drag_indicator_rounded),
              ),
            )
            .toList(),
      ),
    );
  }
}
