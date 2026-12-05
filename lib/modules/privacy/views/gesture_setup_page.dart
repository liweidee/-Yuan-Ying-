import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yuanying/modules/privacy/controllers/gesture_lock_controller.dart';
import 'package:yuanying/modules/privacy/widgets/gesture_page_layout.dart';

class GestureSetupPage extends StatefulWidget {
  const GestureSetupPage({
    super.key,
    required this.controller,
    this.verifyCurrentPattern = false,
  });

  final GestureLockController controller;
  final bool verifyCurrentPattern;

  @override
  State<GestureSetupPage> createState() => _GestureSetupPageState();
}

class _GestureSetupPageState extends State<GestureSetupPage> {
  int _step = 0;
  List<int>? _firstPattern;
  bool _isError = false;
  bool _saving = false;
  String _hint = '';
  Timer? _resetTimer;

  bool get _verifyCurrent => _step == 0;

  @override
  void initState() {
    super.initState();
    _step = widget.verifyCurrentPattern && widget.controller.hasPattern.value
        ? 0
        : 1;
    _hint = _hintForStep();
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  String _hintForStep() {
    return switch (_step) {
      0 => '请先验证当前手势',
      1 => '绘制解锁图案（至少连接 4 个点）',
      _ => '再次绘制图案以确认',
    };
  }

  void _handlePattern(List<int> pattern) {
    if (_isError || _saving) return;
    if (pattern.length < 4) {
      _showError('至少连接 4 个点，请重新绘制');
      return;
    }

    if (_verifyCurrent) {
      if (!widget.controller.verifyPattern(pattern)) {
        _showError('当前手势不正确');
        return;
      }
      HapticFeedback.lightImpact();
      setState(() {
        _step = 1;
        _hint = _hintForStep();
      });
      return;
    }

    if (_step == 1) {
      _firstPattern = List<int>.unmodifiable(pattern);
      HapticFeedback.lightImpact();
      setState(() {
        _step = 2;
        _hint = _hintForStep();
      });
      return;
    }

    if (!_patternsMatch(_firstPattern!, pattern)) {
      _firstPattern = null;
      _step = 1;
      _showError('两次图案不一致，请重新绘制');
      return;
    }
    unawaited(_savePattern(pattern));
  }

  Future<void> _savePattern(List<int> pattern) async {
    setState(() => _saving = true);
    try {
      await widget.controller.savePattern(pattern);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      _saving = false;
      _showError('保存手势失败，请重试');
    }
  }

  void _showError(String message) {
    HapticFeedback.heavyImpact();
    setState(() {
      _isError = true;
      _hint = message;
    });
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _isError = false;
        _hint = _hintForStep();
      });
    });
  }

  bool _patternsMatch(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }

  void _resetDrawing() {
    setState(() {
      _step = 1;
      _firstPattern = null;
      _isError = false;
      _hint = _hintForStep();
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      0 => '验证当前手势',
      1 => '设置手势密码',
      _ => '确认手势密码',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: GesturePageLayout(
          title: title,
          hint: _hint,
          isError: _isError,
          onComplete: _handlePattern,
          footer: '手势密码仅保存在本机。请牢记图案，忘记后只能清除应用数据。',
          patternKey: ValueKey<int>(_step),
          action: _step == 2
              ? TextButton(
                  onPressed: _saving ? null : _resetDrawing,
                  child: const Text('重新绘制'),
                )
              : null,
        ),
      ),
    );
  }
}
