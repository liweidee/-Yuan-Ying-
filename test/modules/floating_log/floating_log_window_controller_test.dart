import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/floating_log/controllers/floating_log_window_controller.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_entry.dart';

void main() {
  group('FloatingLogWindowController', () {
    const screen = Size(393, 852);
    const padding = EdgeInsets.only(top: 47, bottom: 34);

    test('四档形态均落在安全区内', () {
      for (final preset in [
        FloatingLogPreset.mini,
        FloatingLogPreset.half,
        FloatingLogPreset.large,
        FloatingLogPreset.full,
      ]) {
        final rect = FloatingLogWindowController.presetRect(
          preset,
          screen,
          padding,
        );
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.top, greaterThanOrEqualTo(padding.top));
        expect(rect.right, lessThanOrEqualTo(screen.width));
        expect(rect.bottom, lessThanOrEqualTo(screen.height - padding.bottom));
      }
    });

    test('越界矩形夹回最小尺寸和可视区域', () {
      final rect = FloatingLogWindowController.clampRect(
        const Rect.fromLTWH(-100, -100, 10, 10),
        screen,
        padding,
      );
      expect(rect.width, FloatingLogWindowController.minSize.width);
      expect(rect.height, FloatingLogWindowController.minSize.height);
      expect(
        rect.left,
        greaterThanOrEqualTo(
          padding.left + FloatingLogWindowController.sideMarginForTest,
        ),
      );
      expect(rect.top, greaterThanOrEqualTo(padding.top + 8));
    });

    test('实时日志按级别、来源和关键字叠加过滤', () {
      final controller = FloatingLogWindowController()
        ..levelMask = RuntimeLogLevel.warn.mask | RuntimeLogLevel.error.mask
        ..runtimeSource = 'player'
        ..query = 'timeout';
      final records = [
        RuntimeLogEntry(
          seq: 1,
          timestamp: DateTime.now(),
          level: RuntimeLogLevel.info,
          source: 'player',
          message: 'timeout info',
        ),
        RuntimeLogEntry(
          seq: 2,
          timestamp: DateTime.now(),
          level: RuntimeLogLevel.error,
          source: 'player',
          message: 'timeout error',
        ),
        RuntimeLogEntry(
          seq: 3,
          timestamp: DateTime.now(),
          level: RuntimeLogLevel.error,
          source: 'proxy',
          message: 'timeout proxy',
        ),
      ];
      final result = controller.filterRuntime(records);
      expect(result.length, 1);
      expect(result.single.seq, 2);
    });

    test('左右拖动均保持最小尺寸', () {
      final controller = FloatingLogWindowController();
      final initial = FloatingLogWindowController.presetRect(
        FloatingLogPreset.half,
        screen,
        padding,
      );
      controller
        ..debugSetRect(initial)
        ..resizeBy(
          const Offset(500, -500),
          screen,
          padding,
        );
      expect(controller.rect.width, greaterThan(0));
      expect(controller.rect.height, greaterThan(0));
      expect(controller.rect.right, lessThanOrEqualTo(screen.width));
    });

    test('无存储环境下切换精简/专业模式也不抛异常', () {
      final controller = FloatingLogWindowController()
        ..debugSetRect(
          FloatingLogWindowController.presetRect(
            FloatingLogPreset.half,
            screen,
            padding,
          ),
        )
        ..switchMode(screen, padding)
        ..switchMode(screen, padding);
      expect(controller.mode, FloatingLogMode.pro);
    });
  });
}
