import 'package:flutter/material.dart';
import 'package:yuanying/modules/browser/widgets/browser_metrics.dart';

/// Shared browser bottom-sheet shell, aligned with the project's rounded
/// surfaces while keeping the source browser's compact visual density.
Future<T?> showAppSheetBox<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool showDragHandle = true,
  double maxHeightFactor = 0.68,
}) {
  final media = MediaQuery.of(context);
  final keyboard = media.viewInsets.bottom;
  final desiredHeight = media.size.height * maxHeightFactor;
  final availableHeight = media.size.height - keyboard - 24;
  final maxHeight = desiredHeight < availableHeight
      ? desiredHeight
      : availableHeight;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    constraints: BoxConstraints(
      maxWidth: 560,
      maxHeight: maxHeight.clamp(0.0, media.size.height),
    ),
    backgroundColor:
        backgroundColor ??
        Theme.of(context).bottomSheetTheme.backgroundColor ??
        Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.r4)),
    ),
    builder: (sheetContext) => Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDragHandle) const BrowserSheetDragHandle(),
          Flexible(child: builder(sheetContext)),
        ],
      ),
    ),
  );
}

/// Browser sheet handle, matching the home page's custom bottom sheets.
class BrowserSheetDragHandle extends StatelessWidget {
  const BrowserSheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('browser_sheet_drag_handle'),
      margin: const EdgeInsets.only(top: 12),
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: colorScheme.outline.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

Widget sheetScrollBody(BuildContext context, Widget child) {
  return ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
    ),
    child: SingleChildScrollView(child: child),
  );
}
