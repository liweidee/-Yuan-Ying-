import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 海阔 883 `ArticleListFragment` 的首页请求进度反馈。
///
/// 反编译源码在 `loading(true)` 且 `page == 1` 时启动
/// `progress_image_view1`，最终结果或错误触发 `loading(false)` 后停止。
/// 它位于小程序内容区顶部，与规则通过 `setPreResult` 提交的临时内容
/// （例如爱看剧场的 `Loading.gif`）是两条独立通道。
class HikerTopPageProgress extends StatefulWidget {
  const HikerTopPageProgress({super.key});

  static const Key progressKey = ValueKey('hiker-top-page-progress');

  @override
  State<HikerTopPageProgress> createState() => _HikerTopPageProgressState();
}

class _HikerTopPageProgressState extends State<HikerTopPageProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Semantics(
        label: '正在加载',
        child: Padding(
          key: HikerTopPageProgress.progressKey,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            width: double.infinity,
            height: 10,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => CustomPaint(
                painter: _HikerTopPageProgressPainter(_controller.value),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HikerTopPageProgressPainter extends CustomPainter {
  const _HikerTopPageProgressPainter(this.progress);

  final double progress;

  // 与海阔 883 res/drawable/_avd_progress_indeterminate_horizontal 一致：
  // 2dp 轨道 #b6d0c9（40% 透明度），两段 2dp #00a0e9 滑动指示条，
  // 周期 1500ms，宽度随行程变化。
  static const Color _trackColor = Color(0x66B6D0C9);
  static const Color _indicatorColor = Color(0xFF00A0E9);

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final track = Paint()
      ..color = _trackColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      track,
    );

    final indicator = Paint()
      ..color = _indicatorColor
      ..style = PaintingStyle.fill;

    // 与 Android VectorDrawable 的视口一致：两段指示条只能出现在轨道
    // 矩形内部，进入/离开时由左右边界裁剪，不能绘制到进度条容器外。
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, centerY - 1, size.width, 2));
    // rect1：较长的主动画段；rect2：相位略靠后的短尾段。
    _drawSegment(
      canvas,
      size,
      centerY,
      indicator,
      phase: progress,
      minimumScale: 0.10,
      maximumScale: 0.72,
    );
    _drawSegment(
      canvas,
      size,
      centerY,
      indicator,
      phase: (progress + 0.18) % 1,
      minimumScale: 0.10,
      maximumScale: 0.46,
    );
    canvas.restore();
  }

  void _drawSegment(
    Canvas canvas,
    Size size,
    double centerY,
    Paint paint, {
    required double phase,
    required double minimumScale,
    required double maximumScale,
  }) {
    final easedTravel = Curves.easeInOutCubic.transform(phase);
    final pulse = math.sin(math.pi * phase).clamp(0.0, 1.0);
    final scale = minimumScale + (maximumScale - minimumScale) * pulse;
    final segmentWidth = size.width * scale;
    final left = -segmentWidth + (size.width + segmentWidth) * easedTravel;
    canvas.drawRect(
      Rect.fromLTWH(left, centerY - 1, segmentWidth, 2),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _HikerTopPageProgressPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
