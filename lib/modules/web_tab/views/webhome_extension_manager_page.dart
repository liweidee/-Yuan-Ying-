import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/resizable_sheet_drag_handle.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/manual_source/controllers/manual_source_controller.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/modules/web_tab/models/webhome_runtime_entry.dart';
import 'package:yuanying/modules/web_tab/services/webhome_debug_log_filter.dart';
import 'package:yuanying/modules/web_tab/services/webhome_runtime_service.dart';
import 'package:yuanying/modules/web_tab/widgets/web_tab_draggable_sheet.dart';
import 'package:yuanying/services/webhome/webhome_store.dart';

class WebHomeExtensionManagerPage extends StatefulWidget {
  const WebHomeExtensionManagerPage({super.key});

  @override
  State<WebHomeExtensionManagerPage> createState() =>
      _WebHomeExtensionManagerPageState();
}

class _WebHomeExtensionManagerPageState
    extends State<WebHomeExtensionManagerPage> {
  late final ManualSourceController _manual;
  List<Map<String, dynamic>> _sources = const [];
  bool _enabled = true;
  bool _mediaSnifferEnabled = true;
  bool _cloudDetectorEnabled = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _manual = _findManualController();
    _load();
  }

  ManualSourceController _findManualController() {
    try {
      return Get.find<ManualSourceController>();
    } catch (_) {
      return Get.put(ManualSourceController());
    }
  }

  Future<void> _load() async {
    try {
      await WebHomeStore.ensureOpen();
      if (!mounted) return;
      setState(() {
        _sources = WebHomeStore.userSources;
        _enabled = WebHomeStore.enabled;
        _mediaSnifferEnabled = WebHomeStore.mediaSnifferEnabled;
        _cloudDetectorEnabled = WebHomeStore.cloudDetectorEnabled;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      SmartDialog.showToast('读取 WebHome 扩展失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('WebHome 扩展'),
        actions: [
          IconButton(
            tooltip: '使用帮助',
            icon: const Icon(Icons.help_outline),
            onPressed: _showHelp,
          ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
          IconButton(
            tooltip: '清缓存',
            icon: const Icon(Icons.cleaning_services_outlined),
            onPressed: _clearCache,
          ),
          IconButton(
            tooltip: '调试状态',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: _showDebug,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: '添加扩展',
        onPressed: _showAddMenu,
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [
                Card(
                  child: SwitchListTile(
                    title: const Text('WebHome 扩展总开关'),
                    subtitle: const Text('关闭后，站点级与用户扩展均不注入'),
                    value: _enabled,
                    onChanged: (value) async {
                      await WebHomeStore.setEnabled(value);
                      setState(() => _enabled = value);
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      const ListTile(
                        leading: Icon(Icons.extension_outlined),
                        title: Text('系统能力'),
                        subtitle: Text('由 Web Tab 原生提供，不受普通扩展总开关影响'),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('媒体嗅探'),
                        subtitle: const Text('检测页面视频直链，并显示嗅探与播放入口'),
                        value: _mediaSnifferEnabled,
                        onChanged: (value) async {
                          await WebHomeStore.setMediaSnifferEnabled(value);
                          if (mounted) {
                            setState(() => _mediaSnifferEnabled = value);
                          }
                        },
                      ),
                      SwitchListTile(
                        title: const Text('网盘链接检测'),
                        subtitle: const Text('检测页面网盘链接，推送仍使用现有 push_agent 源'),
                        value: _cloudDetectorEnabled,
                        onChanged: (value) async {
                          await WebHomeStore.setCloudDetectorEnabled(value);
                          if (mounted) {
                            setState(() => _cloudDetectorEnabled = value);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Text(
                        '用户扩展',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_sources.length} 个',
                        style: TextStyle(fontSize: 12, color: cs.outline),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                if (_sources.isEmpty)
                  _EmptyExtensionCard(onAdd: _showAddMenu)
                else
                  for (final source in _sources)
                    Padding(
                      key: ValueKey(source['id']?.toString() ?? source),
                      padding: const EdgeInsets.only(bottom: Style.cardSpace),
                      child: _SourceTile(
                        source: source,
                        onToggle: (value) => _toggleSource(source, value),
                        onDelete: () => _deleteSource(source),
                        onEdit: () => _editSource(source),
                        onCopyJson: () => _copySourceJson(source),
                      ),
                    ),
              ],
            ),
    );
  }

  List<ManualSourceItem> get _webSources => _manual.all
      .where((e) => e.type == ManualSourceType.html)
      .toList(growable: false);

  Future<void> _showAddMenu() async {
    final kind = await showModalBottomSheet<_ExtensionSourceKind>(
      context: context,
      showDragHandle: false,
      isScrollControlled: true,
      builder: (ctx) => AdaptiveBottomSheetSize(
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BottomSheetDragHandle(),
              const SizedBox(height: BottomSheetLayout.contentGap),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final kind in _ExtensionSourceKind.addableValues)
                      ListTile(
                        leading: Icon(kind.icon),
                        title: Text(kind.label),
                        subtitle: Text(kind.description),
                        onTap: () => Navigator.pop(ctx, kind),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !mounted) return;
    if (kind == _ExtensionSourceKind.file) {
      await _addFromFile();
      return;
    }
    final source = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ExtensionSourceDialog(
        kind: kind,
        sites: _webSources,
      ),
    );
    if (source == null) return;
    await WebHomeStore.upsertUserSource(source);
    await _load();
    SmartDialog.showToast('扩展已添加');
  }

  Future<void> _editSource(Map<String, dynamic> source) async {
    final edited = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ExtensionSourceDialog(
        kind: _ExtensionSourceKind.fromSource(source),
        sites: _webSources,
        initial: source,
      ),
    );
    if (edited == null) return;
    await WebHomeStore.upsertUserSource(edited);
    await _load();
  }

  Future<void> _copySourceJson(Map<String, dynamic> source) async {
    final value = Map<String, dynamic>.from(source)..remove('_kind');
    await Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(value)),
    );
    SmartDialog.showToast('扩展 JSON 已复制');
  }

  Future<void> _addFromFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js', 'css', 'json', 'txt'],
    );
    if (file == null) return;
    try {
      final name = file.uri.pathSegments.last;
      final content = utf8.decode(await file.readAsBytes());
      Map<String, dynamic> source;
      if (name.toLowerCase().endsWith('.json')) {
        final decoded = jsonDecode(content);
        source = decoded is Map
            ? Map<String, dynamic>.from(decoded)
            : <String, dynamic>{
                'id': _sourceId(name),
                'name': name,
                'extensions': decoded,
              };
        if ((source['id']?.toString().trim() ?? '').isEmpty) {
          source['id'] = _sourceId('$name:$content');
        }
        if ((source['name']?.toString().trim() ?? '').isEmpty) {
          source['name'] = name;
        }
        if ((source['sourceBase']?.toString().trim() ?? '').isEmpty) {
          source['sourceBase'] = file.uri.toString();
        }
        source['_kind'] = 'json';
      } else {
        source = {
          'id': _sourceId(name),
          'name': name,
          'runAt': 'document-end',
          'code': name.toLowerCase().endsWith('.css')
              ? 'GM_addStyle(${jsonEncode(content)});'
              : content,
          '_kind': 'file',
        };
      }
      await WebHomeStore.upsertUserSource(source);
      await _load();
      SmartDialog.showToast('扩展已添加');
    } catch (e) {
      SmartDialog.showToast('读取扩展文件失败：$e');
    }
  }

  Future<void> _toggleSource(
    Map<String, dynamic> source,
    bool enabled,
  ) async {
    final updated = Map<String, dynamic>.from(source)
      ..['enabled'] = enabled
      ..remove('disabled');
    await WebHomeStore.upsertUserSource(updated);
    await WebHomeStore.setExtensionEnabled(
      source['id']?.toString() ?? '',
      enabled,
    );
    await _load();
  }

  Future<void> _deleteSource(Map<String, dynamic> source) async {
    final id = source['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除扩展'),
        content: Text('确定删除 ${source['name'] ?? id} 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await WebHomeStore.removeUserSource(id);
    await WebHomeStore.setExtensionEnabled(id, true);
    await _load();
  }

  Future<void> _clearCache() async {
    try {
      await WebHomeStore.clearCacheState();
      SmartDialog.showToast('WebHome 扩展缓存已清理');
    } catch (e) {
      SmartDialog.showToast('清理扩展缓存失败：$e');
    }
  }

  Future<void> _showHelp() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (ctx) => WebTabDraggableSheet(
        builder: (ctx, scrollController) => SafeArea(
          top: false,
          child: Column(
            children: [
              const BottomSheetDragHandle(),
              const SizedBox(height: BottomSheetLayout.contentGap),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: const [
                    Text(
                      'WebHome 扩展怎么用',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 12),
                    _HelpSectionTitle('基本流程'),
                    Text(
                      '先在 Web Tab 添加 WebHome 源，再进入“WebHome 扩展”添加脚本。'
                      '扩展只对匹配的站点 Key 生效，不是按网页显示名称匹配。',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('1. 在线链接'),
                    Text(
                      '适合远程 JavaScript 文件或远程 manifest.json。地址必须以 '
                      'http:// 或 https:// 开头。',
                    ),
                    SizedBox(height: 4),
                    Text(
                      '如果地址指向 manifest，manifest 内的相对 js 路径会相对该 manifest URL 解析。'
                      '填写名称、地址、注入时机，并勾选匹配站点后保存。',
                    ),
                    _HelpCodeBlock(
                      'https://example.com/webhome/pomo.manifest.json',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('2. 本地文件'),
                    Text(
                      '适合本地 .js、.css 和 .json manifest。JS 会作为扩展代码保存；'
                      'CSS 会自动包装为 GM_addStyle；JSON 会导入其中的 extensions，'
                      '并保留 manifest 所在目录用于解析相对脚本。',
                    ),
                    SizedBox(height: 4),
                    Text(
                      '带相对 js 路径的本地 manifest 必须使用“本地文件”导入。'
                      '不要使用“在线链接”填写 file:// 地址。',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('3. 手动填写'),
                    Text(
                      '适合直接粘贴 JavaScript，并同时配置完整元数据。字段包括：'
                      '名称、代码、版本、依赖、注入时机、匹配站点和自定义 cspKeyRegex。',
                    ),
                    SizedBox(height: 4),
                    Text(
                      '“匹配站点”会生成精确正则。自定义正则匹配的是站点 Key，'
                      '不是显示名称。例如站点显示为“兔小贝”时，通常应匹配 '
                      'manual_html_兔小贝，而不是 ^兔小贝\$。',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('4. JSON'),
                    Text(
                      '适合粘贴单个扩展对象或完整 manifest。可以直接填写 version、depends、'
                      'runAt、cspKeyRegex、js 或 code。直接粘贴 JSON 时无法知道相对路径的目录，'
                      '因此引用本地相对 JS 时仍应改用“本地文件”。',
                    ),
                    _HelpCodeBlock(
                      '{\n'
                      '  "id": "my-site-enhance",\n'
                      '  "name": "站点增强",\n'
                      '  "version": "1.0.0",\n'
                      '  "runAt": "document-end",\n'
                      '  "cspKeyRegex": ["^manual_html_兔小贝\$"],\n'
                      '  "code": "console.log(window.fm.site());"\n'
                      '}',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('依赖扩展怎么填'),
                    Text('“依赖扩展”每行写一项，格式为：'),
                    _HelpCodeBlock('依赖扩展ID@版本条件'),
                    Text('例如：'),
                    _HelpCodeBlock(
                      'shared-lib@>=1.0.0\n'
                      'site-core@1.2.0\n'
                      'player-adapter@<2.0.0',
                    ),
                    SizedBox(height: 6),
                    Text(
                      '支持 >=、<=、>、<、=。ID 必须与被依赖扩展的 id 完全一致，'
                      '版本通常使用数字点号格式，例如 1.0.0。',
                    ),
                    SizedBox(height: 6),
                    Text(
                      '依赖扩展必须同时满足：已存在、已启用、匹配当前站点、'
                      '版本满足条件，并且注入时机不能晚于使用方。'
                      '依赖只保证同一页面内先注入依赖代码，不会自动进行模块导入；'
                      '共享库需要把对象挂到 window。',
                    ),
                    _HelpCodeBlock(
                      '共享扩展：\n'
                      '{\n'
                      '  "id": "shared-lib",\n'
                      '  "version": "1.0.0",\n'
                      '  "runAt": "document-start",\n'
                      '  "code": "window.MyLib={hello:function(){return 1;}};"\n'
                      '}\n\n'
                      '使用方：\n'
                      '{\n'
                      '  "id": "site-enhance",\n'
                      '  "runAt": "document-end",\n'
                      '  "depends": ["shared-lib@>=1.0.0"],\n'
                      '  "code": "console.log(window.MyLib.hello());"\n'
                      '}',
                    ),
                    SizedBox(height: 16),
                    _HelpSectionTitle('调试与排查'),
                    Text(
                      '返回 Web Tab 后页面会自动刷新。右上角“调试状态”可查看 '
                      'unmatched、disabled、skipped、ready 及原因。'
                      'ready 表示代码已准备，页面是否实际执行仍需通过自检扩展或页面日志确认。',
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

  Future<void> _showDebug() async {
    final sources = _webSources;
    if (sources.isEmpty) {
      SmartDialog.showToast('请先添加 WebHome 源');
      return;
    }
    var selected = sources.first;
    final sheetController = DraggableScrollableController();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: false,
        builder: (ctx) => WebTabDraggableSheet(
          controller: sheetController,
          builder: (ctx, scrollController) => StatefulBuilder(
            builder: (ctx, setModalState) {
              return SafeArea(
                child: Column(
                  children: [
                    ResizableSheetDragHandle(
                      controller: sheetController,
                      minSize: WebTabDraggableSheet.minSize,
                      maxSize: WebTabDraggableSheet.maxSize,
                    ),
                    const SizedBox(height: BottomSheetLayout.contentGap),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('debug_site_${selected.id}'),
                        initialValue: selected.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: '查看站点',
                          helperText: '切换后查看该源的扩展匹配状态和专属日志',
                          helperMaxLines: 2,
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (final site in sources)
                            DropdownMenuItem(
                              value: site.id,
                              child: Text(
                                site.displayName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (id) {
                          if (id == null) return;
                          setModalState(() {
                            selected = sources.firstWhere((e) => e.id == id);
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    Expanded(
                      child: FutureBuilder<WebHomeRuntimeEntry?>(
                        key: ValueKey('debug_${selected.id}'),
                        future: WebHomeRuntimeService.prepare(selected),
                        builder: (ctx, snapshot) {
                          return ListView(
                            controller: scrollController,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(12),
                            children: _buildDebugSnapshot(ctx, snapshot),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    } finally {
      sheetController.dispose();
    }
  }

  List<Widget> _buildDebugSnapshot(
    BuildContext context,
    AsyncSnapshot<WebHomeRuntimeEntry?> snapshot,
  ) {
    if (snapshot.hasError) {
      return [
        SizedBox(
          height: 160,
          child: Center(
            child: Text(
              '扩展状态读取失败：${snapshot.error}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ];
    }
    if (!snapshot.hasData) {
      return const [
        SizedBox(
          height: 160,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final entry = snapshot.data;
    if (entry == null) {
      return const [
        SizedBox(
          height: 160,
          child: Center(child: Text('无法解析该站点')),
        ),
      ];
    }

    final selection = filterWebHomeDebugLogs(
      WebHomeStore.extensionLogs,
      siteKey: entry.site.key,
    );
    return [
      Text(
        '${entry.site.name} · ${entry.site.key}',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
      Text(
        '扩展 ${entry.extensions.length} 个 · '
        '专属日志 ${selection.siteLogs.length} 条 · '
        '全局日志 ${selection.globalLogs.length} 条',
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
      if (!_enabled)
        const ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.pause_circle_outline),
          title: Text('WebHome 扩展总开关已关闭'),
        ),
      const SizedBox(height: 8),
      if (entry.extensions.isEmpty)
        const ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.info_outline),
          title: Text('暂无可显示的扩展状态'),
        )
      else
        for (final ext in entry.extensions)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              ext.state == WebHomeExtensionState.ready ||
                      ext.state == WebHomeExtensionState.injected
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
            ),
            title: Text(ext.spec.name),
            subtitle: Text(
              '${ext.spec.id} · ${_stateLabel(ext.state)}'
              ' · ${ext.spec.layer.name}'
              ' · ${ext.spec.runAt.wireName}'
              '${ext.reason == null ? '' : ' · ${ext.reason}'}',
            ),
          ),
      if (selection.siteLogs.isEmpty)
        const ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.history_toggle_off),
          title: Text('该站点暂无专属日志'),
          subtitle: Text('打开对应 Web 源并触发扩展后，日志会显示在这里。'),
        )
      else ...[
        const Divider(height: 24),
        Text(
          '当前站点最近日志',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        for (final log in selection.siteLogs) _ExtensionLogTile(log: log),
      ],
      if (selection.globalLogs.isNotEmpty) ...[
        const Divider(height: 24),
        Text(
          '全局/源加载日志',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        for (final log in selection.globalLogs) _ExtensionLogTile(log: log),
      ],
    ];
  }
}

String _stateLabel(WebHomeExtensionState state) {
  return switch (state) {
    WebHomeExtensionState.unmatched => 'unmatched（未匹配）',
    WebHomeExtensionState.disabled => 'disabled（已禁用）',
    WebHomeExtensionState.matched => 'matched（已匹配）',
    WebHomeExtensionState.skipped => 'skipped（已跳过）',
    WebHomeExtensionState.ready => 'ready（代码已准备）',
    WebHomeExtensionState.injected => 'injected（已注入）',
  };
}

class _HelpSectionTitle extends StatelessWidget {
  final String text;

  const _HelpSectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _HelpCodeBlock extends StatelessWidget {
  final String text;

  const _HelpCodeBlock(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SelectableText(
        text,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    );
  }
}

class _ExtensionLogTile extends StatelessWidget {
  final Map<String, dynamic> log;

  const _ExtensionLogTile({required this.log});

  @override
  Widget build(BuildContext context) {
    final timestamp = log['time'];
    final timeText = timestamp is int
        ? DateTime.fromMillisecondsSinceEpoch(
            timestamp,
          ).toLocal().toString().substring(0, 19)
        : '';
    final details = <String>[
      if (timeText.isNotEmpty) timeText,
      if (log['siteKey']?.toString().isNotEmpty == true)
        log['siteKey'].toString(),
      if (log['source']?.toString().isNotEmpty == true)
        'source=${log['source']}',
      if (log['error']?.toString().isNotEmpty == true) log['error'].toString(),
    ];
    final data = log['data'];
    if (data is Map && data.isNotEmpty) {
      details.add(jsonEncode(data));
    }
    return ListTile(
      dense: true,
      leading: const Icon(Icons.terminal, size: 18),
      title: Text(
        log['message']?.toString() ?? '日志',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        details.join(' · '),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final Map<String, dynamic> source;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final VoidCallback onCopyJson;

  const _SourceTile({
    required this.source,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
    required this.onCopyJson,
  });

  @override
  Widget build(BuildContext context) {
    final name = source['name']?.toString() ?? source['id']?.toString() ?? '扩展';
    final id = source['id']?.toString() ?? '';
    final enabled = source['enabled'] != false && source['disabled'] != true;
    final regex = _regexText(source);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(Icons.extension_outlined),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      regex.isEmpty ? '匹配所有 WebHome 站点' : regex,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Switch(value: enabled, onChanged: onToggle),
            IconButton(
              tooltip: '编辑',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: onEdit,
            ),
            PopupMenuButton<_SourceMenuAction>(
              tooltip: '更多操作',
              padding: EdgeInsets.zero,
              onSelected: (action) {
                switch (action) {
                  case _SourceMenuAction.copyJson:
                    onCopyJson();
                    break;
                  case _SourceMenuAction.delete:
                    onDelete();
                    break;
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _SourceMenuAction.copyJson,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.copy_all_outlined),
                    title: Text('复制 JSON'),
                  ),
                ),
                PopupMenuItem(
                  value: _SourceMenuAction.delete,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      '删除',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _regexText(Map<String, dynamic> source) {
    final value = source['cspKeyRegex'];
    if (value is List) return value.join(', ');
    return value?.toString() ?? '';
  }
}

enum _SourceMenuAction { copyJson, delete }

class _EmptyExtensionCard extends StatelessWidget {
  final VoidCallback onAdd;

  const _EmptyExtensionCard({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.extension_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            const Text('还没有用户扩展'),
            const SizedBox(height: 4),
            Text(
              '支持链接、文件、手动填写和 JSON',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('添加扩展'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _ExtensionSourceKind {
  link,
  code,
  file,
  form,
  json;

  static const addableValues = [link, file, form, json];

  String get label => switch (this) {
    link => '在线链接',
    code => '手动填写',
    file => '本地文件',
    form => '手动填写',
    json => 'JSON',
  };

  String get description => switch (this) {
    link => 'JS 或 manifest 地址',
    code => '填写名称、代码和匹配站点',
    file => '选择本地 JS、CSS 或 JSON',
    form => '填写名称、代码、版本和匹配站点',
    json => '粘贴单个扩展或 manifest',
  };

  IconData get icon => switch (this) {
    link => Icons.link,
    code => Icons.code,
    file => Icons.folder_open_outlined,
    form => Icons.edit_note,
    json => Icons.data_object,
  };

  static _ExtensionSourceKind fromSource(Map<String, dynamic> source) {
    final stored = source['_kind']?.toString();
    for (final value in values) {
      if (value.name == stored) return value;
    }
    if (source['manifestUrl'] != null || source['url'] != null) return link;
    if (source['extensions'] != null) return json;
    if (source['code'] != null) return code;
    return form;
  }
}

class _ExtensionSourceDialog extends StatefulWidget {
  final _ExtensionSourceKind kind;
  final List<ManualSourceItem> sites;
  final Map<String, dynamic>? initial;

  const _ExtensionSourceDialog({
    required this.kind,
    required this.sites,
    this.initial,
  });

  @override
  State<_ExtensionSourceDialog> createState() => _ExtensionSourceDialogState();
}

class _ExtensionSourceDialogState extends State<_ExtensionSourceDialog> {
  late final TextEditingController _name;
  late final TextEditingController _id;
  late final TextEditingController _json;
  late final TextEditingController _customRegex;
  late final TextEditingController _version;
  late final TextEditingController _depends;
  final _selectedKeys = <String>{};
  String _runAt = 'document-end';
  String? _error;

  @override
  void initState() {
    super.initState();
    final source = widget.initial ?? const <String, dynamic>{};
    _name = TextEditingController(text: source['name']?.toString() ?? '');
    _id = TextEditingController(text: source['id']?.toString() ?? '');
    _json = TextEditingController(text: _initialJson(source));
    final patternSelection = splitWebHomeSitePatterns(
      rawPatterns: source['cspKeyRegex'],
      siteKeys: widget.sites.map((e) => e.webHomeKey),
    );
    _customRegex = TextEditingController(
      text: patternSelection.customPatterns.join('\n'),
    );
    _version = TextEditingController(text: source['version']?.toString() ?? '');
    _depends = TextEditingController(
      text: _regexText(source['depends']),
    );
    final sourceRunAt = source['runAt']?.toString() ?? 'document-end';
    _runAt =
        const {
          'document-start',
          'document-end',
          'document-idle',
        }.contains(sourceRunAt)
        ? sourceRunAt
        : 'document-end';
    for (final site in widget.sites) {
      if (patternSelection.siteKeys.contains(site.webHomeKey)) {
        _selectedKeys.add(site.id);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _id.dispose();
    _json.dispose();
    _customRegex.dispose();
    _version.dispose();
    _depends.dispose();
    super.dispose();
  }

  String _initialJson(Map<String, dynamic> source) {
    if (widget.kind == _ExtensionSourceKind.link) {
      return source['manifestUrl']?.toString() ??
          source['url']?.toString() ??
          '';
    }
    if (widget.kind == _ExtensionSourceKind.json) {
      if (source.isEmpty) return '';
      return const JsonEncoder.withIndent('  ').convert(
        Map<String, dynamic>.from(source)
          ..remove('_kind')
          ..remove('cspKeyRegex'),
      );
    }
    return source['code']?.toString() ??
        (source['js'] is List ? (source['js'] as List).join('\n') : '');
  }

  @override
  Widget build(BuildContext context) {
    final isLink = widget.kind == _ExtensionSourceKind.link;
    final isJson = widget.kind == _ExtensionSourceKind.json;
    return AlertDialog(
      title: Text(
        '${widget.initial == null ? '添加' : '编辑'}${widget.kind.label}扩展',
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isJson) ...[
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: '扩展名称',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
              ],
              if (isJson)
                TextField(
                  controller: _json,
                  minLines: 8,
                  maxLines: 16,
                  decoration: const InputDecoration(
                    labelText: '扩展 JSON',
                    hintText: '{"id":"example","js":["https://..."]}',
                    border: OutlineInputBorder(),
                  ),
                )
              else if (isLink)
                TextField(
                  controller: _json,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: '扩展 JS / Manifest URL',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                )
              else
                TextField(
                  controller: _json,
                  minLines: 6,
                  maxLines: 14,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'JavaScript 代码',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              if (!isJson) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _version,
                  decoration: const InputDecoration(
                    labelText: '版本（可选）',
                    hintText: '1.0.0',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _depends,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '依赖扩展（可选）',
                    hintText: 'shared-lib@>=1.0.0，每行一个',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _runAt,
                  decoration: const InputDecoration(
                    labelText: '注入时机',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'document-start',
                      child: Text('document-start'),
                    ),
                    DropdownMenuItem(
                      value: 'document-end',
                      child: Text('document-end'),
                    ),
                    DropdownMenuItem(
                      value: 'document-idle',
                      child: Text('document-idle'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _runAt = value);
                  },
                ),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '匹配站点',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final site in widget.sites)
                    Tooltip(
                      message: '站点 Key：${site.webHomeKey}',
                      child: FilterChip(
                        label: Text(site.displayName),
                        selected: _selectedKeys.contains(site.id),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _selectedKeys.add(site.id);
                            } else {
                              _selectedKeys.remove(site.id);
                            }
                          });
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _customRegex,
                decoration: const InputDecoration(
                  labelText: '自定义 cspKeyRegex（可选）',
                  hintText: r'^site-key$',
                  helperText: '匹配站点 Key，不是站点显示名称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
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
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }

  void _submit() {
    try {
      final source = _buildSource();
      if (source == null) return;
      Navigator.pop(context, source);
    } catch (e) {
      setState(() => _error = '保存失败：$e');
    }
  }

  Map<String, dynamic>? _buildSource() {
    final regex = _buildRegex();
    if (widget.kind == _ExtensionSourceKind.json) {
      final decoded = jsonDecode(_json.text);
      if (decoded is! Map) throw const FormatException('必须是 JSON 对象');
      final source = Map<String, dynamic>.from(decoded)..['_kind'] = 'json';
      if (regex.isEmpty) {
        source.remove('cspKeyRegex');
      } else {
        source['cspKeyRegex'] = regex;
      }
      if ((source['id']?.toString().trim() ?? '').isEmpty) {
        source['id'] = _sourceId('json-${_json.text}');
      }
      return source;
    }
    final name = _name.text.trim();
    final body = _json.text.trim();
    if (name.isEmpty) throw const FormatException('名称不能为空');
    if (body.isEmpty) throw const FormatException('扩展内容不能为空');
    final id = _id.text.trim().isEmpty
        ? _sourceId('$name:${widget.kind.name}:$body')
        : _id.text.trim();
    final source = <String, dynamic>{
      'id': id,
      'name': name,
      'runAt': _runAt,
      'cspKeyRegex': regex,
      'enabled': widget.initial?['enabled'] != false,
      '_kind': widget.kind.name,
    };
    final version = _version.text.trim();
    final depends = _depends.text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (version.isNotEmpty) source['version'] = version;
    if (depends.isNotEmpty) source['depends'] = depends;
    if (widget.kind == _ExtensionSourceKind.link) {
      final uri = Uri.tryParse(body);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        throw const FormatException('请输入有效的 HTTP(S) 地址');
      }
      source['manifestUrl'] = body;
    } else {
      source['code'] = body;
    }
    return source;
  }

  List<String> _buildRegex() {
    final regex = <String>{
      for (final site in widget.sites)
        if (_selectedKeys.contains(site.id))
          '^${RegExp.escape(site.webHomeKey)}\$',
      ..._customRegex.text
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty),
    }.toList();
    for (final pattern in regex) {
      try {
        RegExp(pattern);
      } catch (_) {
        throw FormatException('cspKeyRegex 无效：$pattern');
      }
    }
    return regex;
  }
}

String _sourceId(String seed) =>
    'user_${md5.convert(utf8.encode('$seed:${DateTime.now().microsecondsSinceEpoch}')).toString().substring(0, 12)}';

String _regexText(dynamic value) {
  if (value is List) return value.join('\n');
  return value?.toString() ?? '';
}
