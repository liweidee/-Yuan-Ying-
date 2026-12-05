import 'package:yuanying/modules/live/models/live_channel.dart';

abstract final class LiveChannelState {
  /// 静默刷新频道表后恢复当前频道与其已选线路。
  static LiveChannel? restoreAfterRefresh(
    LiveChannel previous,
    List<LiveChannel> refreshed,
  ) {
    for (final channel in refreshed) {
      if (channel.name != previous.name) continue;
      final selectedIndex = channel.urls.indexOf(previous.currentUrl);
      channel.currentUrlIndex = selectedIndex >= 0 ? selectedIndex : 0;
      return channel;
    }
    return null;
  }

  /// 当前媒体已经播放，但刷新后的源删除了该线路时，必须从新线路重开，
  /// 否则 UI 会显示第 1 条而实际仍在播放旧地址。
  static bool shouldRestartAfterRefresh(
    LiveChannel previous,
    LiveChannel? refreshed, {
    required bool wasPlaying,
    required bool userPaused,
  }) {
    if (!wasPlaying || userPaused || refreshed == null) return false;
    if (refreshed.urls.isEmpty) return false;
    return !refreshed.urls.contains(previous.currentUrl);
  }
}
