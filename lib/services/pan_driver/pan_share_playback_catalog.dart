import 'package:yuanying/services/pan_driver/pan_playback_session.dart';
import 'package:yuanying/services/pan_driver/pan_share_resolver.dart';
import 'package:yuanying/services/pan_driver/pan_share_video_catalog.dart';

class PanSharePreparedPlayback {
  const PanSharePreparedPlayback({
    required this.file,
    required this.session,
  });

  final Map<String, dynamic> file;
  final PanPlaybackSession session;
}

/// 为同一个分享中的多个视频按需创建、刷新并统一释放播放会话。
class PanSharePlaybackCatalog {
  PanSharePlaybackCatalog({
    required this.resolver,
    required this.entry,
    required List<PanShareVideo> videos,
  }) : _videos = {for (final video in videos) video.key: video};

  final PanShareResolver resolver;
  final PanShareEntry entry;
  final Map<String, PanShareVideo> _videos;
  final Map<String, PanPlaybackSession> _sessions = {};
  final Set<String> _usedEpisodes = {};
  bool _released = false;

  Future<PanPlaybackSession> prepareInitial(String key) async {
    final video = _videos[key];
    if (video == null) {
      throw StateError('分享中不存在该视频');
    }
    final existing = _sessions[key];
    if (existing != null) return existing;
    final session = await resolver.preparePlayback(entry, video.file);
    if (_released) {
      await session.release();
      throw StateError('播放会话已经释放');
    }
    _sessions[key] = session;
    return session;
  }

  Future<Map<String, dynamic>?> resolveEpisode(String key) async {
    final video = _videos[key];
    if (video == null || _released) return null;
    var session = _sessions[key];
    session ??= await prepareInitial(key);
    final media = _usedEpisodes.add(key)
        ? session.media
        : await session.refresh();
    return {
      'url': media.url,
      'headers': media.headers,
    };
  }

  Future<void> release() async {
    if (_released) return;
    _released = true;
    final sessions = _sessions.values.toList(growable: false);
    _sessions.clear();
    for (final session in sessions) {
      try {
        await session.release();
      } catch (_) {
        // 单个清理失败不能阻止其他会话释放。
      }
    }
  }
}
