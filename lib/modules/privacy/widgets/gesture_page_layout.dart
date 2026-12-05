import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_lock_view.dart';

class GesturePageLayout extends StatelessWidget {
  const GesturePageLayout({
    super.key,
    required this.title,
    required this.hint,
    required this.isError,
    required this.onComplete,
    required this.footer,
    this.action,
    this.patternKey,
  });

  final String title;
  final String hint;
  final bool isError;
  final ValueChanged<List<int>> onComplete;
  final String footer;
  final Widget? action;
  final Key? patternKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth - 48
            : 300.0;
        final dimension = math
            .min(300.0, math.max(0, availableWidth))
            .toDouble();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 44),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.48,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.gesture_rounded,
                    color: theme.colorScheme.primary,
                    size: 31,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Text(
                    hint,
                    key: ValueKey<String>(hint),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isError
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: isError ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                PatternLockView(
                  key: patternKey,
                  isError: isError,
                  maxDimension: dimension,
                  onComplete: onComplete,
                ),
                if (action != null) ...<Widget>[
                  const SizedBox(height: 12),
                  action!,
                ],
                const SizedBox(height: 20),
                Text(
                  footer,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
