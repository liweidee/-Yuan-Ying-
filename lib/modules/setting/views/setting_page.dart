// lib/modules/setting/views/setting_page.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/modules/setting/views/site_config_page.dart';
import 'package:yuanying/modules/setting/views/style_setting.dart';
import 'package:yuanying/modules/setting/views/play_setting_page.dart';
import 'package:yuanying/modules/setting/views/extra_setting_page.dart';
import 'package:yuanying/modules/setting/views/danmaku_config_page.dart';
import 'package:yuanying/modules/setting/views/tmdb_config_page.dart';
import 'package:yuanying/modules/setting/views/live_config_page.dart';
import 'package:yuanying/modules/setting/views/av_setting_page.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/setting/widgets/setting_text_styles.dart';

class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const SizedBox.shrink(),
        toolbarHeight: 0,
      ),
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(
            Style.safeSpace,
            Style.safeSpace,
            Style.safeSpace,
            MainBottomBarInsets.contentPadding(context),
          ),
          children: [
            _buildSettingItem(
              context: context,
              icon: Icons.api,
              title: '接口配置',
              subtitle: '管理视频源接口',
              onTap: () => Get.to(() => const SiteConfigPage()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.folder_open,
              title: '手动源管理',
              subtitle: 't4 / py / dr2 / dr3 / cat / xbpq / xyq / html 本地源',
              onTap: () => Get.toNamed(AppPages.manualSource),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.live_tv,
              title: '直播配置',
              subtitle: '管理直播源配置（TVBox格式）',
              onTap: () => Get.to(() => const LiveConfigPage()),
            ),
            const SizedBox(height: 8),
            if (Platform.isWindows ||
                Platform.isAndroid ||
                Platform.isMacOS) ...[
              _buildSettingItem(
                context: context,
                icon: Icons.extension_outlined,
                title: '插件中心',
                subtitle: '市场 / 插件 / 服务管理',
                onTap: () => Get.toNamed(AppPages.pluginCenter),
              ),
              const SizedBox(height: 8),
            ],
            if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) ...[
              _buildSettingItem(
                context: context,
                icon: Icons.cloud_outlined,
                title: '网盘设置',
                subtitle: '网盘推送、下载与跨盘任务设置',
                onTap: () => Get.toNamed(AppPages.cloudSettings),
              ),
              const SizedBox(height: 8),
            ],
            if (Platform.isWindows || Platform.isAndroid) ...[
              _buildSettingItem(
                context: context,
                icon: Icons.code,
                title: 'Python 爬虫源',
                subtitle: '管理本地 py 源文件',
                onTap: () => Get.toNamed(AppPages.pySource),
              ),
              const SizedBox(height: 8),
            ],
            if (Platform.isWindows || Platform.isAndroid) ...[
              _buildSettingItem(
                context: context,
                icon: Icons.terminal,
                title: 'PHP-T4 本地服务',
                subtitle: '管理 PHP-T4 源文件并启动本地服务',
                onTap: () => Get.toNamed(AppPages.phpT4),
              ),
              const SizedBox(height: 8),
            ],
            _buildSettingItem(
              context: context,
              icon: Icons.video_settings_outlined,
              title: '播放设置',
              subtitle: '播放请求头策略、播放器行为',
              onTap: () => Get.to(() => const PlaySettingPage()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.tune_outlined,
              title: '音视频设置',
              subtitle: '硬解、缓冲大小/时长、自动同步',
              onTap: () => Get.to(() => const AvSettingPage()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.palette_outlined,
              title: '外观设置',
              subtitle: '主题模式、应用主题',
              onTap: () => Get.to(() => const StyleSetting()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.closed_caption_outlined,
              title: '弹幕API配置',
              subtitle: '管理LogVar弹幕服务器地址，自动匹配弹幕',
              // onTap: () => Get.toNamed(AppPages.danmakuConfig),
              onTap: () => Get.to(() => const DanmakuConfigPage()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.color_lens_outlined,
              title: '弹幕颜色设置',
              subtitle: '管理随机彩色 / 渐变基色的取色盘',
              onTap: () => Get.toNamed(AppPages.danmakuColor),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.subtitles_outlined,
              title: '字幕网站',
              subtitle: '配置 SubHD、射手网、OpenSubtitles 字幕源',
              onTap: () => Get.toNamed(AppPages.subtitleSite),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.movie_creation_outlined,
              title: 'TMDB 配置',
              subtitle: '配置 TMDB API 访问与代理',
              onTap: () => Get.to(() => const TmdbConfigPage()),
            ),
            const SizedBox(height: 8),
            if (Platform.isAndroid) ...[
              _buildSettingItem(
                context: context,
                icon: Icons.smart_toy_outlined,
                title: 'AI 助手',
                subtitle: '配置模型接口，打开 AI 对话界面',
                onTap: () => Get.toNamed(AppPages.aiConfig),
              ),
              const SizedBox(height: 8),
            ],
            _buildSettingItem(
              context: context,
              icon: Icons.explore_outlined,
              title: '浏览器设置',
              subtitle: '搜索引擎、桌面版网站、起始页与浏览数据',
              onTap: () => Get.toNamed(AppPages.browserSetting),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.security_rounded,
              title: '隐私与安全',
              subtitle: '启动手势密码、修改与关闭',
              onTap: () => Get.toNamed(AppPages.privacySecurity),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.cloud_sync_outlined,
              title: 'WebDAV 设置',
              subtitle: '备份/恢复设置到 WebDAV 服务器',
              onTap: () => Get.toNamed(AppPages.webdav),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.folder_special_outlined,
              title: '缓存管理',
              subtitle: '查看和管理已缓存的视频',
              onTap: () => Get.toNamed(AppPages.cacheManager),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.storage_rounded,
              title: '存储空间与下载目录',
              subtitle: '查看离线缓存占用并迁移下载保存位置',
              onTap: () => Get.toNamed(AppPages.storageManagement),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.wifi,
              title: 'WiFi 互传',
              subtitle: '通过 WiFi 传输文件到本机',
              onTap: () => Get.toNamed('/transfer'),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.send_outlined,
              title: '手机推送',
              subtitle: '手机扫码后推送视频链接到本机播放',
              onTap: () => Get.toNamed(AppPages.phonePush),
            ),
            const SizedBox(height: 8),
            // _buildSettingItem(
            //   context: context,
            //   icon: Icons.delete_outline,
            //   title: '清除缓存',
            //   subtitle: '清理本地临时文件',
            //   onTap: () {
            //     SmartDialog.showToast('缓存已清除');
            //   },
            // ),
            // const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.more_horiz,
              title: '其它设置',
              subtitle: '高级功能与调试选项',
              onTap: () => Get.to(() => const ExtraSettingPage()),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.description_outlined,
              title: '免责声明',
              subtitle: '使用前请阅读完整条款',
              onTap: () => Get.toNamed(AppPages.disclaimer),
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              context: context,
              icon: Icons.info_outline,
              title: '关于与日志',
              subtitle: '应用版本信息与调试日志',
              onTap: () => Get.toNamed(AppPages.about), // 跳转到关于页面
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final titleStyle = SettingTextStyles.itemTitle(theme);
    final subtitleStyle = SettingTextStyles.itemDescription(theme);

    // 使用 Material 包裹，修复 ListTile 涟漪效果
    return Material(
      color: Colors.transparent,
      borderRadius: Style.mdRadius,
      child: InkWell(
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: Style.mdRadius,
            boxShadow: [
              BoxShadow(
                color: theme.shadowColor.withValues(alpha: 0.08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.2,
                  ),
                  borderRadius: Style.mdRadius,
                ),
                child: Icon(icon, color: theme.colorScheme.primary, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: titleStyle,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        subtitle,
                        style: subtitleStyle,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: theme.colorScheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}
