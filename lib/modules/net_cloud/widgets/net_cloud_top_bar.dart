import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'package:yuanying/modules/net_cloud/widgets/net_cloud_top_bar_title.dart';

/// 网盘主 Tab 顶栏。
///
/// iOS 参考 Web/小程序顶栏的 52dp 内容高度，状态栏安全区只计算一次；其他平台
/// 保持源影原来的宽松工具栏布局。
class NetCloudTopBar extends StatelessWidget {
  const NetCloudTopBar({
    super.key,
    required this.wallpaperActive,
    required this.onParseShare,
    required this.onOpenTransfers,
    required this.onOpenFavorites,
  });

  final bool wallpaperActive;
  final VoidCallback onParseShare;
  final VoidCallback onOpenTransfers;
  final VoidCallback onOpenFavorites;

  static const double iosToolbarHeight = 52;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = wallpaperActive
        ? Colors.transparent
        : theme.colorScheme.surface;
    final top = MediaQuery.paddingOf(context).top;
    final compact = defaultTargetPlatform == TargetPlatform.iOS;

    if (!compact) {
      return Container(
        key: const ValueKey('net-cloud-top-bar'),
        color: color,
        padding: EdgeInsets.fromLTRB(16, top + 12, 12, 12),
        child: Row(
          children: [
            const Expanded(child: NetCloudTopBarTitle('网盘')),
            IconButton(
              onPressed: onParseShare,
              icon: const Icon(Icons.link, semanticLabel: '文件解析'),
            ),
            IconButton(
              onPressed: onOpenTransfers,
              icon: const Icon(
                Icons.download_outlined,
                semanticLabel: '网盘传输',
              ),
            ),
            IconButton(
              onPressed: onOpenFavorites,
              icon: const Icon(
                Icons.favorite_border_rounded,
                semanticLabel: '网盘收藏',
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('net-cloud-top-bar'),
      color: color,
      padding: EdgeInsets.only(top: top),
      child: SizedBox(
        height: iosToolbarHeight,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            children: [
              const Expanded(child: NetCloudTopBarTitle('网盘')),
              _iosAction(
                icon: Icons.link,
                semanticLabel: '文件解析',
                onPressed: onParseShare,
              ),
              _iosAction(
                icon: Icons.download_outlined,
                semanticLabel: '网盘传输',
                onPressed: onOpenTransfers,
              ),
              _iosAction(
                icon: Icons.favorite_border_rounded,
                semanticLabel: '网盘收藏',
                onPressed: onOpenFavorites,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iosAction({
    required IconData icon,
    required String semanticLabel,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 42),
      iconSize: 20,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, semanticLabel: semanticLabel),
    );
  }
}
