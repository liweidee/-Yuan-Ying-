import 'dart:async' show Timer;

import 'package:flutter/material.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';
import 'package:yuanying/services/debug_log_service.dart';
import 'package:yuanying/services/runtime_log/log_level.dart';
import 'package:yuanying/services/runtime_log/runtime_log_buffer.dart';
import 'package:yuanying/services/runtime_log/runtime_log_entry.dart';

enum FloatingLogPreset { mini, half, large, full, custom }

enum FloatingLogMode { pro, simple }

/// 悬浮日志窗口几何和筛选状态。
///
/// 几何保存相对比例，旋转、分屏和换分辨率后按当前真实布局约束重映射。
class FloatingLogWindowController extends ChangeNotifier {
  Rect _rect = Rect.zero;
  FloatingLogPreset preset = FloatingLogPreset.half;
  FloatingLogMode mode = FloatingLogMode.pro;
  FloatingLogPreset? _restorePreset;
  Rect? _restoreRect;

  int tabIndex = 0;
  String query = '';
  int levelMask = RuntimeLogLevel.allMask;
  String? runtimeSource;
  String? networkSource;
  String? traceFilter;
  bool following = true;

  final Set<int> expandedRuntimeRows = <int>{};
  final Set<String> expandedNetworkRows = <String>{};

  int fontIdx = 1;
  int opacityIdx = 2;
  int bufferIdx = 2;
  bool loaded = false;
  Size lastScreen = Size.zero;

  String? statusMessage;
  Timer? _statusTimer;

  static const fontSizes = <double>[10, 11.5, 13];
  static const opacityTiers = <double>[0.70, 0.85, 1.0];
  static const minSize = Size(260, 96);
  static const _sideMargin = 12.0;

  static FloatingLogPreset parsePreset(String value) {
    if (value == 'large') return FloatingLogPreset.half;
    return FloatingLogPreset.values.firstWhere(
      (item) => item.name == value,
      orElse: () => FloatingLogPreset.half,
    );
  }

  static FloatingLogMode parseMode(String value) =>
      value == 'simple' ? FloatingLogMode.simple : FloatingLogMode.pro;

  static double get sideMarginForTest => _sideMargin;

  Rect get rect => _rect;
  bool get compact => _rect.height < 200;
  bool get miniDensity => _rect.height < 140;

  @visibleForTesting
  void debugSetRect(Rect rect) => _rect = rect;

  void ensureLoaded(Size screen, EdgeInsets padding) {
    if (loaded) return;
    loaded = true;
    lastScreen = screen;
    List<double>? ratios;
    try {
      fontIdx = SettingPref.floatingLogFontSize.clamp(0, fontSizes.length - 1);
      opacityIdx = SettingPref.floatingLogOpacity.clamp(
        0,
        opacityTiers.length - 1,
      );
      bufferIdx = SettingPref.floatingLogBuffer.clamp(
        0,
        RuntimeLogBuffer.capacityTiers.length - 1,
      );
      preset = parsePreset(SettingPref.floatingLogWinPreset);
      mode = parseMode(SettingPref.floatingLogWinMode);
      ratios = SettingPref.floatingLogWinRect;
    } catch (_) {
      // 无 Hive 的纯 Widget 测试使用默认几何。
      ratios = null;
    }
    _rect = ratios == null
        ? mode == FloatingLogMode.simple
              ? _simpleRect(screen)
              : presetRect(preset, screen, padding)
        : clampRect(
            Rect.fromLTWH(
              ratios[0] * screen.width,
              ratios[1] * screen.height,
              ratios[2] * screen.width,
              ratios[3] * screen.height,
            ),
            screen,
            padding,
            fullBleed: mode == FloatingLogMode.simple,
          );
    if (preset != FloatingLogPreset.mini && preset != FloatingLogPreset.full) {
      _restorePreset = preset;
      _restoreRect = _rect;
    }
    RuntimeLogBuffer.instance.setCapacity(
      RuntimeLogBuffer.capacityTiers[bufferIdx],
    );
    notifyListeners();
  }

  static Rect presetRect(
    FloatingLogPreset preset,
    Size screen,
    EdgeInsets padding,
  ) {
    const margin = _sideMargin;
    final width = screen.width - margin * 2;
    return switch (preset) {
      FloatingLogPreset.mini => Rect.fromLTWH(
        margin,
        screen.height - padding.bottom - 8 - 132,
        width,
        132,
      ),
      FloatingLogPreset.half => Rect.fromLTWH(
        margin,
        screen.height - padding.bottom - 8 - screen.height * 0.5,
        width,
        screen.height * 0.5,
      ),
      FloatingLogPreset.large => Rect.fromLTWH(
        margin,
        screen.height - padding.bottom - 8 - screen.height * 0.68,
        width,
        screen.height * 0.68,
      ),
      FloatingLogPreset.full => Rect.fromLTWH(
        margin,
        padding.top + 4,
        width,
        screen.height - padding.top - padding.bottom - 8,
      ),
      FloatingLogPreset.custom => Rect.fromLTWH(
        (screen.width - 300) / 2,
        screen.height * 0.2,
        300,
        240,
      ),
    };
  }

  static Rect clampRect(
    Rect rect,
    Size screen,
    EdgeInsets padding, {
    double extraBottom = 0,
    bool fullBleed = false,
  }) {
    if (fullBleed) {
      final width = rect.width.clamp(minSize.width, screen.width).toDouble();
      final height = rect.height
          .clamp(minSize.height, screen.height)
          .toDouble();
      return Rect.fromLTWH(
        rect.left.clamp(0, screen.width - width).toDouble(),
        rect.top.clamp(0, screen.height - height).toDouble(),
        width,
        height,
      );
    }
    final maxWidth = screen.width - 16;
    final maxHeight = screen.height - 120 - extraBottom;
    final width = rect.width
        .clamp(minSize.width, maxWidth.clamp(minSize.width, screen.width))
        .toDouble();
    final height = rect.height
        .clamp(minSize.height, maxHeight.clamp(minSize.height, screen.height))
        .toDouble();
    final minX = padding.left + _sideMargin;
    final maxX = screen.width - padding.right - _sideMargin - width;
    final minY = padding.top + 8;
    final maxY = screen.height - padding.bottom - 8 - extraBottom - height;
    return Rect.fromLTWH(
      rect.left.clamp(minX, maxX < minX ? minX : maxX).toDouble(),
      rect.top.clamp(minY, maxY < minY ? minY : maxY).toDouble(),
      width,
      height,
    );
  }

  Rect _simpleRect(Size screen) {
    final height = screen.height * 0.62;
    return Rect.fromLTWH(0, screen.height - height, screen.width, height);
  }

  void setTab(int index) {
    final next = index.clamp(0, 1);
    if (tabIndex == next) {
      return;
    }
    tabIndex = next;
    notifyListeners();
  }

  void setQuery(String value) {
    query = value;
    notifyListeners();
  }

  void toggleLevel(RuntimeLogLevel level) {
    levelMask ^= level.mask;
    if (levelMask == 0) levelMask = level.mask;
    notifyListeners();
  }

  void setRuntimeSource(String? source) {
    runtimeSource = source;
    notifyListeners();
  }

  void setNetworkSource(String? source) {
    networkSource = source;
    notifyListeners();
  }

  void resetFilters() {
    query = '';
    levelMask = RuntimeLogLevel.allMask;
    runtimeSource = null;
    networkSource = null;
    traceFilter = null;
    expandedRuntimeRows.clear();
    expandedNetworkRows.clear();
    following = true;
    notifyListeners();
  }

  void setFollowing(bool value) {
    if (following == value) {
      return;
    }
    following = value;
    notifyListeners();
  }

  void toggleRuntimeExpanded(int seq) {
    if (!expandedRuntimeRows.remove(seq)) expandedRuntimeRows.add(seq);
    notifyListeners();
  }

  void toggleNetworkExpanded(String key) {
    if (!expandedNetworkRows.remove(key)) expandedNetworkRows.add(key);
    notifyListeners();
  }

  void setFontIdx(int value) {
    fontIdx = value.clamp(0, fontSizes.length - 1);
    notifyListeners();
  }

  void setOpacityIdx(int value) {
    opacityIdx = value.clamp(0, opacityTiers.length - 1);
    notifyListeners();
  }

  void setBufferIdx(int value) {
    bufferIdx = value.clamp(0, RuntimeLogBuffer.capacityTiers.length - 1);
    RuntimeLogBuffer.instance.setCapacity(
      RuntimeLogBuffer.capacityTiers[bufferIdx],
    );
    notifyListeners();
  }

  void dragBy(Offset delta, Size screen, EdgeInsets padding) {
    _setRect(_rect.shift(delta), screen, padding);
  }

  void dragEnd(Size screen, EdgeInsets padding) {
    markCustom();
    persist(screen);
  }

  void resizeBy(
    Offset delta,
    Size screen,
    EdgeInsets padding, {
    bool fromLeft = false,
  }) {
    final next = fromLeft
        ? Rect.fromLTWH(
            _rect.left + delta.dx,
            _rect.top,
            _rect.width - delta.dx,
            _rect.height + delta.dy,
          )
        : Rect.fromLTWH(
            _rect.left,
            _rect.top,
            _rect.width + delta.dx,
            _rect.height + delta.dy,
          );
    _setRect(next, screen, padding);
  }

  void resizeEnd(Size screen) {
    markCustom();
    persist(screen);
  }

  void applyPreset(
    FloatingLogPreset next,
    Size screen,
    EdgeInsets padding,
  ) {
    preset = next;
    if (next == FloatingLogPreset.mini) {
      final target = presetRect(next, screen, padding);
      _rect = clampRect(
        Rect.fromLTWH(_rect.left, target.top, target.width, target.height),
        screen,
        padding,
      );
    } else {
      _rect = next == FloatingLogPreset.full
          ? presetRect(next, screen, padding)
          : clampRect(
              presetRect(next, screen, padding),
              screen,
              padding,
            );
      if (next != FloatingLogPreset.full) {
        _restorePreset = next;
        _restoreRect = _rect;
      }
    }
    notifyListeners();
  }

  void restoreFromMini(Size screen, EdgeInsets padding) {
    final restored = _restoreRect;
    final restoredPreset = _restorePreset;
    if (restored == null || restoredPreset == null) {
      applyPreset(FloatingLogPreset.half, screen, padding);
      return;
    }
    preset = restoredPreset == FloatingLogPreset.full
        ? FloatingLogPreset.half
        : restoredPreset;
    _rect = clampRect(
      Rect.fromLTWH(_rect.left, restored.top, restored.width, restored.height),
      screen,
      padding,
    );
    notifyListeners();
  }

  void markCustom() {
    preset = FloatingLogPreset.custom;
    _restorePreset = FloatingLogPreset.custom;
    _restoreRect = _rect;
    notifyListeners();
  }

  void remap(Size screen, EdgeInsets padding) {
    final old = lastScreen;
    lastScreen = screen;
    if (old == Size.zero || screen == Size.zero) {
      _rect = clampRect(_rect, screen, padding);
    } else {
      final flipped =
          (old.width > old.height) != (screen.width > screen.height);
      if (flipped && mode == FloatingLogMode.pro) {
        preset = FloatingLogPreset.mini;
        _rect = presetRect(preset, screen, padding);
      } else {
        _rect = clampRect(
          Rect.fromLTWH(
            _rect.left / old.width * screen.width,
            _rect.top / old.height * screen.height,
            _rect.width / old.width * screen.width,
            _rect.height / old.height * screen.height,
          ),
          screen,
          padding,
          fullBleed: mode == FloatingLogMode.simple,
        );
      }
    }
    notifyListeners();
  }

  void switchMode(Size screen, EdgeInsets padding) {
    if (mode == FloatingLogMode.pro) {
      _restoreRect = _rect;
      _restorePreset = preset;
      mode = FloatingLogMode.simple;
      _rect = _simpleRect(screen);
    } else {
      mode = FloatingLogMode.pro;
      _rect = _restoreRect == null
          ? presetRect(FloatingLogPreset.half, screen, padding)
          : _restoreRect!;
    }
    try {
      SettingPref.floatingLogWinMode = mode.name;
    } catch (_) {}
    notifyListeners();
  }

  void persist(Size screen) {
    if (screen.width <= 0 || screen.height <= 0) return;
    try {
      SettingPref.floatingLogWinRect = [
        (_rect.left / screen.width).clamp(0, 1),
        (_rect.top / screen.height).clamp(0, 1),
        (_rect.width / screen.width).clamp(0, 1),
        (_rect.height / screen.height).clamp(0, 1),
      ];
      SettingPref.floatingLogWinPreset = preset.name;
      SettingPref.floatingLogFontSize = fontIdx;
      SettingPref.floatingLogOpacity = opacityIdx;
      SettingPref.floatingLogBuffer = bufferIdx;
    } catch (_) {}
  }

  void _setRect(Rect next, Size screen, EdgeInsets padding) {
    _rect = clampRect(
      next,
      screen,
      padding,
      fullBleed: mode == FloatingLogMode.simple,
    );
    notifyListeners();
  }

  void setTraceFilter(String? traceId) {
    traceFilter = traceId;
    following = true;
    notifyListeners();
  }

  List<RuntimeLogEntry> filterRuntime(List<RuntimeLogEntry> all) {
    final keyword = query.trim().toLowerCase();
    return all.reversed
        .where((entry) {
          if (entry.level.mask & levelMask == 0) return false;
          if (runtimeSource != null && entry.source != runtimeSource) {
            return false;
          }
          if (traceFilter != null && entry.traceId != traceFilter) {
            return false;
          }
          if (keyword.isEmpty) return true;
          return '${entry.message} ${entry.source} ${entry.detail ?? ''}'
              .toLowerCase()
              .contains(keyword);
        })
        .toList(growable: false);
  }

  List<DebugLogEntry> filterNetwork(List<DebugLogEntry> all) {
    final keyword = query.trim().toLowerCase();
    return all.reversed
        .where((entry) {
          if (networkSource != null && entry.source != networkSource) {
            return false;
          }
          if (keyword.isEmpty) return true;
          return '${entry.method} ${entry.url} ${entry.source} '
                  '${entry.responseBody ?? ''} ${entry.error ?? ''}'
              .toLowerCase()
              .contains(keyword);
        })
        .toList(growable: false);
  }

  void showStatus(String message) {
    statusMessage = message;
    _statusTimer?.cancel();
    _statusTimer = Timer(const Duration(seconds: 2), () {
      statusMessage = null;
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }
}
