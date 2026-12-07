import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/plugin/pl_player/models/external_player_type.dart';
import 'package:yuanying/plugin/pl_player/models/picture_adjust.dart';
import 'package:yuanying/plugin/pl_player/models/picture_adjust_preset.dart';
import 'package:yuanying/modules/danmaku/models/danmaku_color_palette.dart';

/// 播放器内核类型
///
/// - mediaKit:    MPV（libmpv），桌面 + 移动
/// - fvp:         MDK（libmdk），桌面 + 移动
/// - videoPlayer: 官方 video_player，仅移动端
///   - Android:   ExoPlayer
///   - iOS:       AVPlayer
enum PlayerEngineType {
  mediaKit, // 0: 默认 media_kit
  fvp, // 1: FVP
}

/// 播放器独立配置类
/// 完全独立于项目原有配置系统，避免与 B站 Pref 冲突
class PlayerPref {
  static Box get _box => GStorage.setting;

  // ===== 基础配置 =====

  /// 震动反馈开关
  static bool get feedBackEnable =>
      _box.get('feedBackEnable', defaultValue: false);
  static set feedBackEnable(bool value) => _box.put('feedBackEnable', value);

  /// 触控滑动阈值
  static double get touchSlopH => _box.get('touchSlopH', defaultValue: 16.0);
  static set touchSlopH(double value) => _box.put('touchSlopH', value);

  /// 屏幕角度（自动旋转灵敏度）
  static int get angleDegrees => _box.get('angleDegrees', defaultValue: 30);
  static set angleDegrees(int value) => _box.put('angleDegrees', value);

  // ===== 播放速度 =====

  /// 默认播放速度
  static double get playSpeedDefault =>
      _box.get('playSpeedDefault', defaultValue: 1.0);
  static set playSpeedDefault(double value) =>
      _box.put('playSpeedDefault', value);

  /// 长按倍速（默认3倍）
  static double get longPressSpeedDefault =>
      _box.get('longPressSpeedDefault', defaultValue: 3.0);
  static set longPressSpeedDefault(double value) =>
      _box.put('longPressSpeedDefault', value);

  /// 类型安全转换，防止 Hive 里存成 List<dynamic> 导致强转失败）
  static List<double> get speedList {
    final raw = _box.get(
      'speedList',
      defaultValue: <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0],
    );
    if (raw is List) {
      try {
        return raw.map((e) => (e as num).toDouble()).toList();
      } catch (_) {
        // 数据被污染，回退到默认值
        return <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];
      }
    }
    return <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];
  }

  static set speedList(List<double> value) => _box.put('speedList', value);

  /// 长按自动加倍
  static bool get enableAutoLongPressSpeed =>
      _box.get('enableAutoLongPressSpeed', defaultValue: false);
  static set enableAutoLongPressSpeed(bool value) =>
      _box.put('enableAutoLongPressSpeed', value);

  // ===== 缓冲 =====

  /// 缓冲大小 (MB)
  static double get bufferSize => _box.get('bufferSize', defaultValue: 64.0);
  static set bufferSize(double value) => _box.put('bufferSize', value);

  /// 缓冲秒数
  static double get bufferSec => _box.get('bufferSec', defaultValue: 16.0);
  static set bufferSec(double value) => _box.put('bufferSec', value);

  // ===== 硬件解码 =====

  /// 启用硬件加速
  static bool get enableHA => _box.get('enableHA', defaultValue: true);
  static set enableHA(bool value) => _box.put('enableHA', value);

  /// 硬件解码类型
  static String get hardwareDecoding =>
      _box.get('hardwareDecoding', defaultValue: 'auto');
  static set hardwareDecoding(String value) =>
      _box.put('hardwareDecoding', value);

  // ===== 视频同步 =====

  static String get videoSync =>
      _box.get('videoSync', defaultValue: 'display-resample');
  static set videoSync(String value) => _box.put('videoSync', value);

  static String get autosync => _box.get('autosync', defaultValue: '30');
  static set autosync(String value) => _box.put('autosync', value);

  // ===== 音频 =====

  static String get audioOutput =>
      _box.get('audioOutput', defaultValue: 'opensles,aaudio,audiotrack');
  static set audioOutput(String value) => _box.put('audioOutput', value);

  static String get audioNormalization =>
      _box.get('audioNormalization', defaultValue: '0');
  static set audioNormalization(String value) =>
      _box.put('audioNormalization', value);

  static String get fallbackNormalization =>
      _box.get('fallbackNormalization', defaultValue: '0');
  static set fallbackNormalization(String value) =>
      _box.put('fallbackNormalization', value);

  // ===== 全屏 =====

  /// 全屏模式 (0=auto, 1=none, 2=vertical, 3=horizontal, 4=ratio, 5=gravity)
  static int get fullScreenMode => _box.get('fullScreenMode', defaultValue: 0);
  static set fullScreenMode(int value) => _box.put('fullScreenMode', value);

  /// 横屏模式
  static bool get horizontalScreen =>
      _box.get('horizontalScreen', defaultValue: false);
  static set horizontalScreen(bool value) =>
      _box.put('horizontalScreen', value);

  /// 自动进入全屏
  static bool get autoEnterFullScreen =>
      _box.get('autoEnterFullScreen', defaultValue: false);
  static set autoEnterFullScreen(bool value) =>
      _box.put('autoEnterFullScreen', value);

  /// 自动退出全屏
  static bool get autoExitFullscreen =>
      _box.get('autoExitFullscreen', defaultValue: true);
  static set autoExitFullscreen(bool value) =>
      _box.put('autoExitFullscreen', value);

  /// 移除安全区域
  static bool get removeSafeArea =>
      _box.get('removeSafeArea', defaultValue: false);
  static set removeSafeArea(bool value) => _box.put('removeSafeArea', value);

  // ===== 控制栏 =====

  /// 底部进度条行为 (0=alwaysShow, 1=alwaysHide, 2=onlyShowFullScreen, 3=onlyHideFullScreen)
  static int get btmProgressBehavior =>
      _box.get('btmProgressBehavior', defaultValue: 0);
  static set btmProgressBehavior(int value) =>
      _box.put('btmProgressBehavior', value);

  /// 控制栏长显示
  static bool get enableLongShowControl =>
      _box.get('enableLongShowControl', defaultValue: false);
  static set enableLongShowControl(bool value) =>
      _box.put('enableLongShowControl', value);

  /// 全屏显示操作项
  static bool get showFSActionItem =>
      _box.get('showFSActionItem', defaultValue: true);
  static set showFSActionItem(bool value) =>
      _box.put('showFSActionItem', value);

  /// 全屏显示截图按钮
  static bool get showFsScreenshotBtn =>
      _box.get('showFsScreenshotBtn', defaultValue: true);
  static set showFsScreenshotBtn(bool value) =>
      _box.put('showFsScreenshotBtn', value);

  /// 全屏显示锁屏按钮
  static bool get showFsLockBtn =>
      _box.get('showFsLockBtn', defaultValue: true);
  static set showFsLockBtn(bool value) => _box.put('showFsLockBtn', value);

  // ===== 手势 =====

  /// 滑动调节音量和亮度
  static bool get enableSlideVolumeBrightness =>
      _box.get('enableSlideVolumeBrightness', defaultValue: true);
  static set enableSlideVolumeBrightness(bool value) =>
      _box.put('enableSlideVolumeBrightness', value);

  /// 滑动切换全屏
  static bool get enableSlideFS =>
      _box.get('enableSlideFS', defaultValue: true);
  static set enableSlideFS(bool value) => _box.put('enableSlideFS', value);

  /// 快进快退时长 (秒)
  static int get fastForBackwardDuration =>
      _box.get('fastForBackwardDuration', defaultValue: 10);
  static set fastForBackwardDuration(int value) =>
      _box.put('fastForBackwardDuration', value);

  /// 启用快速双击
  static bool get enableQuickDouble =>
      _box.get('enableQuickDouble', defaultValue: true);
  static set enableQuickDouble(bool value) =>
      _box.put('enableQuickDouble', value);

  /// 全屏手势反转
  static bool get fullScreenGestureReverse =>
      _box.get('fullScreenGestureReverse', defaultValue: false);
  static set fullScreenGestureReverse(bool value) =>
      _box.put('fullScreenGestureReverse', value);

  /// 使用相对滑动
  static bool get useRelativeSlide =>
      _box.get('useRelativeSlide', defaultValue: false);
  static set useRelativeSlide(bool value) =>
      _box.put('useRelativeSlide', value);

  /// 滑动时长 (毫秒)
  static int get sliderDuration => _box.get('sliderDuration', defaultValue: 90);
  static set sliderDuration(int value) => _box.put('sliderDuration', value);

  /// 键盘控制
  static bool get keyboardControl =>
      _box.get('keyboardControl', defaultValue: true);
  static set keyboardControl(bool value) => _box.put('keyboardControl', value);

  /// 拖动字幕
  static bool get enableDragSubtitle =>
      _box.get('enableDragSubtitle', defaultValue: false);
  static set enableDragSubtitle(bool value) =>
      _box.put('enableDragSubtitle', value);

  // ===== 缩放 =====

  /// 启用缩小视频尺寸
  static bool get enableShrinkVideoSize =>
      _box.get('enableShrinkVideoSize', defaultValue: true);
  static set enableShrinkVideoSize(bool value) =>
      _box.put('enableShrinkVideoSize', value);

  /// UI缩放
  static double get uiScale => _box.get('uiScale', defaultValue: 1.0);
  static set uiScale(double value) => _box.put('uiScale', value);

  // ===== 视频适配 =====

  /// 缓存视频适配模式 (VideoFitType 索引)
  static int get cacheVideoFit => _box.get('cacheVideoFit', defaultValue: 1);
  static set cacheVideoFit(int value) => _box.put('cacheVideoFit', value);

  static PictureAdjust get pictureAdjust => PictureAdjust.fromJson(
    _box.get(SettingBoxKey.pictureAdjust),
  );
  static set pictureAdjust(PictureAdjust value) =>
      _box.put(SettingBoxKey.pictureAdjust, value.toJson());

  static const int pictureAdjustPresetLimit = 12;

  static List<PictureAdjustPreset> get pictureAdjustPresets {
    final raw = _box.get(SettingBoxKey.pictureAdjustPresets);
    if (raw is! List) return const [];
    return raw
        .map(PictureAdjustPreset.fromJson)
        .whereType<PictureAdjustPreset>()
        .take(pictureAdjustPresetLimit)
        .toList(growable: false);
  }

  static set pictureAdjustPresets(List<PictureAdjustPreset> value) {
    _box.put(
      SettingBoxKey.pictureAdjustPresets,
      value
          .where((preset) => !preset.isDefault)
          .take(pictureAdjustPresetLimit)
          .map((preset) => preset.toJson())
          .toList(growable: false),
    );
  }

  // ===== 播放重复模式 =====

  /// 播放重复模式 (PlayRepeat 索引)
  static int get playRepeat => _box.get('playRepeat', defaultValue: 0);
  static set playRepeat(int value) => _box.put('playRepeat', value);

  // ===== 字幕 =====

  static double get subtitleFontScale =>
      _box.get('subtitleFontScale', defaultValue: 1.2);
  static set subtitleFontScale(double value) =>
      _box.put('subtitleFontScale', value);

  static double get subtitleFontScaleFS =>
      _box.get('subtitleFontScaleFS', defaultValue: 1.8);
  static set subtitleFontScaleFS(double value) =>
      _box.put('subtitleFontScaleFS', value);

  static int get subtitlePaddingH =>
      _box.get('subtitlePaddingH', defaultValue: 24);
  static set subtitlePaddingH(int value) => _box.put('subtitlePaddingH', value);

  static int get subtitlePaddingB =>
      _box.get('subtitlePaddingB', defaultValue: 24);
  static set subtitlePaddingB(int value) => _box.put('subtitlePaddingB', value);

  static double get subtitleBgOpacity =>
      _box.get('subtitleBgOpacity', defaultValue: 0.67);
  static set subtitleBgOpacity(double value) =>
      _box.put('subtitleBgOpacity', value);

  static double get subtitleStrokeWidth =>
      _box.get('subtitleStrokeWidth', defaultValue: 2.0);
  static set subtitleStrokeWidth(double value) =>
      _box.put('subtitleStrokeWidth', value);

  static int get subtitleFontWeight =>
      _box.get('subtitleFontWeight', defaultValue: 5);
  static set subtitleFontWeight(int value) =>
      _box.put('subtitleFontWeight', value);

  // ===== 弹幕 =====
  static bool get enableShowDanmaku =>
      _box.get('enableShowDanmaku', defaultValue: true);
  static set enableShowDanmaku(bool value) =>
      _box.put('enableShowDanmaku', value);

  /// 是否允许点击弹幕（关闭后点击弹幕只做播放/暂停/切换控制栏）
  static bool get enableTapDm => _box.get('enableTapDm', defaultValue: true);
  static set enableTapDm(bool value) => _box.put('enableTapDm', value);

  static bool get mergeDanmaku => _box.get('mergeDanmaku', defaultValue: false);
  static set mergeDanmaku(bool value) => _box.put('mergeDanmaku', value);

  static double get danmakuFontScale =>
      _box.get('danmakuFontScale', defaultValue: 1.0);
  static set danmakuFontScale(double value) =>
      _box.put('danmakuFontScale', value);

  static double get danmakuFontScaleFS =>
      _box.get('danmakuFontScaleFS', defaultValue: 1.2);
  static set danmakuFontScaleFS(double value) =>
      _box.put('danmakuFontScaleFS', value);

  static double get danmakuShowArea =>
      _box.get('danmakuShowArea', defaultValue: 0.5);
  static set danmakuShowArea(double value) =>
      _box.put('danmakuShowArea', value);

  static double get danmakuDuration =>
      _box.get('danmakuDuration', defaultValue: 7.0);
  static set danmakuDuration(double value) =>
      _box.put('danmakuDuration', value);

  static double get danmakuStaticDuration =>
      _box.get('danmakuStaticDuration', defaultValue: 4.0);
  static set danmakuStaticDuration(double value) =>
      _box.put('danmakuStaticDuration', value);

  static double get danmakuStrokeWidth =>
      _box.get('danmakuStrokeWidth', defaultValue: 1.5);
  static set danmakuStrokeWidth(double value) =>
      _box.put('danmakuStrokeWidth', value);

  static int get danmakuFontWeight =>
      _box.get('danmakuFontWeight', defaultValue: 5);
  static set danmakuFontWeight(int value) =>
      _box.put('danmakuFontWeight', value);

  static double get danmakuLineHeight =>
      _box.get('danmakuLineHeight', defaultValue: 1.6);
  static set danmakuLineHeight(double value) =>
      _box.put('danmakuLineHeight', value);

  static double get danmakuOpacity =>
      _box.get('danmakuOpacity', defaultValue: 1.0);
  static set danmakuOpacity(double value) => _box.put('danmakuOpacity', value);

  static bool get danmakuMassiveMode =>
      _box.get('danmakuMassiveMode', defaultValue: false);
  static set danmakuMassiveMode(bool value) =>
      _box.put('danmakuMassiveMode', value);

  static bool get danmakuStatic2Scroll =>
      _box.get('danmakuStatic2Scroll', defaultValue: false);
  static set danmakuStatic2Scroll(bool value) =>
      _box.put('danmakuStatic2Scroll', value);

  /// 是否显示顶部/底部固定弹幕
  ///
  /// - `true`（默认）：按弹幕原始类型显示（顶部固定、底部固定、滚动）
  /// - `false`：所有弹幕（含顶部/底部）一律滚动显示
  ///
  /// 关闭时，`danmakuStatic2Scroll` 会自然失效（因为它只对顶部/底部类型生效），
  /// 无需额外处理。
  static bool get danmakuShowTopBottom =>
      _box.get('danmakuShowTopBottom', defaultValue: true);
  static set danmakuShowTopBottom(bool value) =>
      _box.put('danmakuShowTopBottom', value);

  static bool get danmakuFixedV =>
      _box.get('danmakuFixedV', defaultValue: false);
  static set danmakuFixedV(bool value) => _box.put('danmakuFixedV', value);

  static int get danmakuWeight => _box.get('danmakuWeight', defaultValue: 0);
  static set danmakuWeight(int value) => _box.put('danmakuWeight', value);

  static Set<int> get danmakuBlockType {
    final list = _box.get('danmakuBlockType', defaultValue: <int>[]);
    return Set<int>.from(list);
  }

  static set danmakuBlockType(Set<int> value) =>
      _box.put('danmakuBlockType', value.toList());

  // 弹幕颜色模式：0=默认（使用原始颜色），1=随机彩色，2=渐变彩色
  static int get danmakuColorMode =>
      _box.get('danmakuColorMode', defaultValue: 0);
  static set danmakuColorMode(int value) => _box.put('danmakuColorMode', value);

  // ===== 弹幕颜色色盘 =====
  /// 随机彩色色盘：每个元素是单色 `#RRGGBB`
  ///
  /// 三态语义：
  /// - null（从未写过）→ 懒初始化为默认预设并落盘
  /// - []（用户主动清空）→ 运行时回退完全随机
  /// - 非空 List（用户自定义）→ 直接用
  static List<String> get danmakuRandomColors {
    final raw = _box.get('danmakuRandomColors');
    if (raw == null) {
      final defaults = List<String>.from(
        DanmakuColorPalette.defaultRandomColors,
      );
      _box.put('danmakuRandomColors', defaults);
      return defaults;
    }
    return (raw as List).map((e) => e.toString()).toList();
  }

  static set danmakuRandomColors(List<String> value) =>
      _box.put('danmakuRandomColors', value);

  /// 渐变基色色盘：每个元素是 `#RRGGBB|#RRGGBB`（起始|结束）
  ///
  /// 旧数据若为单色 `#RRGGBB`，`DanmakuColorPalette.parsePair` 会自动视为 start=end
  static List<String> get danmakuGradientColors {
    final raw = _box.get('danmakuGradientColors');
    if (raw == null) {
      final defaults = List<String>.from(
        DanmakuColorPalette.defaultGradientColors,
      );
      _box.put('danmakuGradientColors', defaults);
      return defaults;
    }
    return (raw as List).map((e) => e.toString()).toList();
  }

  static set danmakuGradientColors(List<String> value) =>
      _box.put('danmakuGradientColors', value);

  // ===== MDK 内核缓冲配置 =====
  /// 最小缓冲时长（毫秒），默认 1000
  /// 等待缓冲到该时长后才开始播放
  static int get mdkBufferMin => _box.get('mdkBufferMin', defaultValue: 1000);
  static set mdkBufferMin(int value) => _box.put('mdkBufferMin', value);

  /// 最大缓冲时长（毫秒），默认 4000
  /// 0 表示不限制缓冲上限
  static int get mdkBufferMax => _box.get('mdkBufferMax', defaultValue: 4000);
  static set mdkBufferMax(int value) => _box.put('mdkBufferMax', value);

  // ===== 后台播放 =====

  static bool get continuePlayInBackground =>
      _box.get('continuePlayInBackground', defaultValue: false);
  static set continuePlayInBackground(bool value) =>
      _box.put('continuePlayInBackground', value);

  static bool get continuePlayingPart =>
      _box.get('continuePlayingPart', defaultValue: true);
  static set continuePlayingPart(bool value) =>
      _box.put('continuePlayingPart', value);

  // ===== 画中画 =====

  static bool get autoPiP => _box.get('autoPiP', defaultValue: false);
  static set autoPiP(bool value) => _box.put('autoPiP', value);

  static bool get pipNoDanmaku => _box.get('pipNoDanmaku', defaultValue: false);
  static set pipNoDanmaku(bool value) => _box.put('pipNoDanmaku', value);

  // ===== 其他 =====

  static bool get preInitPlayer =>
      _box.get('preInitPlayer', defaultValue: false);
  static set preInitPlayer(bool value) => _box.put('preInitPlayer', value);

  static bool get tempPlayerConf =>
      _box.get('tempPlayerConf', defaultValue: false);
  static set tempPlayerConf(bool value) => _box.put('tempPlayerConf', value);

  static bool get darkVideoPage =>
      _box.get('darkVideoPage', defaultValue: false);
  static set darkVideoPage(bool value) => _box.put('darkVideoPage', value);

  static bool get showSeekPreview =>
      _box.get('showSeekPreview', defaultValue: false);
  static set showSeekPreview(bool value) => _box.put('showSeekPreview', value);

  static bool get showViewPoints =>
      _box.get('showViewPoints', defaultValue: true);
  static set showViewPoints(bool value) => _box.put('showViewPoints', value);

  static bool get showRelatedVideo =>
      _box.get('showRelatedVideo', defaultValue: true);
  static set showRelatedVideo(bool value) =>
      _box.put('showRelatedVideo', value);

  static bool get showDmChart => _box.get('showDmChart', defaultValue: false);
  static set showDmChart(bool value) => _box.put('showDmChart', value);

  static bool get showWindowTitleBar =>
      _box.get('showWindowTitleBar', defaultValue: true);
  static set showWindowTitleBar(bool value) =>
      _box.put('showWindowTitleBar', value);

  static bool get enableVerticalExpand =>
      _box.get('enableVerticalExpand', defaultValue: false);
  static set enableVerticalExpand(bool value) =>
      _box.put('enableVerticalExpand', value);

  static bool get autoPlayEnable =>
      _box.get('autoPlayEnable', defaultValue: true);
  static set autoPlayEnable(bool value) => _box.put('autoPlayEnable', value);

  static bool get horizontalSeasonPanel =>
      _box.get('horizontalSeasonPanel', defaultValue: false);
  static set horizontalSeasonPanel(bool value) =>
      _box.put('horizontalSeasonPanel', value);

  static bool get horizontalPreview =>
      _box.get('horizontalPreview', defaultValue: false);
  static set horizontalPreview(bool value) =>
      _box.put('horizontalPreview', value);

  static bool get reverseFromFirst =>
      _box.get('reverseFromFirst', defaultValue: true);
  static set reverseFromFirst(bool value) =>
      _box.put('reverseFromFirst', value);

  /// 系统亮度控制
  static bool get setSystemBrightness =>
      _box.get('setSystemBrightness', defaultValue: false);
  static set setSystemBrightness(bool value) =>
      _box.put('setSystemBrightness', value);

  /// 音量 (移动端)
  static double get playerVolume =>
      _box.get('playerVolume', defaultValue: 100.0);
  static set playerVolume(double value) => _box.put('playerVolume', value);

  /// 最大音量 (桌面端)
  static double get maxVolume => _box.get('maxVolume', defaultValue: 2.0);
  static set maxVolume(double value) => _box.put('maxVolume', value);

  /// 桌面端音量
  static double get desktopVolume =>
      _box.get('desktopVolume', defaultValue: 1.0);
  static set desktopVolume(double value) => _box.put('desktopVolume', value);

  /// 历史记录暂停
  static bool get historyPause => _box.get('historyPause', defaultValue: false);
  static set historyPause(bool value) => _box.put('historyPause', value);

  // ===== 分段跳过配置 =====

  static int? getSkipTypeForSegment(int segmentIndex) {
    final key = 'skipType_$segmentIndex';
    return _box.get(key);
  }

  static void setSkipTypeForSegment(int segmentIndex, int skipTypeIndex) {
    final key = 'skipType_$segmentIndex';
    _box.put(key, skipTypeIndex);
  }

  static int get pgcSkipType => _box.get('pgcSkipType', defaultValue: 1);
  static set pgcSkipType(int value) => _box.put('pgcSkipType', value);

  // 低亮度颜色
  static const String _reduceLuxColorKey = 'reduceLuxColor';

  /// 低亮度颜色，null 表示不启用
  static Color? get reduceLuxColor {
    final int? color = _box.get(_reduceLuxColorKey);
    if (color != null && color != 0xFFFFFFFF) {
      // 排除白色（可能代表无效）
      return Color(color);
    }
    return null;
  }

  static set reduceLuxColor(Color? color) {
    if (color == null) {
      _box.delete(_reduceLuxColorKey);
    } else {
      _box.put(_reduceLuxColorKey, color.value);
    }
  }

  // ===== 播放请求头策略 =====
  /// 0: 智能模式（推荐），1: 完整模式，2: 最小模式
  static int get requestHeaderStrategy =>
      _box.get('requestHeaderStrategy', defaultValue: 0);
  static set requestHeaderStrategy(int value) =>
      _box.put('requestHeaderStrategy', value);

  // ===== 解析模式 =====
  /// 0: 顺序解析（依次尝试），1: 并发解析（同时调用所有）
  static int get parseMode => _box.get('parseMode', defaultValue: 0);
  static set parseMode(int value) => _box.put('parseMode', value);

  // ===== 推送模式 =====
  /// 0: 手动推送，1: 自动模式
  static int get pushMode => _box.get('pushMode', defaultValue: 0);
  static set pushMode(int value) => _box.put('pushMode', value);

  // ===== 全屏信息显示位置 =====
  // 位置值：0=关 / 1=左上 / 2=右上 / 3=左下 / 4=右下

  /// 电量位置。首次读取时自动从旧 showBatteryLevel 迁移：
  ///   true  → 2（右上）
  ///   false → 0（关）
  /// 迁移后删除旧键，后续直接读新键。
  static int get batteryPosition {
    final v = _box.get(SettingBoxKey.batteryPosition);
    if (v is int) return v;
    final legacy = _box.get('showBatteryLevel');
    final mapped = (legacy == true) ? 2 : 0;
    _box.put(SettingBoxKey.batteryPosition, mapped);
    _box.delete('showBatteryLevel');
    return mapped;
  }

  static set batteryPosition(int value) =>
      _box.put(SettingBoxKey.batteryPosition, value);

  static int get infoTimePosition =>
      _box.get(SettingBoxKey.infoTimePosition, defaultValue: 0);
  static set infoTimePosition(int value) =>
      _box.put(SettingBoxKey.infoTimePosition, value);

  static int get infoFpsPosition =>
      _box.get(SettingBoxKey.infoFpsPosition, defaultValue: 0);
  static set infoFpsPosition(int value) =>
      _box.put(SettingBoxKey.infoFpsPosition, value);

  static int get infoResolutionPosition =>
      _box.get(SettingBoxKey.infoResolutionPosition, defaultValue: 0);
  static set infoResolutionPosition(int value) =>
      _box.put(SettingBoxKey.infoResolutionPosition, value);

  static int get infoProgressPosition =>
      _box.get(SettingBoxKey.infoProgressPosition, defaultValue: 0);
  static set infoProgressPosition(int value) =>
      _box.put(SettingBoxKey.infoProgressPosition, value);

  static int get infoSpeedPosition =>
      _box.get(SettingBoxKey.infoSpeedPosition, defaultValue: 0);
  static set infoSpeedPosition(int value) =>
      _box.put(SettingBoxKey.infoSpeedPosition, value);

  /// 信息徽标样式：
  ///   0 = 无底 + 白字（依赖文字阴影，仅在暗画面可靠）
  ///   1 = 黑底 + 白字（原样式）
  ///   2 = 黑底 + 白字 + 阴影（推荐，亮/暗画面兼顾）
  static int get infoBadgeStyle {
    final v = _box.get(SettingBoxKey.infoBadgeStyle, defaultValue: 0);
    return (v is int && v >= 0 && v <= 2) ? v : 0;
  }

  static set infoBadgeStyle(int value) {
    final v = value.clamp(0, 2);
    _box.put(SettingBoxKey.infoBadgeStyle, v);
  }

  // ---- 旧开关兼容层 ----
  // 项目中仍有少量未改的调用点，保留 getter/setter 以零编译错误。
  // 新代码请直接用 batteryPosition。
  @Deprecated('Use batteryPosition instead')
  static bool get showBatteryLevel => batteryPosition != 0;
  @Deprecated('Use batteryPosition instead')
  static set showBatteryLevel(bool value) => batteryPosition = value ? 2 : 0;

  // ===== 播放器多内核 =====
  static PlayerEngineType get playerEngine {
    final index = _box.get('playerEngine', defaultValue: 0);
    if (index >= 0 && index < PlayerEngineType.values.length) {
      return PlayerEngineType.values[index];
    }
    return PlayerEngineType.mediaKit;
  }

  static set playerEngine(PlayerEngineType value) {
    _box.put('playerEngine', value.index);
  }

  // ===== 第三方播放器 =====
  /// 当前选中的第三方播放器类型（默认 MPV）
  static ExternalPlayerType get externalPlayerType {
    final index = _box.get('external_player_type', defaultValue: 0);
    if (index >= 0 && index < ExternalPlayerType.values.length) {
      return ExternalPlayerType.values[index];
    }
    return ExternalPlayerType.mpv;
  }

  static set externalPlayerType(ExternalPlayerType value) {
    _box.put('external_player_type', value.index);
  }

  /// 获取指定播放器类型的已配置路径
  ///
  /// 存储键格式：`external_player_path_<type.name>`
  /// 例如：external_player_path_mpv、external_player_path_vlc、external_player_path_potPlayer
  static String getPathForType(ExternalPlayerType type) {
    return _box.get(
      'external_player_path_${type.name}',
      defaultValue: '',
    );
  }

  /// 设置指定播放器类型的路径
  static void setPathForType(ExternalPlayerType type, String path) {
    _box.put('external_player_path_${type.name}', path);
  }

  /// 当前选中类型的播放器路径（快捷方式）
  static String get externalPlayerPath => getPathForType(externalPlayerType);

  // ===== 弹幕屏蔽规则 =====
  /// 关键词屏蔽列表
  static List<String> get danmakuFilterKeywords {
    final raw = _box.get('danmakuFilterKeywords', defaultValue: <String>[]);
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return <String>[];
  }

  static set danmakuFilterKeywords(List<String> value) =>
      _box.put('danmakuFilterKeywords', value);

  /// 正则屏蔽列表（原始字符串，无 /.../ 包裹）
  static List<String> get danmakuFilterRegexes {
    final raw = _box.get('danmakuFilterRegexes', defaultValue: <String>[]);
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return <String>[];
  }

  static set danmakuFilterRegexes(List<String> value) =>
      _box.put('danmakuFilterRegexes', value);

  // ===== 字幕翻译 =====
  /// 字幕翻译总开关（默认关闭）
  static bool get subtitleTranslationEnabled =>
      _box.get(SettingBoxKey.subTransEnabled, defaultValue: false);
  static set subtitleTranslationEnabled(bool value) =>
      _box.put(SettingBoxKey.subTransEnabled, value);

  /// 翻译目标语言（默认简体中文）
  static String get subtitleTranslationTargetLang =>
      _box.get(SettingBoxKey.subTransTargetLang, defaultValue: 'zh-Hans');
  static set subtitleTranslationTargetLang(String value) =>
      _box.put(SettingBoxKey.subTransTargetLang, value);

  /// 翻译服务提供商（baidu / azure）
  static String get subtitleTranslationProvider =>
      _box.get(SettingBoxKey.subTransProvider, defaultValue: 'baidu');
  static set subtitleTranslationProvider(String value) =>
      _box.put(SettingBoxKey.subTransProvider, value);

  /// 百度翻译 APP ID
  static String get subtitleTranslationBaiduAppId =>
      _box.get(SettingBoxKey.subTransBaiduAppId, defaultValue: '');
  static set subtitleTranslationBaiduAppId(String value) =>
      _box.put(SettingBoxKey.subTransBaiduAppId, value);

  /// 百度翻译密钥
  static String get subtitleTranslationBaiduSecret =>
      _box.get(SettingBoxKey.subTransBaiduSecret, defaultValue: '');
  static set subtitleTranslationBaiduSecret(String value) =>
      _box.put(SettingBoxKey.subTransBaiduSecret, value);

  /// 百度翻译模式（llm 大模型 / nmt 通用）
  static String get subtitleTranslationBaiduModel =>
      _box.get(SettingBoxKey.subTransBaiduModel, defaultValue: 'llm');
  static set subtitleTranslationBaiduModel(String value) =>
      _box.put(SettingBoxKey.subTransBaiduModel, value);

  /// Azure 翻译 Key
  static String get subtitleTranslationAzureKey =>
      _box.get(SettingBoxKey.subTransAzureKey, defaultValue: '');
  static set subtitleTranslationAzureKey(String value) =>
      _box.put(SettingBoxKey.subTransAzureKey, value);

  /// Azure 翻译区域
  static String get subtitleTranslationAzureRegion =>
      _box.get(SettingBoxKey.subTransAzureRegion, defaultValue: 'eastasia');
  static set subtitleTranslationAzureRegion(String value) =>
      _box.put(SettingBoxKey.subTransAzureRegion, value);

  /// 翻译完成后自动切换为译文
  static bool get subtitleTranslationAutoApply =>
      _box.get(SettingBoxKey.subTransAutoApply, defaultValue: true);
  static set subtitleTranslationAutoApply(bool value) =>
      _box.put(SettingBoxKey.subTransAutoApply, value);

  /// 字幕网站
  static bool get subhdEnabled => _box.get('subhdEnabled', defaultValue: true);
  static set subhdEnabled(bool value) => _box.put('subhdEnabled', value);

  static bool get assrtEnabled => _box.get('assrtEnabled', defaultValue: false);
  static set assrtEnabled(bool value) => _box.put('assrtEnabled', value);

  static String get assrtToken => _box.get('assrtToken', defaultValue: '');
  static set assrtToken(String value) => _box.put('assrtToken', value);

  static bool get openSubtitlesEnabled =>
      _box.get('openSubtitlesEnabled', defaultValue: false);
  static set openSubtitlesEnabled(bool value) =>
      _box.put('openSubtitlesEnabled', value);

  static String get openSubtitlesApiKey =>
      _box.get('openSubtitlesApiKey', defaultValue: '');
  static set openSubtitlesApiKey(String value) =>
      _box.put('openSubtitlesApiKey', value);

  static String get openSubtitlesUsername =>
      _box.get('openSubtitlesUsername', defaultValue: '');
  static set openSubtitlesUsername(String value) =>
      _box.put('openSubtitlesUsername', value);

  static String get openSubtitlesPassword =>
      _box.get('openSubtitlesPassword', defaultValue: '');
  static set openSubtitlesPassword(String value) =>
      _box.put('openSubtitlesPassword', value);

  static bool get xunleiEnabled =>
      _box.get('xunleiEnabled', defaultValue: true);
  static set xunleiEnabled(bool value) => _box.put('xunleiEnabled', value);
}
