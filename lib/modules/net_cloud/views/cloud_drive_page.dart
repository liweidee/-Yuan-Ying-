import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:yuanying/modules/setting/controllers/bg_config_controller.dart';
import 'package:yuanying/main.dart' show webViewEnvironment;
import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_drive_service.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_visual_policy.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/cloud_page.dart'
    as wenxi_cloud;
import 'package:yuanying/modules/net_cloud/upstream/ui/common.dart'
    show PageFrame;
import 'package:yuanying/modules/net_cloud/upstream/ui/cloud_favorites_page.dart'
    as wenxi_favorites;
import 'package:yuanying/modules/net_cloud/upstream/ui/parse_page.dart'
    as wenxi_parse;
import 'package:yuanying/modules/net_cloud/views/cloud_transfers_page.dart';
import 'package:yuanying/modules/net_cloud/widgets/net_cloud_top_bar_title.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

/// 网盘主 Tab 只做源影宿主壳，平台卡片、容量、菜单和排序全部使用
/// Wenxi 原版 CloudPage。
class CloudDrivePage extends StatefulWidget {
  const CloudDrivePage({super.key});

  @override
  State<CloudDrivePage> createState() => _CloudDrivePageState();
}

class _CloudDrivePageState extends State<CloudDrivePage> {
  late final Future<void> _ready;

  Future<void> _ensureService() async {
    final service = CloudDriveService.instance;
    await service.initialize(
      webEnvironmentProvider: () async => webViewEnvironment,
    );
    service.setTransferNavigator((tab) {
      if (!mounted) return;
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CloudTransfersPage(initialTab: tab),
        ),
      );
    });
    await CloudDownloadManager.instance.initialize(service);
    unawaited(service.app.refreshAccounts());
  }

  @override
  void initState() {
    super.initState();
    _ready = _ensureService();
  }

  Future<void> _parseShare() async {
    if (!mounted) return;
    final service = CloudDriveService.instance;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PageFrame(
          title: '文件解析',
          child: wenxi_parse.ParsePage(service.app),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<BgConfigController>()) {
      NetCloudVisualPolicy.wallpaperActive = SettingPref.bgActive;
      return _buildPage(context);
    }
    return Obx(() {
      final _ = Get.find<BgConfigController>().version.value;
      NetCloudVisualPolicy.wallpaperActive = SettingPref.bgActive;
      return _buildPage(context);
    });
  }

  Widget _buildPage(BuildContext context) {
    final service = CloudDriveService.instance;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('网盘账号数据初始化失败：${snapshot.error}'),
              ),
            );
          }
          return Column(
            children: [
              _topBar(context),
              Expanded(
                child: wenxi_cloud.CloudPage(
                  service.app,
                  onParseShare: _parseShare,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final service = CloudDriveService.instance;
    final theme = Theme.of(context);
    final wallpaper = SettingPref.bgActive;
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      color: wallpaper ? Colors.transparent : theme.colorScheme.surface,
      padding: EdgeInsets.fromLTRB(16, top + 12, 12, 12),
      child: Row(
        children: [
          const Expanded(child: NetCloudTopBarTitle('网盘')),
          IconButton(
            onPressed: _parseShare,
            icon: const Icon(Icons.link, semanticLabel: '文件解析'),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const CloudTransfersPage(),
              ),
            ),
            icon: const Icon(
              Icons.download_outlined,
              semanticLabel: '网盘传输',
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => wenxi_favorites.CloudFavoritesPage(service.app),
              ),
            ),
            icon: const Icon(
              Icons.favorite_border_rounded,
              semanticLabel: '网盘收藏',
            ),
          ),
        ],
      ),
    );
  }
}
