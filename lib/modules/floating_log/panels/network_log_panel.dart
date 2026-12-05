import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/debug_log/widgets/debug_log_entry_card.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/modules/floating_log/widgets/floating_log_auto_follow_list.dart';
import 'package:yuanying/services/debug_log_service.dart';

class NetworkLogPanel extends StatefulWidget {
  const NetworkLogPanel({
    super.key,
    required this.controller,
    required this.revision,
  });

  final FloatingLogWindowController controller;
  final ValueListenable<int> revision;

  @override
  State<NetworkLogPanel> createState() => _NetworkLogPanelState();
}

class _NetworkLogPanelState extends State<NetworkLogPanel> {
  final List<DebugLogEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.revision.addListener(_onRevision);
    _load();
  }

  @override
  void didUpdateWidget(covariant NetworkLogPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) {
      oldWidget.revision.removeListener(_onRevision);
      widget.revision.addListener(_onRevision);
      _onRevision();
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(_onRevision);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final history = await DebugLogService.instance.readLogs(
        page: 0,
        pageSize: DebugLogService.recentCapacity,
      );
      _merge(history.map((entry) => entry.forRecentPreview()));
      _merge(DebugLogService.instance.recentEntries);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onRevision() {
    if (!mounted) return;
    if (DebugLogService.instance.recentEntries.isEmpty &&
        DebugLogService.instance.logCount.value == 0) {
      _entries.clear();
      if (widget.controller.networkSource != null) {
        widget.controller.setNetworkSource(null);
      }
      setState(() {});
      return;
    }
    _merge(DebugLogService.instance.recentEntries);
    setState(() {});
  }

  void _merge(Iterable<DebugLogEntry> entries) {
    final byKey = <String, DebugLogEntry>{
      for (final entry in _entries) _key(entry): entry,
    };
    for (final entry in entries) {
      byKey[_key(entry)] = entry;
    }
    final merged = byKey.values.toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    _entries
      ..clear()
      ..addAll(merged.take(DebugLogService.recentCapacity));
  }

  String _key(DebugLogEntry entry) => entry.uniqueKey;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Obx(() {
      final networkEnabled = DebugLogService.instance.enabled.value;
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final filtered = controller.filterNetwork(_entries);
          final sources = _entries.map((entry) => entry.source).toSet().toList()
            ..sort();
          final scheme = Theme.of(context).colorScheme;
          return Column(
            children: [
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  children: [
                    _sourceChip(
                      context,
                      label: '全部',
                      value: null,
                      sources: sources,
                    ),
                    for (final source in sources)
                      _sourceChip(
                        context,
                        label: source,
                        value: source,
                        sources: sources,
                      ),
                  ],
                ),
              ),
              if (!networkEnabled)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  color: scheme.tertiaryContainer.withValues(alpha: 0.5),
                  child: const Text(
                    '接口记录已暂停，历史记录仍可查看',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : FloatingLogAutoFollowList(
                        itemCount: filtered.length,
                        following: controller.following,
                        onFollowingChanged: controller.setFollowing,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        empty: const Center(
                          child: Text(
                            '暂无接口日志',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        itemBuilder: (context, index) {
                          final entry = filtered[index];
                          final key = _key(entry);
                          return DebugLogEntryCard(
                            entry: entry,
                            compact: true,
                            expanded: controller.expandedNetworkRows.contains(
                              key,
                            ),
                            onToggle: () =>
                                controller.toggleNetworkExpanded(key),
                            onCopy: () {
                              unawaited(
                                Clipboard.setData(
                                  ClipboardData(text: _copyText(entry)),
                                ),
                              );
                              controller.showStatus('接口日志已复制');
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      );
    });
  }

  Widget _sourceChip(
    BuildContext context, {
    required String label,
    required String? value,
    required List<String> sources,
  }) {
    final selected = widget.controller.networkSource == value;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onTap: () => widget.controller.setNetworkSource(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  String _copyText(DebugLogEntry entry) {
    final content = <String, dynamic>{
      'method': entry.method,
      'url': entry.url,
      'requestId': entry.requestId,
      'statusCode': entry.statusCode,
      'durationMs': entry.durationMs,
      'source': entry.source,
      'timestamp': entry.timestamp.toIso8601String(),
      'headers': entry.safeHeaders,
      'responseHeaders': entry.safeResponseHeaders,
      'requestBody': entry.requestBody,
      'responseBody': entry.responseBody,
      'error': entry.error,
    };
    return const JsonEncoder.withIndent('  ').convert(content);
  }
}
