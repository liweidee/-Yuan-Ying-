import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/widgets/pattern_lock_view.dart';

class GestureLockPage extends StatefulWidget {
  const GestureLockPage({
    super.key,
    required this.controller,
  });

  final GestureLockController controller;

  @override
  State<GestureLockPage> createState() => _GestureLockPageState();
}

class _GestureLockPageState extends State<GestureLockPage> {
  static const String _defaultHint = '请绘制手势图案解锁';

  bool _isError = false;
  String _hint = _defaultHint;
  int _failedAttempts = 0;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _handlePattern(List<int> pattern) {
    if (_isError) return;
    if (pattern.length < 4) {
      _showError('至少连接 4 个点，请重新绘制');
      return;
    }
    if (widget.controller.verifyPattern(pattern)) {
      HapticFeedback.mediumImpact();
      return;
    }
    _failedAttempts++;
    _showError('手势密码错误，已失败 $_failedAttempts 次');
  }

  void _showError(String message) {
    HapticFeedback.heavyImpact();
    setState(() {
      _isError = true;
      _hint = message;
    });
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {
        _isError = false;
        _hint = _defaultHint;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colorScheme.surface.withValues(alpha: 1),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final widthLimit = math.max(0, constraints.maxWidth - 48);
              final heightLimit = math.max(0, constraints.maxHeight - 250);
              final dimension = math
                  .min(300.0, math.min(widthLimit, heightLimit))
                  .toDouble();
              return Column(
                children: <Widget>[
                  const Spacer(flex: 2),
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.lock_outline_rounded,
                      color: colorScheme.primary,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '源影 隐私保护',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      _hint,
                      key: ValueKey<String>(_hint),
                      style: TextStyle(
                        fontSize: 14,
                        color: _isError
                            ? colorScheme.error
                            : colorScheme.onSurfaceVariant,
                        fontWeight: _isError
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                  const Spacer(flex: 3),
                  PatternLockView(
                    isError: _isError,
                    maxDimension: dimension,
                    onComplete: _handlePattern,
                  ),
                  const Spacer(flex: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Text(
                      '应用冷启动时自动守护',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.outline,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
