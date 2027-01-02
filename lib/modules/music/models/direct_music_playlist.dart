import 'package:yuanying/t4/models/play_url.dart';
import 'package:yuanying/t4/models/video_detail.dart';

typedef DirectMusicTrackResolver =
    Future<Map<String, dynamic>?> Function(String sourceId);

class DirectMusicTrack {
  const DirectMusicTrack({
    required this.title,
    required this.url,
    required this.sourceId,
    this.headers = const {},
  });

  final String title;
  final String url;
  final String sourceId;
  final Map<String, String> headers;

  static List<DirectMusicTrack> parseList(Object? value) {
    if (value is! List) return const [];
    final tracks = <DirectMusicTrack>[];
    for (var index = 0; index < value.length; index++) {
      final entry = value[index];
      if (entry is! Map) continue;
      final url = entry['url']?.toString().trim() ?? '';
      if (url.isEmpty) continue;
      final sourceId = entry['sourceId']?.toString().trim() ?? '';
      tracks.add(
        DirectMusicTrack(
          title: entry['title']?.toString().trim() ?? '',
          url: url,
          sourceId: sourceId.isEmpty ? url : sourceId,
          headers: _parseHeaders(entry['headers']),
        ),
      );
    }
    return tracks;
  }
}

/// 音乐层的可选直连播放列表。
///
/// 没有传入 `directPlaylist` 时，PlayerCard 和 MusicDetailPage 仍完全使用原
/// T4/洛雪播放逻辑。小程序只在自身详情页已有剧集列表时传入该扩展。
class DirectMusicPlaylist {
  DirectMusicPlaylist({
    required this.tracks,
    required this.title,
    required this.cover,
    required this.sourceName,
    required this.vodId,
    required this.initialIndex,
    required this.resolver,
    required this.supportsFavorite,
    required this.supportsHistory,
    this.favoriteToggler,
    this.favoriteInitial = false,
    this.onClose,
  });

  final List<DirectMusicTrack> tracks;
  final String title;
  final String cover;
  final String sourceName;
  final String vodId;
  final int initialIndex;
  final DirectMusicTrackResolver? resolver;
  final bool supportsFavorite;
  final bool supportsHistory;
  final Future<bool> Function()? favoriteToggler;
  final bool favoriteInitial;
  final Future<void> Function()? onClose;

  static DirectMusicPlaylist? fromArguments(Object? arguments) {
    if (arguments is! Map) return null;
    final tracks = DirectMusicTrack.parseList(arguments['directPlaylist']);
    if (tracks.isEmpty) return null;
    final rawResolver = arguments['directTrackResolver'];
    final resolver = rawResolver is DirectMusicTrackResolver
        ? rawResolver
        : null;
    final rawFavoriteToggler = arguments['directFavoriteToggler'];
    final favoriteToggler = rawFavoriteToggler is Future<bool> Function()
        ? rawFavoriteToggler
        : null;
    final rawOnClose = arguments['directPlaybackClose'];
    final onClose = rawOnClose is Future<void> Function() ? rawOnClose : null;
    final rawIndex = arguments['directInitialIndex'];
    final initialIndex = rawIndex is int
        ? rawIndex.clamp(0, tracks.length - 1)
        : 0;
    final rawTitle = arguments['directTitle']?.toString().trim() ?? '';
    final firstTitle = tracks.first.title.trim();
    final sourceKind = arguments['directSourceKind']?.toString().trim() ?? '';
    final isHiker = sourceKind.toLowerCase() == 'hiker';
    return DirectMusicPlaylist(
      tracks: tracks,
      title: rawTitle.isEmpty
          ? firstTitle.isEmpty
                ? '小程序音乐'
                : firstTitle
          : rawTitle,
      cover: arguments['directPic']?.toString().trim() ?? '',
      sourceName: arguments['sourceName']?.toString().trim().isNotEmpty == true
          ? arguments['sourceName'].toString().trim()
          : isHiker
          ? '小程序'
          : '直连音频',
      vodId: arguments['vodId']?.toString().trim().isNotEmpty == true
          ? arguments['vodId'].toString().trim()
          : 'direct_music_${DateTime.now().microsecondsSinceEpoch}',
      initialIndex: initialIndex,
      resolver: resolver,
      supportsFavorite:
          favoriteToggler != null ||
          (!isHiker && arguments['directSupportsFavorite'] != false),
      supportsHistory: !isHiker && arguments['directSupportsHistory'] != false,
      favoriteToggler: favoriteToggler,
      favoriteInitial: arguments['directFavoriteInitial'] == true,
      onClose: onClose,
    );
  }

  List<Episode> toEpisodes() {
    return [
      for (final track in tracks)
        Episode(
          name: track.title.isEmpty ? title : track.title,
          url: resolver == null ? track.url : track.sourceId,
        ),
    ];
  }

  Future<PlayUrl?> resolveEpisode(Episode episode) async {
    DirectMusicTrack? matched;
    for (final track in tracks) {
      final key = resolver == null ? track.url : track.sourceId;
      if (key == episode.url) {
        matched = track;
        break;
      }
    }
    matched ??= tracks[initialIndex.clamp(0, tracks.length - 1)];
    Map<String, dynamic>? payload;
    if (resolver != null) {
      payload = await resolver!(matched.sourceId);
    } else {
      payload = {'url': matched.url, 'headers': matched.headers};
    }
    if (payload == null) return null;
    final url = payload['url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    final headers = <String, String>{
      ...matched.headers,
      ..._parseHeaders(payload['headers']),
    };
    return PlayUrl(
      parse: 0,
      qualities: [PlayQuality(label: '默认', url: url)],
      headers: headers.isEmpty ? null : headers,
    );
  }
}

Map<String, String> _parseHeaders(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value != null) entry.key.toString(): entry.value.toString(),
  };
}
