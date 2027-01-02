import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_visual_policy.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_file_actions.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/uploads_page.dart';
import 'package:yuanying/modules/net_cloud/views/cloud_downloads_page.dart';

@visibleForTesting
bool showCloudOpenDirectoryAction(TargetPlatform platform) =>
    platform != TargetPlatform.iOS;

/// 网盘传输统一入口：下载使用源影直写管理器，上传与跨盘复用 Wenxi 原页面。
class CloudTransfersPage extends StatefulWidget {
  const CloudTransfersPage({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<CloudTransfersPage> createState() => _CloudTransfersPageState();
}

class _CloudTransfersPageState extends State<CloudTransfersPage> {
  late int _tab = widget.initialTab.clamp(0, 1);
  bool _openingDirectory = false;

  @override
  Widget build(BuildContext context) {
    final service = CloudDriveService.instance;
    final background = NetCloudVisualPolicy.wallpaperActive
        ? Colors.transparent
        : Theme.of(context).colorScheme.surface;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        title: const Text('网盘传输'),
        actions: [
          if (showCloudOpenDirectoryAction(defaultTargetPlatform))
            IconButton(
              tooltip: '打开下载目录',
              icon: const Icon(Icons.folder_open_rounded),
              onPressed: _openingDirectory ? null : _openDownloadDirectory,
            ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          CloudDownloadsPage(
            embedded: true,
            transportMode: _tab,
            onTransportModeChanged: (value) => setState(() => _tab = value),
          ),
          UploadsPage(
            service.app,
            active: _tab == 1,
            transportMode: _tab,
            onTransportModeChanged: (value) => setState(() => _tab = value),
          ),
        ],
      ),
    );
  }

  Future<void> _openDownloadDirectory() async {
    if (_openingDirectory) return;
    setState(() => _openingDirectory = true);
    try {
      final service = CloudDriveService.instance;
      final directory = await CloudDownloadManager.instance.downloadDirectory(
        service.app.settings.destination ?? '',
      );
      await NetCloudFileActions.instance.openDirectory(directory);
    } catch (error) {
      SmartDialog.showToast(
        error is Exception
            ? error.toString().replaceFirst('Exception: ', '')
            : '无法打开下载目录',
      );
    } finally {
      if (mounted) setState(() => _openingDirectory = false);
    }
  }
}
