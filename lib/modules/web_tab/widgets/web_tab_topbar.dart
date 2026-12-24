import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/adaptive_top_bar_surface.dart';
import 'package:yuanying/common/widgets/marquee.dart';

class WebTabTopBar extends StatelessWidget {
  final String sourceName;
  final String pageTitle;
  final String pageUrl;
  final bool isLoading;
  final double progress;
  final VoidCallback onSwitchSource;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback onReload;
  final VoidCallback onFullscreen;
  final VoidCallback onMenu;
  final bool wallpaperActive;

  const WebTabTopBar({
    super.key,
    required this.sourceName,
    required this.pageTitle,
    required this.pageUrl,
    required this.isLoading,
    required this.progress,
    required this.onSwitchSource,
    this.onBack,
    this.onForward,
    required this.onReload,
    required this.onFullscreen,
    required this.onMenu,
    this.wallpaperActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        isLoading
            ? LinearProgressIndicator(
                value: progress > 0 ? progress : null,
                minHeight: 2,
                backgroundColor: Colors.transparent,
              )
            : const SizedBox(height: 2),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onSwitchSource,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.language,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 18,
                              child: MarqueeText(
                                key: ValueKey(sourceName),
                                sourceName,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                                velocity: 20,
                                spacing: 28,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              pageTitle.isNotEmpty
                                  ? pageTitle
                                  : (pageUrl.isNotEmpty ? pageUrl : '—'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSurface.withValues(alpha: 0.55),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _btn(Icons.chevron_left, '后退', onBack),
            _btn(Icons.chevron_right, '前进', onForward),
            _btn(Icons.refresh, '刷新', onReload),
            _btn(Icons.fullscreen, '进入全屏', onFullscreen),
            _btn(Icons.apps, '页面菜单', onMenu),
          ],
        ),
      ],
    );

    return AdaptiveTopBarSurface(
      wallpaperActive: wallpaperActive,
      child: content,
    );
  }

  Widget _btn(IconData icon, String tooltip, VoidCallback? onTap) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      onPressed: onTap,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      visualDensity: VisualDensity.compact,
    );
  }
}
