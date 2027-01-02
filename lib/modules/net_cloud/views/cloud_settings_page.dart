import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:yuanying/main.dart' show webViewEnvironment;
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/services/pan_driver/pan_backend_router.dart';
import 'package:yuanying/services/pan_driver/pan_settings.dart';

class CloudSettingsPage extends StatefulWidget {
  const CloudSettingsPage({super.key});

  @override
  State<CloudSettingsPage> createState() => _CloudSettingsPageState();
}

class _CloudSettingsPageState extends State<CloudSettingsPage> {
  final PanSettings _pan = PanSettings.instance;
  CloudDriveService? _service;
  String? _error;
  int _downloadConcurrent = 3;
  int _crossTransferConcurrent = 3;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    final service = CloudDriveService.instance;
    try {
      await service.initialize(
        webEnvironmentProvider: () async => webViewEnvironment,
      );
      await CloudDownloadManager.instance.initialize(service);
      if (!mounted) return;
      setState(() {
        _service = service;
        _downloadConcurrent = service.app.settings.concurrent.clamp(1, 32);
        _crossTransferConcurrent = service.app.settings.crossTransferConcurrent
            .clamp(1, 8);
      });
    } catch (error) {
      if (mounted) setState(() => _error = '网盘设置读取失败：$error');
    }
  }

  Future<void> _setPolicy(PanBackendPolicy value) async {
    await _pan.setBackendPolicy(value);
    if (mounted) setState(() {});
  }

  Future<void> _setDownloadConcurrent(int value) async {
    final service = _service;
    if (service == null) return;
    await service.app.updateSettings({'concurrent': value.clamp(1, 32)});
    CloudDownloadManager.instance.settingsChanged();
  }

  Future<void> _setCrossTransferConcurrent(int value) async {
    final service = _service;
    if (service == null) return;
    await service.app.updateSettings({
      'crossTransferConcurrent': value.clamp(1, 8),
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ios = Platform.isIOS;
    return Scaffold(
      appBar: AppBar(title: const Text('网盘设置')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          Style.safeSpace,
          Style.safeSpace,
          Style.safeSpace,
          MainBottomBarInsets.standaloneContentPadding(context),
        ),
        children: [
          _sectionTitle(context, '网盘推送'),
          const SizedBox(height: 8),
          if (ios)
            _card(
              context,
              const ListTile(
                title: Text('仅在线'),
                subtitle: Text('iOS 使用 push_agent 推送播放'),
              ),
            )
          else ...[
            Obx(
              () => SegmentedButton<PanBackendPolicy>(
                segments: const [
                  ButtonSegment(
                    value: PanBackendPolicy.auto,
                    label: Text('自动'),
                  ),
                  ButtonSegment(
                    value: PanBackendPolicy.localOnly,
                    label: Text('仅本地'),
                  ),
                  ButtonSegment(
                    value: PanBackendPolicy.onlineOnly,
                    label: Text('仅在线'),
                  ),
                ],
                selected: {_pan.backendPolicy.value},
                onSelectionChanged: (value) => _setPolicy(value.single),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              switch (_pan.backendPolicy.value) {
                PanBackendPolicy.auto =>
                  '本地 pan-driver 可用时使用本地，否则使用 push_agent。',
                PanBackendPolicy.localOnly =>
                  '始终使用本地 pan-driver，缺少插件、服务或账号时阻止播放。',
                PanBackendPolicy.onlineOnly => '始终使用 push_agent，不读取本地网盘账号。',
              },
              style: TextStyle(color: colors.onSurfaceVariant, height: 1.4),
            ),
          ],
          const SizedBox(height: 24),
          _sectionTitle(context, '网盘传输'),
          const SizedBox(height: 8),
          if (_service == null)
            _card(
              context,
              ListTile(
                leading: _error == null
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.error_outline),
                title: Text(_error ?? '正在读取网盘设置…'),
              ),
            )
          else ...[
            _sliderCard(
              context,
              title: '同时下载任务数',
              value: _downloadConcurrent,
              min: 1,
              max: 32,
              onChanged: (value) => setState(() => _downloadConcurrent = value),
              onChangeEnd: _setDownloadConcurrent,
            ),
            const SizedBox(height: 10),
            _sliderCard(
              context,
              title: '同时跨盘 / 上传任务数',
              value: _crossTransferConcurrent,
              min: 1,
              max: 8,
              onChanged: (value) =>
                  setState(() => _crossTransferConcurrent = value),
              onChangeEnd: _setCrossTransferConcurrent,
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Text(
    title,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );

  Widget _card(BuildContext context, Widget child) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: Style.mdRadius,
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _sliderCard(
    BuildContext context, {
    required String title,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
    required Future<void> Function(int) onChangeEnd,
  }) => _card(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(title)),
              Text(
                '$value',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            onChanged: (next) => onChanged(next.round()),
            onChangeEnd: (next) => onChangeEnd(next.round()),
          ),
        ],
      ),
    ),
  );
}
