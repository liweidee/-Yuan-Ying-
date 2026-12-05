import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/debug_log/widgets/debug_log_entry_card.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/utils/storage_utils.dart';

class DebugLogPage extends StatefulWidget {
  const DebugLogPage({super.key});

  @override
  State<DebugLogPage> createState() => _DebugLogPageState();
}

class _DebugLogPageState extends State<DebugLogPage> {
  final ScrollController _scrollController = ScrollController();
  final RxList<DebugLogEntry> _entries = <DebugLogEntry>[].obs;
  final RxList<DebugLogEntry> _filteredEntries = <DebugLogEntry>[].obs;
  final RxBool _loading = false.obs;
  final RxInt _page = 0.obs;
  final RxBool _hasMore = true.obs;
  final RxString _selectedSource = '全部'.obs;
  final RxList<String> _sources = <String>[].obs;
  final Set<String> _expanded = <String>{};
  late final Worker _entriesWorker;

  @override
  void initState() {
    super.initState();
    _loadMore();
    _scrollController.addListener(_onScroll);
    _entriesWorker = ever(_entries, (_) => _updateSources());
  }

  @override
  void dispose() {
    _entriesWorker.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (!_loading.value && _hasMore.value) _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading.value) return;
    _loading.value = true;
    try {
      final entries = await DebugLogService.instance.readLogs(
        page: _page.value,
        pageSize: 30,
      );
      if (entries.isEmpty) {
        _hasMore.value = false;
      } else {
        _entries.addAll(entries);
        _page.value++;
      }
    } catch (error) {
      SmartDialog.showToast('加载失败: $error');
    } finally {
      _loading.value = false;
    }
  }

  Future<void> _refresh() async {
    _entries.clear();
    _page.value = 0;
    _hasMore.value = true;
    await _loadMore();
    _updateSources();
  }

  void _updateSources() {
    final sources = _entries.map((entry) => entry.source).toSet().toList()
      ..sort();
    _sources.value = ['全部', ...sources];
    if (!_sources.contains(_selectedSource.value)) {
      _selectedSource.value = '全部';
    }
    _applyFilter();
  }

  void _applyFilter() {
    if (_selectedSource.value == '全部') {
      _filteredEntries.value = List<DebugLogEntry>.of(_entries);
    } else {
      _filteredEntries.value = _entries
          .where((entry) => entry.source == _selectedSource.value)
          .toList(growable: false);
    }
  }

  String _entryKey(DebugLogEntry entry) => entry.uniqueKey;

  Future<void> _exportLogs() async {
    try {
      SmartDialog.showLoading(msg: '导出中...');
      final content = await DebugLogService.instance.exportLogs();
      final date = DateTime.now().toIso8601String().substring(0, 10);
      await StorageUtils.saveBytes2File(
        name: 'debug_logs_$date.json',
        bytes: utf8.encode(content),
      );
      SmartDialog.dismiss();
    } catch (error) {
      SmartDialog.dismiss();
      SmartDialog.showToast('导出失败: $error');
    }
  }

  Future<void> _clearLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        title: const Text('确认清除'),
        content: const Text('确定要清除所有调试日志吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await DebugLogService.instance.clearLogs();
    await _refresh();
    if (mounted) SmartDialog.showToast('已清除');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('接口日志'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: Obx(() {
            if (_sources.isEmpty) return const SizedBox.shrink();
            return SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                children: [
                  for (final source in _sources)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(source),
                        selected: _selectedSource.value == source,
                        showCheckmark: false,
                        onSelected: (_) {
                          _selectedSource.value = source;
                          _applyFilter();
                        },
                      ),
                    ),
                ],
              ),
            );
          }),
        ),
        actions: [
          IconButton(
            onPressed: _exportLogs,
            tooltip: '导出日志',
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            onPressed: _clearLogs,
            tooltip: '清除全部',
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            onPressed: _refresh,
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Obx(() {
        final entries = _filteredEntries;
        if (entries.isEmpty && !_loading.value) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.inbox, size: 64, color: scheme.outline),
                const SizedBox(height: 14),
                Text(
                  '暂无接口日志',
                  style: TextStyle(color: scheme.outline),
                ),
                const SizedBox(height: 6),
                Text(
                  DebugLogService.instance.enabled.value
                      ? '发起网络请求后此处会实时记录'
                      : '请先在关于页面开启调试日志',
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: entries.length + (_loading.value ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= entries.length) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final entry = entries[index];
              final key = _entryKey(entry);
              return DebugLogEntryCard(
                entry: entry,
                expanded: _expanded.contains(key),
                onToggle: () {
                  setState(() {
                    if (!_expanded.remove(key)) _expanded.add(key);
                  });
                },
              );
            },
          ),
        );
      }),
    );
  }
}
