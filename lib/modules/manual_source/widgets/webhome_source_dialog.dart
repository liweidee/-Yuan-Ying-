import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';

class WebHomeSourceDraft {
  final String name;
  final String homePage;
  final String key;
  final String chromeMode;
  final List<dynamic> extensions;
  final Map<String, dynamic> header;

  const WebHomeSourceDraft({
    required this.name,
    required this.homePage,
    required this.key,
    required this.chromeMode,
    required this.extensions,
    required this.header,
  });
}

Future<WebHomeSourceDraft?> showWebHomeSourceDialog(
  BuildContext context, {
  ManualSourceItem? existing,
}) {
  return showDialog<WebHomeSourceDraft>(
    context: context,
    builder: (_) => _WebHomeSourceDialog(existing: existing),
  );
}

class _WebHomeSourceDialog extends StatefulWidget {
  final ManualSourceItem? existing;

  const _WebHomeSourceDialog({this.existing});

  @override
  State<_WebHomeSourceDialog> createState() => _WebHomeSourceDialogState();
}

class _WebHomeSourceDialogState extends State<_WebHomeSourceDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _keyController;
  late final TextEditingController _extensionsController;
  late final TextEditingController _headerController;
  String? _extensionsError;
  String? _headerError;

  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    final runtime = item?.runtimeSite ?? const <String, dynamic>{};
    final homepage =
        [
              runtime['homePage'],
              runtime['home_page'],
              runtime['webHome'],
              runtime['web_home'],
              runtime['api'],
              item?.path,
            ]
            .map((e) => e?.toString() ?? '')
            .firstWhere(
              (e) => e.trim().isNotEmpty,
              orElse: () => '',
            );
    _nameController = TextEditingController(text: item?.name ?? '');
    _urlController = TextEditingController(text: _stripWebPrefix(homepage));
    _keyController = TextEditingController(
      text: item?.webHomeKey ?? runtime['key']?.toString() ?? '',
    );
    final rawExtensions = runtime['extensions'];
    _extensionsController = TextEditingController(
      text: rawExtensions == null
          ? ''
          : const JsonEncoder.withIndent('  ').convert(rawExtensions),
    );
    final rawHeader = runtime['header'] ?? runtime['headers'];
    _headerController = TextEditingController(
      text: rawHeader is Map
          ? const JsonEncoder.withIndent('  ').convert(rawHeader)
          : '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _keyController.dispose();
    _extensionsController.dispose();
    _headerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '添加 WebHome 源' : '编辑 WebHome 源'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: '显示名称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'WebHome 网址',
                  hintText: 'https://example.com/',
                  helperText: '支持直接网址或 web://网址',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _keyController,
                decoration: const InputDecoration(
                  labelText: '站点 Key（可选）',
                  helperText: '扩展通过 cspKeyRegex 匹配此值；留空会自动生成',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _extensionsController,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: '站点扩展（可选）',
                  helperText: 'JS URL、扩展对象、数组或 manifest JSON',
                  errorText: _extensionsError,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _headerController,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: '请求头 JSON（可选）',
                  helperText: '例如 {"Referer": "https://example.com/"}',
                  errorText: _headerError,
                  border: const OutlineInputBorder(),
                  isDense: true,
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
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(widget.existing == null ? '添加' : '保存'),
        ),
      ],
    );
  }

  bool get _canSubmit {
    if (_nameController.text.trim().isEmpty) return false;
    final uri = Uri.tryParse(_stripWebPrefix(_urlController.text));
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  WebHomeSourceDraft? _parse() {
    final name = _nameController.text.trim();
    final homepage = _stripWebPrefix(_urlController.text);
    final uri = Uri.tryParse(homepage);
    if (name.isEmpty ||
        uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    final extensions = _decodeExtensions();
    final header = _decodeHeader();
    if (extensions == null || header == null) return null;
    return WebHomeSourceDraft(
      name: name,
      homePage: homepage,
      key: _keyController.text.trim(),
      chromeMode: 'normal',
      extensions: extensions,
      header: header,
    );
  }

  List<dynamic>? _decodeExtensions() {
    final text = _extensionsController.text.trim();
    if (text.isEmpty) {
      if (_extensionsError != null) {
        setState(() => _extensionsError = null);
      }
      return const [];
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is List) return decoded;
      if (decoded is Map) return [Map<String, dynamic>.from(decoded)];
      if (decoded is String) return [decoded];
      throw const FormatException('扩展必须是 URL、对象或数组');
    } catch (_) {
      if (text.startsWith('http://') || text.startsWith('https://')) {
        final urls = text
            .split(RegExp(r'[\r\n]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final invalid = urls.where((e) {
          final uri = Uri.tryParse(e);
          return uri == null ||
              (uri.scheme != 'http' && uri.scheme != 'https') ||
              uri.host.isEmpty;
        }).toList();
        if (invalid.isEmpty) return urls;
      }
      if (_extensionsError == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() {
              _extensionsError = 'JSON 格式无效；简单脚本可每行填写一个 URL';
            });
          }
        });
      }
      return null;
    }
  }

  Map<String, dynamic>? _decodeHeader() {
    final text = _headerController.text.trim();
    if (text.isEmpty) return const {};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const FormatException('请求头必须是对象');
    } catch (_) {
      if (_headerError == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _headerError = '请输入有效的 JSON 对象');
        });
      }
      return null;
    }
  }

  void _submit() {
    final draft = _parse();
    if (draft != null) Navigator.pop(context, draft);
  }

  String _stripWebPrefix(String value) {
    var result = value.trim();
    while (result.toLowerCase().startsWith('web://')) {
      result = result.substring('web://'.length).trim();
    }
    if (result.isNotEmpty && !result.contains('://')) {
      result = 'https://$result';
    }
    return result;
  }
}
