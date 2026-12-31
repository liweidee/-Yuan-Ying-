import 'dart:async';

import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_context.dart';
import 'package:yuanying/modules/hiker/models/hiker_execution_result.dart';
import 'package:yuanying/modules/hiker/models/hiker_image_spec.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/services/hiker_content_activity_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_rule_store.dart';
import 'package:yuanying/modules/hiker/services/hiker_runtime_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_text_sanitizer.dart';
import 'package:yuanying/modules/hiker/services/hiker_url_codec.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_search_sheet.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_rule_icon.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_runtime_plugin_guide.dart';
import 'package:yuanying/modules/hiker/views/hiker_content_page.dart';
import 'package:yuanying/utils/qjs_platform_helper.dart';

typedef HikerRuleSearchRunner =
    Future<HikerExecutionResult> Function(
      HikerRule rule,
      String keyword,
      int page,
    );

class HikerSearchResultsPage extends StatefulWidget {
  const HikerSearchResultsPage({
    super.key,
    required this.keyword,
    required this.mode,
    required this.rules,
    required this.ruleStore,
    required this.activityStore,
    this.runtimeFactory,
    this.searchRunner,
    this.qjsPluginStateProvider,
  });

  final String keyword;
  final HikerHomeSearchMode mode;
  final List<HikerRule> rules;
  final HikerRuleStore ruleStore;
  final HikerContentActivityStore activityStore;
  final HikerRuntimeService Function()? runtimeFactory;
  final HikerRuleSearchRunner? searchRunner;
  final HikerQjsPluginStateProvider? qjsPluginStateProvider;

  @override
  State<HikerSearchResultsPage> createState() => _HikerSearchResultsPageState();
}

class _RuleSearchEntry {
  _RuleSearchEntry(this.rule);

  final HikerRule rule;
  final List<HikerItem> items = <HikerItem>[];
  final Set<String> fingerprints = <String>{};
  int nextPage = 2;
  bool initialLoading = true;
  bool moreLoading = false;
  bool hasMore = true;
  String? initialError;
  String? moreError;

  bool get failed => initialError != null && items.isEmpty;
}

class _SearchHit {
  const _SearchHit(this.rule, this.item);

  final HikerRule rule;
  final HikerItem item;
}

class _HikerSearchResultsPageState extends State<HikerSearchResultsPage> {
  static final RegExp _placeholderTitle = RegExp(
    r'^(?:暂时?)?(?:没有|没|未)(?:搜索到|搜到|找到|查询到|匹配到|发现)'
    r'|^(?:暂无|没有|无|未找到|未搜到|没找到|没搜到)'
    r'(?:相关|匹配|任何|相符|搜索|查询)*'
    r'(?:内容|结果|影片|资源|数据)'
    r'|^页面数据为空'
    r'|^数据(?:获取|解析)失败'
    r'|^搜索失败'
    r'|^搜索(?:结果)?为空',
  );
  static const Set<String> _nonResultColTypes = <String>{
    'scroll_button',
    'input',
    'flex_button',
    'text_center_1',
    'text_center_2',
    'text_center_3',
    'line',
    'line_1',
    'line_2',
    'line_3',
    'line_blank',
    'blank_block',
    'big_blank_block',
    'big_big_blank_block',
  };

  late final HikerRuntimeService _runtime;
  late final List<_RuleSearchEntry> _entries;
  String _source = 'all';
  int _generation = 0;
  QjsPluginState? _qjsBlockedState;

  @override
  void initState() {
    super.initState();
    _runtime =
        widget.runtimeFactory?.call() ??
        HikerRuntimeService(
          widget.ruleStore,
          activityStore: widget.activityStore,
        );
    _runtime.qjsPluginStateProvider = widget.qjsPluginStateProvider;
    _entries = [for (final rule in widget.rules) _RuleSearchEntry(rule)];
    if (widget.searchRunner == null) {
      final state = _runtime.qjsPluginState;
      if (state != QjsPluginState.ready) {
        _qjsBlockedState = state;
        for (final entry in _entries) {
          entry.initialLoading = false;
        }
        return;
      }
    }
    unawaited(_searchInitial(_entries));
  }

  Future<void> _openQjsPluginCenter() async {
    final state = _qjsBlockedState;
    if (state == null) return;
    await openHikerQjsPluginCenter(state);
    if (!mounted || !_runtime.isQjsPluginReady) return;
    _retryAfterQjsBlocked();
  }

  void _retryAfterQjsBlocked() {
    final state = _runtime.qjsPluginState;
    if (state != QjsPluginState.ready) {
      setState(() => _qjsBlockedState = state);
      return;
    }
    setState(() => _qjsBlockedState = null);
    unawaited(_searchAll());
  }

  Future<void> _searchAll() async {
    for (final entry in _entries) {
      entry
        ..initialLoading = true
        ..initialError = null
        ..moreError = null
        ..hasMore = true
        ..nextPage = 2
        ..items.clear()
        ..fingerprints.clear();
    }
    if (mounted) setState(() {});
    await _searchInitial(_entries);
  }

  Future<void> _retryFailed() async {
    final failed = _entries
        .where((entry) => entry.initialError != null)
        .toList();
    for (final entry in failed) {
      entry
        ..initialLoading = true
        ..initialError = null;
    }
    if (mounted) setState(() {});
    await _searchInitial(failed);
  }

  Future<void> _searchInitial(List<_RuleSearchEntry> targets) async {
    final generation = ++_generation;
    final queue = List<_RuleSearchEntry>.of(targets);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final entry = queue.removeAt(0);
        try {
          final result = await _runOne(entry.rule, 1);
          if (!mounted || generation != _generation) return;
          final items = _filterItems(result.items, result.actionUrl);
          entry
            ..items.addAll(items)
            ..fingerprints.addAll(items.map(_fingerprint))
            ..initialLoading = false
            ..hasMore =
                result.error == null &&
                items.isNotEmpty &&
                _supportsPagination(entry.rule)
            ..initialError = result.error;
        } catch (error) {
          if (!mounted || generation != _generation) return;
          entry
            ..initialLoading = false
            ..hasMore = false
            ..initialError = error.toString();
        }
        if (mounted) setState(() {});
      }
    }

    final concurrency = queue.length < 4 ? queue.length : 4;
    await Future.wait([
      for (var i = 0; i < concurrency; i++) worker(),
    ]);
  }

  Future<HikerExecutionResult> _runOne(HikerRule rule, int page) async {
    final runner = widget.searchRunner;
    if (runner != null) return runner(rule, widget.keyword, page);
    final qjsState = _runtime.qjsPluginState;
    if (qjsState != QjsPluginState.ready) {
      if (mounted) {
        setState(() => _qjsBlockedState = qjsState);
      }
      return HikerExecutionResult(
        error: QjsPlatformHelper.messageForState(qjsState),
      );
    }
    final url = _searchUrlFor(rule, widget.keyword);
    if (page == 1 &&
        rule.preRule.trim().isNotEmpty &&
        !rule.url.contains('#noPre#')) {
      final preResult = await _runtime.execute(
        HikerExecutionContext(
          rule: rule,
          type: HikerExecutionType.preHome,
          url: url,
          keyword: widget.keyword,
          pageNumber: page,
        ),
      );
      if (preResult.error != null) return preResult;
    }
    final result = await _runtime.execute(
      HikerExecutionContext(
        rule: rule,
        type: HikerExecutionType.search,
        url: url,
        keyword: widget.keyword,
        pageNumber: page,
      ),
    );
    if (result.error != null) return result;
    // 部分海阔规则先返回一张“搜索 => 关键词”的入口卡，再把真正的搜索
    // 逻辑封装在 @rule 中。统一搜索页应自动进入该规则，而不是把入口卡
    // 当搜索结果展示。
    final continuation = result.items
        .where(_isContinuationSearchEntry)
        .firstOrNull;
    final hasActualItems = result.items.any(
      (item) => !_isContinuationSearchEntry(item),
    );
    if (continuation == null || hasActualItems) return result;
    final followed = await _followContinuationRule(
      rule,
      continuation.url,
      page,
    );
    if (followed == null) return result;
    return HikerExecutionResult(
      items: followed.items,
      rawResult: followed.rawResult,
      error: followed.error,
      actionUrl: followed.actionUrl ?? result.actionUrl,
      warnings: [...result.warnings, ...followed.warnings],
      resultSet: followed.resultSet,
    );
  }

  /// 匹配 883 `HttpParser.parseSearchUrlForHtml` 的关键词替换。
  ///
  /// UTF-8 搜索地址在运行脚本前保留原始关键词；把 `%E6%...` 提前写进
  /// `MY_URL` 会被规则里的 `encodeURIComponent` 二次编码，导致搜索为空。
  String _searchUrlFor(HikerRule rule, String keyword) {
    final parts = rule.searchUrl.split(';');
    final template = parts.first;
    final charset = parts.length >= 3
        ? parts[2].trim()
        : parts.length == 2 &&
              !const {
                'get',
                'post',
                '*',
              }.contains(parts[1].trim().toLowerCase())
        ? parts[1].trim()
        : 'UTF-8';
    final value = charset.isEmpty || charset.toLowerCase() == 'utf-8'
        ? keyword
        : Uri.encodeQueryComponent(keyword);
    if (template.contains('%%')) return template.replaceAll('%%', value);
    return template.replaceAll('**', value);
  }

  Future<HikerExecutionResult?> _followContinuationRule(
    HikerRule rule,
    String url,
    int page,
  ) async {
    const marker = '@rule=';
    final index = url.indexOf(marker);
    if (index < 0) return null;
    final baseUrl = url.substring(0, index);
    var code = url.substring(index + marker.length);
    if (code.startsWith('.js:')) code = code.substring(1);
    if (code.trim().isEmpty) return null;
    final codeRule = HikerRule(
      raw: <String, dynamic>{
        ...rule.raw,
        'detail_find_rule': code,
      },
    );
    return _runtime.execute(
      HikerExecutionContext(
        rule: codeRule,
        type: HikerExecutionType.detail,
        url: baseUrl,
        input: baseUrl,
        keyword: widget.keyword,
        pageNumber: page,
      ),
    );
  }

  List<HikerItem> _filterItems(
    List<HikerItem> source,
    String? actionUrl,
  ) {
    final result = <HikerItem>[];
    for (final item in source) {
      final title = hikerPlainText(item.title).trim();
      final url = item.url.trim();
      if (title.isEmpty && url.isEmpty && item.pic.trim().isEmpty) continue;
      if (_placeholderTitle.hasMatch(title)) continue;
      if (_nonResultColTypes.contains(item.configuredColType)) continue;
      if (_isContinuationSearchEntry(item)) continue;
      final inertUrl =
          url.isEmpty ||
          url == 'hiker://empty' ||
          url == 'javascript:;' ||
          url == '#';
      if (inertUrl && item.pic.trim().isEmpty) {
        continue;
      }
      result.add(item);
    }
    final action = actionUrl?.trim() ?? '';
    if (action.isNotEmpty && action != 'hiker://empty') {
      result.add(
        HikerItem(
          raw: <String, dynamic>{
            'title': '在所属小程序中继续打开搜索结果',
            'url': action,
            'col_type': 'text_1',
          },
        ),
      );
    }
    return result;
  }

  bool _supportsPagination(HikerRule rule) {
    if (HikerUrlCodec.hasMeaningfulPaginationMarker(rule.searchUrl)) {
      return true;
    }
    return RegExp(r'\bMY_PAGE\b').hasMatch(rule.searchFind);
  }

  bool _isContinuationSearchEntry(HikerItem item) {
    final url = item.url.trim();
    if (!url.contains('@rule=')) return false;
    final plainTitle = hikerPlainText(item.title).trim();
    return plainTitle.startsWith('搜索 =>') ||
        plainTitle.startsWith('搜索：') ||
        plainTitle.contains('点击搜索') ||
        item.desc.contains('高级搜索');
  }

  String _fingerprint(HikerItem item) {
    final url = item.url.trim();
    if (url.isNotEmpty && url != 'hiker://empty') return 'u:$url';
    return 't:${hikerPlainText(item.title).trim().toLowerCase()}';
  }

  List<_RuleSearchEntry> get _activeEntries {
    if (_source == 'all') return _entries;
    return _entries.where((entry) => entry.rule.title == _source).toList();
  }

  List<_SearchHit> get _visibleHits {
    final entries = _activeEntries;
    final hits = <_SearchHit>[];
    final seen = <String>{};
    for (final entry in entries) {
      for (final item in entry.items) {
        final fingerprint = _fingerprint(item);
        if (_source == 'all' && !seen.add(fingerprint)) continue;
        hits.add(_SearchHit(entry.rule, item));
      }
    }
    return hits;
  }

  Future<void> _loadMore() async {
    final candidates = _activeEntries
        .where(
          (entry) =>
              entry.hasMore &&
              !entry.initialLoading &&
              !entry.moreLoading &&
              entry.moreError == null,
        )
        .toList();
    if (candidates.isEmpty) return;
    final generation = _generation;
    for (final entry in candidates) {
      entry.moreLoading = true;
    }
    if (mounted) setState(() {});
    await Future.wait(
      candidates.map((entry) async {
        try {
          final page = entry.nextPage;
          final result = await _runOne(entry.rule, page);
          if (!mounted || generation != _generation) return;
          if (result.error != null) {
            entry
              ..moreLoading = false
              ..moreError = result.error;
            return;
          }
          final incoming = _filterItems(result.items, result.actionUrl);
          final additions = <HikerItem>[];
          for (final item in incoming) {
            if (entry.fingerprints.add(_fingerprint(item))) additions.add(item);
          }
          entry
            ..moreLoading = false
            ..moreError = null
            ..items.addAll(additions)
            ..nextPage = page + 1
            ..hasMore = additions.isNotEmpty;
        } catch (error) {
          if (!mounted || generation != _generation) return;
          entry
            ..moreLoading = false
            ..moreError = error.toString();
        }
      }),
    );
    if (mounted) setState(() {});
  }

  Future<void> _retryMore(_RuleSearchEntry entry) async {
    entry.moreError = null;
    setState(() {});
    // Temporarily scope the pagination request to this source.
    final previous = _source;
    _source = entry.rule.title;
    await _loadMore();
    _source = previous;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final qjsBlocked = _qjsBlockedState;
    if (qjsBlocked != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.keyword,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: '重试',
              onPressed: _retryAfterQjsBlocked,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: HikerQjsPluginBlockedView(
          state: qjsBlocked,
          onOpenPluginCenter: () => unawaited(_openQjsPluginCenter()),
          onRetry: _retryAfterQjsBlocked,
        ),
      );
    }
    final hits = _visibleHits;
    final scopedEntries = _activeEntries;
    final loadingAll =
        hits.isEmpty && scopedEntries.any((entry) => entry.initialLoading);
    final fatalError =
        !loadingAll &&
        hits.isEmpty &&
        scopedEntries.isNotEmpty &&
        scopedEntries.every((entry) => entry.failed);
    final failedCount = scopedEntries
        .where((entry) => entry.initialError != null)
        .length;
    final totalCount = _visibleHits.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.keyword,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '重新搜索',
            onPressed: _searchAll,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              children: [
                _sourceChip(
                  'all',
                  '全部',
                  totalCount,
                  selected: _source == 'all',
                ),
                for (final entry in _entries)
                  _sourceChip(
                    entry.rule.title,
                    entry.rule.displayTitle,
                    entry.items.length,
                    selected: _source == entry.rule.title,
                    failed: entry.failed,
                  ),
              ],
            ),
          ),
          if (_source == 'all' && failedCount > 0 && hits.isNotEmpty)
            MaterialBanner(
              content: Text('$failedCount 个来源搜索失败，已自动忽略'),
              leading: Icon(Icons.info_outline, color: colors.error),
              actions: [
                TextButton(
                  onPressed: _retryFailed,
                  child: const Text('重试失败来源'),
                ),
              ],
            ),
          Expanded(
            child: loadingAll
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : fatalError
                ? _messageState(
                    icon: Icons.error_outline,
                    title: '搜索失败',
                    message: _entries
                        .map((entry) => entry.initialError)
                        .whereType<String>()
                        .first,
                    action: TextButton.icon(
                      onPressed: _retryFailed,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试'),
                    ),
                  )
                : hits.isEmpty
                ? _messageState(
                    icon: Icons.search_off,
                    title: '没有找到相关结果',
                    message: failedCount > 0
                        ? '$failedCount 个来源搜索失败，其余来源没有结果'
                        : '可以返回修改关键词，或增加搜索来源后重试',
                    action: failedCount > 0
                        ? TextButton.icon(
                            onPressed: _retryFailed,
                            icon: const Icon(Icons.refresh),
                            label: const Text('重试失败来源'),
                          )
                        : null,
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.extentAfter < 300) {
                        unawaited(_loadMore());
                      }
                      return false;
                    },
                    child: RefreshIndicator(
                      onRefresh: _searchAll,
                      child: ListView.separated(
                        key: const PageStorageKey('hiker-search-results'),
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          12,
                          6,
                          12,
                          MainBottomBarInsets.standaloneContentPadding(context),
                        ),
                        itemCount: hits.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (index < hits.length) {
                            return _buildResultCard(hits[index]);
                          }
                          return _buildPaginationFooter();
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sourceChip(
    String key,
    String label,
    int count, {
    required bool selected,
    bool failed = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        onSelected: (_) => setState(() => _source = key),
        label: Text(failed ? '$label · 失败' : '$label · $count'),
        avatar: failed
            ? Icon(Icons.error_outline, size: 16, color: colors.error)
            : null,
      ),
    );
  }

  Widget _messageState({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: colors.outline),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            if (action != null) ...[const SizedBox(height: 10), action],
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(_SearchHit hit) {
    final colors = Theme.of(context).colorScheme;
    final item = hit.item;
    final title = hikerPlainText(item.title);
    final desc = hikerPlainText(item.desc, preserveLines: true);
    final spec = HikerImageSpec.parse(
      item.pic,
      fallbackReferer: hit.rule.url,
    );
    final image = spec.url.startsWith('//') ? 'https:${spec.url}' : spec.url;
    final remote = image.startsWith('http://') || image.startsWith('https://');
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: Style.mdRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openUrl(hit.rule, item.url, title: title),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: Style.mdRadius,
                child: SizedBox(
                  width: 90,
                  height: 120,
                  child: remote
                      ? HikerNetworkImage(
                          url: image,
                          headers: spec.headers,
                          fit: BoxFit.cover,
                          loadingBuilder: (_) => _imagePlaceholder(colors),
                          errorBuilder: (_) => _imagePlaceholder(colors),
                        )
                      : _imagePlaceholder(colors),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? '未命名结果' : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          HikerRuleIcon(icon: hit.rule.icon, size: 18),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              hit.rule.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          desc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imagePlaceholder(ColorScheme colors) {
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          size: 30,
          color: colors.outline,
        ),
      ),
    );
  }

  Widget _buildPaginationFooter() {
    final entries = _activeEntries;
    final loading = entries.any((entry) => entry.moreLoading);
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final failed = entries.where((entry) => entry.moreError != null).toList();
    if (failed.isNotEmpty) {
      return Center(
        child: TextButton.icon(
          onPressed: () => _retryMore(failed.first),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('加载更多失败，点击重试'),
        ),
      );
    }
    final canMore = entries.any(
      (entry) => entry.hasMore && !entry.initialLoading && !entry.failed,
    );
    if (canMore) {
      return Center(
        child: TextButton.icon(
          onPressed: _loadMore,
          icon: const Icon(Icons.expand_more, size: 18),
          label: const Text('加载更多'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Text(
          '没有更多结果',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Future<void> _openUrl(
    HikerRule rule,
    String url, {
    String title = '',
  }) {
    if (url.trim().isEmpty || url.trim() == 'hiker://empty') {
      return Future<void>.value();
    }
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HikerContentPage(
          rule: rule,
          runtime: _runtime,
          initialUrl: url,
          initialTitle: title,
        ),
      ),
    );
  }
}
