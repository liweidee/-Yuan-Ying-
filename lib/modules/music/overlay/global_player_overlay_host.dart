import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/marquee.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/modules/music/overlay/global_player_overlay_controller.dart';
import 'package:yuanying/modules/music/overlay/player_overlay_geometry.dart';
import 'package:yuanying/modules/music/widgets/player_list.dart';

/// 唯一全局播放控制：默认58dp唱片徽章，点击展开紧凑胶囊，拖动立即收起。
class GlobalPlayerOverlayHost extends StatefulWidget {
  const GlobalPlayerOverlayHost({super.key});
  @override
  State<GlobalPlayerOverlayHost> createState() => _State();
}

/// 将唯一播放覆盖层注册为 Navigator 的持久 OverlayEntry。
///
/// 入口在初始页面之后插入，后续推入的大屏播放页、视频页和模态路由都会
/// 自然绘制在它上方，不需要在路由切换时销毁胶囊语义子树。
class GlobalPlayerOverlayPortal extends StatefulWidget {
  const GlobalPlayerOverlayPortal({super.key});

  @override
  State<GlobalPlayerOverlayPortal> createState() =>
      _GlobalPlayerOverlayPortalState();
}

class _GlobalPlayerOverlayPortalState extends State<GlobalPlayerOverlayPortal> {
  OverlayEntry? _entry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final overlay = Get.key.currentState?.overlay;
      if (overlay == null) return;
      _entry = OverlayEntry(
        builder: (_) => const GlobalPlayerOverlayHost(),
      );
      overlay.insert(_entry!);
    });
  }

  @override
  void dispose() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _State extends State<GlobalPlayerOverlayHost> {
  static const orb = Size(58, 58);
  static const mobileBar = Size(344, 56);
  static const desktopBar = Size(392, 56);
  Offset? offset;
  Size? viewport;
  EdgeInsets? safe;
  bool dragging = false;
  bool expanded = false;

  Size expandedSize(Size viewport, EdgeInsets padding) {
    if (viewport.width > 600) return desktopBar;
    final available = viewport.width - padding.horizontal - 16;
    return Size(available.clamp(0, mobileBar.width).toDouble(), 56);
  }

  Size displaySize(Size viewport, EdgeInsets padding) =>
      expanded ? expandedSize(viewport, padding) : orb;

  PlayerOverlayGeometry geo(Size v, EdgeInsets s, Size z) =>
      PlayerOverlayGeometry(viewport: v, safePadding: s, overlaySize: z);

  void setExpanded(bool value, Size v) {
    if (expanded == value || offset == null) return;
    final s = safe ?? EdgeInsets.zero;
    final old = geo(v, s, displaySize(v, s));
    final current = old.clamp(offset!);
    final right = current.dx + old.overlaySize.width;
    final bottom = current.dy + old.overlaySize.height;
    final nextSize = value ? expandedSize(v, s) : orb;
    final next = geo(v, s, nextSize);
    setState(() {
      expanded = value;
      offset = next.clamp(
        Offset(right - nextSize.width, bottom - nextSize.height),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<GlobalPlayerOverlayController>() ||
        !Get.isRegistered<MusicPlayerController>()) {
      return const SizedBox.shrink();
    }
    final overlay = Get.find<GlobalPlayerOverlayController>();
    final music = Get.find<MusicPlayerController>();
    final media = MediaQuery.of(context);
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final v = Size(constraints.maxWidth, constraints.maxHeight);
          final z = displaySize(v, media.viewPadding);
          final g = geo(v, media.viewPadding, z);
          if (offset == null) {
            offset = overlay.hasSavedPosition
                ? g.fromNormalized(overlay.savedX, overlay.savedY)
                : g.defaultOffset;
          } else if (viewport != v || safe != media.viewPadding) {
            final prev = geo(
              viewport ?? v,
              safe ?? media.viewPadding,
              displaySize(viewport ?? v, safe ?? media.viewPadding),
            );
            final n = prev.normalize(offset!);
            offset = g.fromNormalized(n.dx, n.dy);
          }
          viewport = v;
          safe = media.viewPadding;
          offset = g.clamp(offset!);
          return Obx(() {
            final hasSong = music.currentEpisode != null;
            final hidden =
                !hasSong ||
                overlay.hiddenForRoute.value ||
                overlay.exclusiveScopeCount.value > 0 ||
                overlay.isLiveTabActive ||
                media.viewInsets.bottom > 0.1;
            music.positionTick.value; // 进度响应式更新
            return Stack(
              children: [
                Positioned(
                  left: offset!.dx,
                  top: offset!.dy,
                  width: z.width,
                  height: z.height,
                  // 保持胶囊与 MarqueeText 挂载；路由暂时覆盖时只透明并禁
                  // 命中，避免在全屏页切换瞬间销毁语义子树。
                  // 全局覆盖层永久退出 Windows AXTree。播放控制的无障碍操作
                  // 由大屏播放页与系统媒体控制提供，避免覆盖层节点与 Navigator
                  // 路由节点在 Flutter Windows 无障碍桥中发生生命周期竞态。
                  child: ExcludeSemantics(
                    key: const ValueKey('global-player-semantic-root'),
                    child: IgnorePointer(
                      ignoring: hidden,
                      child: Opacity(
                        opacity: hidden ? 0 : 1,
                        child: _gestureDrag(music, overlay, g, v, z),
                      ),
                    ),
                  ),
                ),
              ],
            );
          });
        },
      ),
    );
  }

  Widget _gestureDrag(
    MusicPlayerController music,
    GlobalPlayerOverlayController overlay,
    PlayerOverlayGeometry g,
    Size v,
    Size z,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) {
        setState(() => dragging = true);
      },
      onPanUpdate: (_) {},
      onPanEnd: (_) {},
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerMove: (event) {
          if (!dragging) return;
          setState(() => offset = g.clamp(offset! + event.delta));
        },
        onPointerUp: (_) {
          if (!dragging) return;
          final snapped = g.snapHorizontally(offset!);
          if (expanded) {
            // 拖动中保持展开胶囊，松手后围绕释放点中心收束为圆形徽章。
            final releaseCenter = snapped + Offset(z.width / 2, z.height / 2);
            final orbGeometry = geo(v, safe ?? EdgeInsets.zero, orb);
            final orbOffset = orbGeometry.snapHorizontally(
              orbGeometry.centeredAt(releaseCenter),
            );
            final n = orbGeometry.normalize(orbOffset);
            setState(() {
              offset = orbOffset;
              expanded = false;
              dragging = false;
            });
            overlay.savePosition(n.dx, n.dy);
            return;
          }
          final n = g.normalize(snapped);
          setState(() {
            offset = snapped;
            dragging = false;
          });
          overlay.savePosition(n.dx, n.dy);
        },
        onPointerCancel: (_) => setState(() => dragging = false),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 120),
          scale: dragging ? 1.05 : 1,
          // 不做时间驱动自动收起；仅用户点击收起、拖动或关闭时改变形态。
          // 直接条件构建也避免 AnimatedSwitcher 用旧58dp约束布局展开胶囊。
          child: expanded
              ? _bar(
                  context,
                  music,
                  z,
                  onCollapse: () => setExpanded(false, v),
                  key: const ValueKey('open'),
                )
              : _orb(context, music, v, key: const ValueKey('orb')),
        ),
      ),
    );
  }

  Widget _orb(
    BuildContext context,
    MusicPlayerController c,
    Size v, {
    Key? key,
  }) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: () => setExpanded(true, v),
      child: SizedBox.square(
        dimension: 58,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: 58,
              child: CircularProgressIndicator(
                value: progress(c),
                strokeWidth: 3,
                backgroundColor: colors.onSurface.withValues(alpha: .16),
                color: colors.primary,
              ),
            ),
            ClipOval(
              child: SizedBox.square(dimension: 48, child: cover(c, colors)),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 2),
                ),
                child: Icon(
                  c.playing.value
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 13,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    MusicPlayerController c,
    Size z, {
    required VoidCallback onCollapse,
    Key? key,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: key,
      color: colors.surface.withValues(alpha: .985),
      elevation: dragging ? 14 : 8,
      shadowColor: Colors.black.withValues(alpha: .28),
      shape: StadiumBorder(
        side: BorderSide(color: colors.primary.withValues(alpha: .16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            // 左右留白一致，关闭按钮贴近右侧弧线。
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Get.toNamed(AppPages.musicPlayer),
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onCollapse,
                          child: _Grip(color: colors.outline),
                        ),
                        const SizedBox(width: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: SizedBox.square(
                            dimension: 36,
                            child: cover(c, colors),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (_, box) {
                              final showArtist = box.maxWidth >= 64;
                              return Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  MarqueeText(
                                    c.currentSongName,
                                    velocity: 25,
                                    spacing: 30,
                                    style: TextStyle(
                                      color: colors.onSurface,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (showArtist)
                                    Text(
                                      c.author.value.isEmpty
                                          ? '正在播放'
                                          : c.author.value,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 10,
                                      ),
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
                _btn(
                  '上一首',
                  Icons.skip_previous_rounded,
                  c.canPlayPrevious ? c.playPrev : null,
                  colors.onSurfaceVariant,
                ),
                _btn(
                  c.playing.value ? '暂停' : '播放',
                  c.playing.value
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  c.playing.value ? c.pause : c.togglePlay,
                  colors.onPrimary,
                  background: colors.primary,
                ),
                _btn(
                  '下一首',
                  Icons.skip_next_rounded,
                  c.canPlayNext ? c.playNext : null,
                  colors.onSurfaceVariant,
                ),
                _btn(
                  '播放列表',
                  Icons.queue_music_rounded,
                  _showQueue,
                  colors.onSurfaceVariant,
                ),
                _btn(
                  '关闭',
                  Icons.close_rounded,
                  c.dismissPlayback,
                  colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                value: progress(c),
                backgroundColor: colors.onSurface.withValues(alpha: .08),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _btn(
    String tip,
    IconData icon,
    VoidCallback? tap,
    Color color, {
    Color? background,
  }) {
    return SizedBox.square(
      dimension: 36,
      child: IconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        style: IconButton.styleFrom(
          backgroundColor: background,
          disabledForegroundColor: color.withValues(alpha: .3),
        ),
        iconSize: 20,
        color: color,
        onPressed: tap,
        icon: Icon(icon),
      ),
    );
  }

  Widget cover(MusicPlayerController c, ColorScheme colors) {
    if (c.coverUrl.value.isEmpty) {
      return ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Icon(Icons.music_note_rounded, color: colors.outline, size: 20),
      );
    }
    return Image.network(
      c.coverUrl.value,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Icon(Icons.music_note_rounded, color: colors.outline, size: 20),
      ),
    );
  }

  double progress(MusicPlayerController c) {
    final total = c.duration.inMilliseconds;
    return total <= 0
        ? 0
        : (c.position.inMilliseconds / total).clamp(0, 1).toDouble();
  }

  void _showQueue() {
    final ctx = Get.key.currentState?.overlay?.context;
    if (ctx == null) return;
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      builder: (_) => const PlayerList(),
    );
  }
}

class _Grip extends StatelessWidget {
  const _Grip({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 7,
    height: 22,
    child: Wrap(
      spacing: 3,
      runSpacing: 4,
      children: List.generate(
        6,
        (_) => Container(
          width: 2,
          height: 2,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .42),
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}
