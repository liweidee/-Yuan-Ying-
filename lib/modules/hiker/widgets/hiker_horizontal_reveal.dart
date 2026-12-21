import 'package:flutter/widgets.dart';

const double kHikerHorizontalRevealPadding = 12;

/// 将横向滚动容器中的目标完整滚入视口，优先居中并在两侧保留安全边距。
///
/// 目标已经完整可见时不做任何滚动，避免点击相邻 Tab 时列表出现无意义位移。
Future<void> revealHikerHorizontalTarget({
  required BuildContext targetContext,
  double padding = kHikerHorizontalRevealPadding,
  Duration duration = const Duration(milliseconds: 180),
  Curve curve = Curves.easeOut,
}) async {
  final scrollable = Scrollable.maybeOf(targetContext);
  if (scrollable == null) return;
  final position = scrollable.position;
  if (!position.hasViewportDimension || !position.hasContentDimensions) return;

  final targetBox = targetContext.findRenderObject();
  final viewportBox = scrollable.context.findRenderObject();
  if (targetBox is! RenderBox ||
      viewportBox is! RenderBox ||
      !targetBox.hasSize ||
      !viewportBox.hasSize ||
      viewportBox.size.width <= 0) {
    return;
  }

  final left = targetBox.localToGlobal(Offset.zero, ancestor: viewportBox).dx;
  final right = targetBox
      .localToGlobal(Offset(targetBox.size.width, 0), ancestor: viewportBox)
      .dx;
  final viewportWidth = viewportBox.size.width;
  if (left >= padding && right <= viewportWidth - padding) return;

  final desiredOffset =
      position.pixels + (left + right) / 2 - viewportWidth / 2;
  final nextOffset = desiredOffset
      .clamp(position.minScrollExtent, position.maxScrollExtent)
      .toDouble();
  if ((nextOffset - position.pixels).abs() < 0.5) return;
  await position.animateTo(nextOffset, duration: duration, curve: curve);
}
