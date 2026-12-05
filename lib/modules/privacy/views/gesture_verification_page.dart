import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/widgets/gesture_page_layout.dart';

class GestureVerificationPage extends StatefulWidget {
  const GestureVerificationPage({
    super.key,
    required this.controller,
    required this.title,
    this.reason = '请绘制当前手势以继续',
  });

  final GestureLockController controller;
  final String title;
  final String reason;

  @override
  State<GestureVerificationPage> createState() =>
      _GestureVerificationPageState();
}

class _GestureVerificationPageState extends State<GestureVerificationPage> {
  bool _isError = false;
  String _hint = '';
  Timer? _resetTimer;

  @override
  void initState() {
    super.initState();
    _hint = widget.reason;
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _handlePattern(List<int> pattern) {
    if (_isError) return;
    if (pattern.length >= 4 && widget.controller.verifyPattern(pattern)) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _isError = true;
      _hint = '手势密码错误，请重试';
    });
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _isError = false;
        _hint = widget.reason;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: GesturePageLayout(
          title: '验证当前手势',
          hint: _hint,
          isError: _isError,
          onComplete: _handlePattern,
          footer: '验证通过后才会执行本次操作。',
        ),
      ),
    );
  }
}
