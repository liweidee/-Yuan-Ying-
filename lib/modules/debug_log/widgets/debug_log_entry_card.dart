import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:json5/json5.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/utils/utils.dart';

/// 结构化接口日志卡片。
///
/// 独立接口页和悬浮接口 Tab 共用本组件，避免维护两套 JSON 格式化、请求
/// 详情和复制逻辑。
class DebugLogEntryCard extends StatelessWidget {
  const DebugLogEntryCard({
    super.key,
    required this.entry,
    required this.expanded,
    required this.onToggle,
    this.onCopy,
    this.compact = false,
    this.bodyMaxHeight = 250,
  });

  final DebugLogEntry entry;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onCopy;
  final bool compact;
  final double bodyMaxHeight;

  Color _statusColor(ColorScheme scheme) {
    final status = entry.statusCode;
    if (status == null) {
      return entry.error == null ? scheme.outline : scheme.error;
    }
    if (status >= 200 && status < 300) return scheme.primary;
    if (status >= 300 && status < 400) return scheme.tertiary;
    return scheme.error;
  }

  Color _sourceColor(ColorScheme scheme) {
    return switch (entry.source) {
      't4' || 'drpy2' || 'drpy3' => scheme.primary,
      'catvod' => scheme.tertiary,
      _ => scheme.secondary,
    };
  }

  static String _cleanJsonString(String raw) {
    var cleaned = raw.trim().replaceAll(RegExp(r'^[\uFEFF]+'), '');
    if (cleaned.isEmpty) return cleaned;
    const prefixes = [
      ")]}'\n",
      ')]},\n',
      ')]}\n',
      'while(1);',
      'for(;;);',
    ];
    for (final prefix in prefixes) {
      if (cleaned.startsWith(prefix)) {
        cleaned = cleaned.substring(prefix.length).trim();
        break;
      }
    }
    return cleaned;
  }

  static bool _isJson(String raw) {
    final cleaned = _cleanJsonString(raw);
    if (cleaned.isEmpty) return false;
    final first = cleaned[0];
    if (first != '{' && first != '[') return false;
    try {
      final decoded = JSON5.parse(cleaned);
      return decoded is Map || decoded is List;
    } catch (_) {
      return false;
    }
  }

  static String _formatJson(String raw) {
    final cleaned = _cleanJsonString(raw);
    if (cleaned.isEmpty) return raw;
    try {
      final decoded = JSON5.parse(cleaned);
      if (decoded is Map || decoded is List) {
        return const JsonEncoder.withIndent('  ').convert(decoded);
      }
    } catch (_) {}
    return raw;
  }

  static String _clipForUi(String text) {
    const max = 6000;
    if (text.length <= max) return text;
    return '${text.substring(0, max)}'
        '\n…[界面截断 ${text.length - max} 字符，复制/导出可见全文]';
  }

  static String _queryString(String url) {
    try {
      return Uri.parse(url).query;
    } catch (_) {
      return '';
    }
  }

  static void copyEntry(DebugLogEntry entry) {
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
    Utils.copyText(const JsonEncoder.withIndent('  ').convert(content));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = _statusColor(scheme);
    return Card(
      key: ValueKey('network.log.${entry.uniqueKey}'),
      margin: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 8,
        vertical: compact ? 3 : 6,
      ),
      elevation: compact ? 0 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 8 : 12),
        side: compact
            ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))
            : BorderSide.none,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(compact ? 8 : 12),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 16,
                compact ? 8 : 12,
                compact ? 6 : 12,
                compact ? 4 : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _badge(
                            context,
                            text: entry.method,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          if (entry.statusCode != null)
                            _badge(
                              context,
                              text: '${entry.statusCode}',
                              color: statusColor,
                            )
                          else
                            _badge(
                              context,
                              text: entry.error == null ? 'PENDING' : 'ERROR',
                              color: statusColor,
                            ),
                          const SizedBox(width: 6),
                          _badge(
                            context,
                            text: entry.source.length > 10
                                ? '${entry.source.substring(0, 10)}…'
                                : entry.source,
                            color: _sourceColor(scheme),
                          ),
                          if (entry.durationMs != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${entry.durationMs}ms',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.outline,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onCopy ?? () => copyEntry(entry),
                    tooltip: '复制此条',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    icon: Icon(
                      Icons.copy,
                      size: 16,
                      color: scheme.outline,
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 18,
                    color: scheme.outline,
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 16,
                0,
                compact ? 10 : 16,
                compact ? 6 : 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.url,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 11 : 13,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 3),
                    Text(
                      entry.timestamp.toLocal().toIso8601String().substring(
                        0,
                        19,
                      ),
                      style: TextStyle(fontSize: 11, color: scheme.outline),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 16,
                10,
                compact ? 10 : 16,
                12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (entry.safeHeaders != null &&
                      entry.safeHeaders!.isNotEmpty)
                    _info(
                      context,
                      '请求头',
                      _formatMap(entry.safeHeaders!),
                    ),
                  if (entry.safeResponseHeaders != null &&
                      entry.safeResponseHeaders!.isNotEmpty)
                    _info(
                      context,
                      '响应头',
                      _formatMap(entry.safeResponseHeaders!),
                    ),
                  if (_queryString(entry.url).isNotEmpty)
                    _info(context, '请求参数', _queryString(entry.url)),
                  if (entry.requestBody != null &&
                      entry.requestBody!.isNotEmpty)
                    _info(
                      context,
                      '请求体',
                      _isJson(entry.requestBody!)
                          ? _formatJson(entry.requestBody!)
                          : entry.requestBody!,
                      isJson: _isJson(entry.requestBody!),
                    ),
                  if (entry.responseBody != null &&
                      entry.responseBody!.isNotEmpty)
                    _info(
                      context,
                      '响应体',
                      _isJson(entry.responseBody!)
                          ? _formatJson(entry.responseBody!)
                          : entry.responseBody!,
                      isJson: _isJson(entry.responseBody!),
                    ),
                  if (entry.error != null && entry.error!.isNotEmpty)
                    _info(context, '错误', entry.error!),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _badge(
    BuildContext context, {
    required String text,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _info(
    BuildContext context,
    String label,
    String content, {
    bool isJson = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isJson) ...[
                const SizedBox(width: 6),
                Text(
                  'JSON',
                  style: TextStyle(
                    fontSize: 9,
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            constraints: BoxConstraints(maxHeight: bodyMaxHeight),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(6),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                _clipForUi(content),
                style: TextStyle(
                  fontSize: 11,
                  height: 1.45,
                  fontFamily: isJson ? 'monospace' : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatMap(Map<String, String> map) =>
      map.entries.map((entry) => '${entry.key}: ${entry.value}').join('\n');
}
