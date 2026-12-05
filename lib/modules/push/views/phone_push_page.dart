import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/services/phone_push_inbox.dart';
import 'package:yuanying/modules/push/services/phone_push_server.dart';

class PhonePushPage extends StatefulWidget {
  const PhonePushPage({super.key});

  @override
  State<PhonePushPage> createState() => _PhonePushPageState();
}

class _PhonePushPageState extends State<PhonePushPage> {
  final PhonePushServer _server = PhonePushServer.instance;
  bool _busy = true;
  String? _error;
  String? _selectedAddress;
  QrImage? _qrImage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startServer());
  }

  Future<void> _startServer() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _server.start();
      if (!mounted) return;
      final address =
          _selectedAddress != null &&
              _server.addresses.contains(_selectedAddress)
          ? _selectedAddress
          : _server.primaryAddress;
      _selectAddress(address);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '启动失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _selectAddress(String? address) {
    final url = address == null ? null : _server.urlFor(address);
    setState(() {
      _selectedAddress = address;
      _qrImage = url == null
          ? null
          : QrImage(
              QrCode.fromData(
                data: url,
                errorCorrectLevel: QrErrorCorrectLevel.H,
              ),
            );
    });
  }

  Future<void> _copyAddress() async {
    final address = _selectedAddress;
    final url = address == null ? null : _server.urlFor(address);
    if (url == null) {
      SmartDialog.showToast('手机推送地址尚未就绪');
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    SmartDialog.showToast('地址已复制');
  }

  Future<void> _pushClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        SmartDialog.showToast('剪贴板为空');
        return;
      }
      final result = await PhonePushInbox.instance.handle(
        PhonePushCommand(
          action: PhonePushActionKind.push,
          content: text,
        ),
      );
      if (!mounted) return;
      if (result.isSuccess) {
        Get.back<void>();
      } else {
        SmartDialog.showToast(result.message);
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('读取剪贴板失败');
    }
  }

  Future<void> _stopServer() async {
    await _server.stop();
    if (!mounted) return;
    setState(() {
      _qrImage = null;
      _selectedAddress = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final addresses = _server.addresses;
    final url = _selectedAddress == null
        ? null
        : _server.urlFor(_selectedAddress!);

    return Scaffold(
      appBar: AppBar(
        title: const Text('手机推送'),
        actions: [
          if (_server.running)
            IconButton(
              tooltip: '停止服务',
              onPressed: _busy ? null : _stopServer,
              icon: const Icon(Icons.stop_circle_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          Style.safeSpace,
          Style.safeSpace,
          Style.safeSpace,
          Style.safeSpace + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: Style.lgRadius,
              border: Border.all(
                color: colorScheme.outline.withValues(alpha: 0.14),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(
                      _server.running ? Icons.wifi_tethering : Icons.wifi_off,
                      color: _server.running
                          ? colorScheme.primary
                          : colorScheme.outline,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _busy
                            ? '正在启动手机推送…'
                            : _server.running
                            ? '服务已开启，等待手机扫码'
                            : '手机推送服务未开启',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (_busy)
                  const SizedBox(
                    width: 190,
                    height: 190,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_qrImage != null)
                  Container(
                    width: 220,
                    height: 220,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: theme.shadowColor.withValues(alpha: 0.1),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: PrettyQrView(qrImage: _qrImage!),
                  )
                else
                  Icon(
                    Icons.qr_code_2,
                    size: 120,
                    color: colorScheme.outline,
                  ),
                const SizedBox(height: 16),
                SelectableText(
                  url ?? (_error ?? '请先开启服务；手机和本机需要连接到同一个局域网'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: url == null
                        ? colorScheme.error
                        : colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '手机扫码后可推送视频链接、搜索视频、预填接口，'
                  '也可把文字输入到本机当前焦点输入框。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.7,
                    color: colorScheme.outline,
                  ),
                ),
                if (addresses.length > 1) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedAddress,
                    decoration: const InputDecoration(
                      labelText: '局域网地址',
                      isDense: true,
                    ),
                    items: [
                      for (final address in addresses)
                        DropdownMenuItem(
                          value: address,
                          child: Text(address),
                        ),
                    ],
                    onChanged: _busy ? null : _selectAddress,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: url == null ? null : _copyAddress,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('复制地址'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : _server.running
                      ? _pushClipboard
                      : _startServer,
                  icon: Icon(
                    _server.running
                        ? Icons.content_paste_go
                        : Icons.refresh_rounded,
                  ),
                  label: Text(_server.running ? '本机剪贴板播放' : '启动服务'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: Style.mdRadius,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '手机推送的链接由本机负责解析和播放。'
                    '网盘分享链接需要先配置 push_agent；磁力播放仅支持 Android。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.65,
                      color: colorScheme.outline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
