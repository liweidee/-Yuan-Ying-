import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/web_tab/widgets/web_tab_link_card.dart';
import 'package:yuanying/modules/music/services/direct_music_playback.dart';
import 'package:yuanying/modules/pan_drive/pan_cloud_entry.dart';
import 'package:yuanying/services/media/web_media_link_utils.dart';
import 'package:yuanying/services/media_proxy/media_proxy_backend.dart';
import 'package:yuanying/services/proxy/proxy_contract.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/t4/services/source_manager.dart';

/// 通用 WebView 与 Web Tab 共用的右下角资源按钮样式。
class WebResourceFabButton extends StatelessWidget {
  const WebResourceFabButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class WebResourceFabGroup extends StatelessWidget {
  const WebResourceFabGroup({
    super.key,
    this.sniffedCount = 0,
    this.cloudCount = 0,
    required this.onSniffed,
    required this.onCloud,
    this.trailing = const <Widget>[],
  });

  final int sniffedCount;
  final int cloudCount;
  final VoidCallback onSniffed;
  final VoidCallback onCloud;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final buttons = <Widget>[
      if (sniffedCount > 0)
        WebResourceFabButton(
          icon: Icons.play_circle_fill_rounded,
          tooltip: '嗅探到 $sniffedCount 个视频',
          onTap: onSniffed,
        ),
      if (cloudCount > 0)
        WebResourceFabButton(
          icon: Icons.cloud_outlined,
          tooltip: '网盘链接（$cloudCount）',
          onTap: onCloud,
        ),
      ...trailing,
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var index = 0; index < buttons.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          buttons[index],
        ],
      ],
    );
  }
}

Future<void> _copyResourceText(String text, String message) async {
  if (text.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: text));
  SmartDialog.showToast(message);
}

String detectWebCloudType(String url) {
  if (url.contains('pan.quark.cn')) return '夸克网盘';
  if (url.contains('pan.baidu.com')) return '百度网盘';
  if (url.contains('pan.xunlei.com')) return '迅雷云盘';
  if (url.contains('aliyundrive.com') || url.contains('alipan.com')) {
    return '阿里云盘';
  }
  if (url.contains('115.com')) return '115 网盘';
  if (url.contains('123pan.com')) return '123 云盘';
  if (url.contains('cloud.189.cn')) return '天翼云盘';
  if (url.contains('drive.uc.cn')) return 'UC 网盘';
  return '';
}

/// 展示嗅探到的直链，返回用户选择播放的条目。
Future<Map<String, dynamic>?> showWebSniffedMediaSheet(
  BuildContext context,
  Iterable<Map<String, dynamic>> source, {
  VoidCallback? onClear,
}) {
  final videos = prioritizeSniffedMedia(source);
  if (videos.isEmpty) return Future<Map<String, dynamic>?>.value();
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => AdaptiveBottomSheetSize(
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Text(
                    '嗅探到 ${videos.length} 个直链',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '清空',
                    icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                    onPressed: () {
                      onClear?.call();
                      Navigator.pop(ctx);
                    },
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                shrinkWrap: true,
                itemCount: videos.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: Style.cardSpace),
                itemBuilder: (_, index) {
                  final video = videos[index];
                  final url = video['url']?.toString() ?? '';
                  final title = video['title']?.toString().trim() ?? '';
                  final type = detectWebMediaType(url);
                  return WebTabLinkCard(
                    icon: Icons.play_circle_outline,
                    title: title.isEmpty ? '直链资源' : title,
                    url: url,
                    badge: type,
                    meta: [type == 'ts' ? 'HLS 分片' : '可推送播放'],
                    actions: [
                      WebTabLinkCardAction(
                        icon: Icons.copy_all_outlined,
                        tooltip: '复制直链',
                        onPressed: () => _copyResourceText(url, '直链已复制'),
                      ),
                      WebTabLinkCardAction(
                        tooltip: '播放',
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, video),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 展示检测到的网盘链接，返回用户选择推送的条目。
Future<Map<String, dynamic>?> showWebCloudLinksSheet(
  BuildContext context,
  List<Map<String, dynamic>> links,
) {
  if (links.isEmpty) return Future<Map<String, dynamic>?>.value();
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => AdaptiveBottomSheetSize(
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Text(
                    '网盘链接 (${links.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                shrinkWrap: true,
                itemCount: links.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: Style.cardSpace),
                itemBuilder: (_, index) {
                  final link = links[index];
                  final url = link['url']?.toString() ?? '';
                  final code = link['extractCode']?.toString() ?? '';
                  final title =
                      (link['title'] ?? link['label'])?.toString().trim() ?? '';
                  final type = detectWebCloudType(url);
                  return WebTabLinkCard(
                    icon: Icons.cloud_outlined,
                    title: title.isNotEmpty
                        ? title
                        : (type.isNotEmpty ? type : '网盘链接'),
                    url: url,
                    badge: type.isNotEmpty ? type : '网盘',
                    meta: [
                      if (code.isNotEmpty) '提取码：$code',
                      '可推送到详情页',
                    ],
                    actions: [
                      WebTabLinkCardAction(
                        icon: Icons.copy_all_outlined,
                        tooltip: '复制链接',
                        onPressed: () => _copyResourceText(url, '网盘链接已复制'),
                      ),
                      if (code.isNotEmpty)
                        WebTabLinkCardAction(
                          icon: Icons.password_outlined,
                          tooltip: '复制提取码',
                          onPressed: () => _copyResourceText(code, '提取码已复制'),
                        ),
                      WebTabLinkCardAction(
                        tooltip: '推送',
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, link),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 将嗅探到的直链直接交给播放器，请求头随本次播放头传递，不提前生成代理。
Future<void> playWebSniffedMedia(
  BuildContext context,
  Map<String, dynamic> video, {
  String sourceName = '网页嗅探',
  String fallbackTitle = '网页播放',
}) async {
  final url = video['url']?.toString().trim() ?? '';
  if (url.isEmpty) return;
  final title = video['title']?.toString().trim().isNotEmpty == true
      ? video['title'].toString().trim()
      : fallbackTitle;
  final headers = normalizeWebRequestHeaders(video['headers']);
  if (isAudioWebMediaUrl(url)) {
    var audioUrl = url;
    var audioHeaders = headers;
    if (headers.isNotEmpty &&
        !ProxyContract.isMediaProxyUrl(url) &&
        const {'http', 'https'}.contains(Uri.tryParse(url)?.scheme)) {
      final backend = MediaProxyBackend.instance;
      await backend.start();
      audioUrl = ProxyContract.buildMediaProxyUrl(
        port: backend.port,
        targetUrl: url,
        headers: headers,
        auth: backend.auth,
      );
      audioHeaders = const <String, String>{};
    }
    DirectMusicPlayback.startFromArguments(<String, dynamic>{
      'vodId': 'web_sniff_audio_${DateTime.now().microsecondsSinceEpoch}',
      'pwd': '',
      'directTitle': title,
      'directPic': '',
      'sourceName': sourceName,
      'directPlaylist': [
        {'title': title, 'url': audioUrl, 'headers': audioHeaders},
      ],
      'directInitialIndex': 0,
    });
    SmartDialog.showToast('已开始播放，点击悬浮播放条进入播放器');
    return;
  }
  final detail = VideoDetail(
    vodId: 'web_sniff_${DateTime.now().millisecondsSinceEpoch}',
    vodName: title,
    vodPic: '',
    typeName: sourceName,
    playSources: [
      PlaySource(
        name: sourceName,
        episodes: [Episode(name: title, url: url)],
      ),
    ],
  );
  await Get.toNamed(
    AppPages.detail,
    arguments: {
      'isPush': true,
      'directUrl': url,
      'directTitle': title,
      'videoDetail': detail,
      if (headers.isNotEmpty) 'headers': headers,
      'sourceName': sourceName,
      'isDirectPushMode': true,
    },
  );
}

/// 把网盘链接交给现有 push_agent 详情页解析。
void pushWebCloudLink(Map<String, dynamic> link) {
  final url = link['url']?.toString().trim() ?? '';
  if (url.isEmpty) return;
  Future<void> openOnline() async {
    final pushAgent = Get.find<SourceManager>().pushAgentSite;
    if (pushAgent == null) {
      SmartDialog.showToast('请先在源配置中添加 push_agent 源');
      return;
    }
    final api = pushAgent['api']?.toString() ?? '';
    final pwd = Uri.tryParse(api)?.queryParameters['pwd'] ?? 'tinydust';
    Get.toNamed(
      AppPages.detail,
      arguments: {'vodId': url, 'pwd': pwd, 'site': pushAgent},
    );
  }

  final context = Get.context;
  if (context == null) {
    unawaited(openOnline());
    return;
  }
  unawaited(
    openPanCloudEntry(
      context: context,
      content: url,
      openOnline: openOnline,
    ).then((handled) async {
      if (!handled) await openOnline();
    }),
  );
}
