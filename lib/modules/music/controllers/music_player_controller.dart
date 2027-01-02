// lib/modules/music/controllers/music_player_controller.dart
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/t4/models/play_url.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/services/resource_sniffer.dart';
import 'package:yuanying/services/parser_service.dart';
import 'package:yuanying/modules/music/services/audio_player_handler.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/utils/toast_utils.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:yuanying/core/constants/app_constants.dart';
import 'package:yuanying/services/playback_audio_session.dart';

// ===== 音频文件后缀列表 =====
const List<String> _audioExtensions = [
  '.mp3',
  '.m4a',
  '.aac',
  '.flac',
  '.wav',
  '.ogg',
  '.opus',
  '.wma',
  '.alac',
];

enum MusicPlayMode {
  signalLoop(1, '单曲循环', Icons.repeat_one),
  random(2, '随机播放', Icons.shuffle),
  listLoop(3, '列表循环', Icons.repeat),
  listOrder(4, '顺序播放', Icons.list);

  const MusicPlayMode(this.value, this.name, this.icon);
  final int value;
  final String name;
  final IconData icon;

  static MusicPlayMode getByValue(int value) {
    return values.firstWhere((element) => element.value == value);
  }
}

enum InsertNextResult {
  inserted,
  moved,
  alreadyCurrent,
  alreadyNext,
  emptyQueue,
}

enum MusicPauseReason { none, user, exclusiveMedia, system }

class MusicPlayerController extends GetxController {
  final AudioPlayerHandler _handler = AudioPlayerHandler();
  AudioPlayerHandler get handler => _handler;

  SourceManager get _sourceManager => Get.find<SourceManager>();

  // ===== 播放列表 =====
  final RxList<Episode> playlist = <Episode>[].obs;
  final RxInt currentIndex = 0.obs;
  final RxBool playing = false.obs;
  final RxBool isLoading = false.obs;
  final RxInt positionTick = 0.obs;
  MusicPauseReason _pauseReason = MusicPauseReason.none;
  MusicPauseReason get pauseReason => _pauseReason;
  bool _supportsFavorite = true;
  bool _supportsHistory = true;
  bool _showLoadingWhileResolving = false;
  Future<bool> Function()? _externalFavoriteToggler;
  final RxBool externalFavorite = false.obs;
  bool get supportsFavorite => _supportsFavorite;
  bool get supportsHistory => _supportsHistory;
  bool get hasExternalFavorite => _externalFavoriteToggler != null;

  // ===== 歌曲信息 =====
  final RxString coverUrl = ''.obs;
  final RxString author = ''.obs;
  final RxString albumName = ''.obs;
  final RxString lyric = ''.obs;
  final RxString currentPlayUrl = ''.obs;
  bool _lastPlaybackSucceeded = false;
  bool get lastPlaybackSucceeded => _lastPlaybackSucceeded;

  // ===== 播放模式 =====
  final Rx<MusicPlayMode> playMode = MusicPlayMode.listLoop.obs;

  final RxInt favoriteVersion = 0.obs;

  // ===== 渠道标记 =====
  final RxString currentChannel = 't4'.obs;
  final RxString currentSourceKind = ''.obs;

  bool get isLxChannel => currentChannel.value == 'lx';

  void setChannel(String channel) {
    currentChannel.value = channel;
  }

  // ===== 解析相关 =====
  final RxList<ParserSource> parserSources = <ParserSource>[].obs;
  final Rxn<ParserSource> currentParser = Rxn<ParserSource>();
  final RxBool showParserButton = false.obs;
  final RxBool isManualParser = false.obs;

  // ===== 当前 vodId =====
  String? _currentVodId;
  String? get currentVodId => _currentVodId;

  /// 当前线路名（PlaySource.name），供历史记录使用
  String? _currentSourceName;
  String? get currentSourceName => _currentSourceName;

  /// 当前播放列表实际使用的站点配置。
  ///
  /// 通用音频可能从独立站点打开，不能始终回退到全局 currentSite，
  /// 否则收藏和历史的 api_url/site_key 会指向错误来源。
  Map<String, dynamic>? _currentPlaybackSite;

  Map<String, dynamic>? get currentPlaybackSite =>
      _currentPlaybackSite ?? _sourceManager.currentSite.value;

  void setPlaybackSite(Map<String, dynamic>? site) {
    _currentPlaybackSite = site;
  }

  /// 当前单曲标识。
  ///
  /// 洛雪队列的 Episode.url 保存的是单曲 ID，而 _currentVodId 保存的是
  /// lx_<第一首歌曲ID> 这种播放上下文 ID，不能用于收藏、下载等单曲操作。
  String? get currentTrackId =>
      isLxChannel ? currentEpisode?.url : _currentVodId;

  /// 当前播放项的唯一上下文标识，用于过滤过期的异步歌词结果。
  String? get currentEpisodeKey => episodeKeyAt(currentIndex.value);

  String? episodeKeyAt(int index) {
    if (index < 0 || index >= playlist.length) return null;
    return '${_currentVodId ?? ''}::$index::${playlist[index].url}';
  }

  bool setLyricForEpisode(String? episodeKey, String lrcText) {
    if (episodeKey == null || episodeKey != currentEpisodeKey) return false;
    lyric.value = lrcText;
    return true;
  }

  // ===== 定时器相关 =====
  final RxInt timerMinutes = 0.obs;
  final RxBool stopAfterCurrent = false.obs;
  Timer? _timer;

  // ===== 倍速 =====
  final RxDouble speed = 1.0.obs;
  final List<double> speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  // ===== 跳过片头片尾 =====
  final RxInt skipStartDuration = 0.obs;
  final RxInt skipEndDuration = 0.obs;
  bool _skipEndTriggered = false;

  Episode? get currentEpisode {
    if (playlist.isEmpty || currentIndex.value >= playlist.length) return null;
    return playlist[currentIndex.value];
  }

  VoidCallback? onPlayCompleted;

  /// URL 提供者——由 setPlaylist 的调用方注入
  Future<PlayUrl?> Function(Episode episode)? _urlFetcher;
  Future<void> Function()? _playbackDisposer;

  /// 防抖锁——防止 onPlayCompleted 被短时间内重复触发
  bool _handlingCompleted = false;

  @override
  void onInit() {
    super.onInit();
    _loadPlayMode();

    _handler.player.onPlayCompleted = _handlePlayCompleted;
    _handler.onPlaybackFailed = _handleAsyncPlaybackFailure;

    // 接管系统控制栏的上一首/下一首
    _handler.onSkipToPrevious = () => playPrev();
    _handler.onSkipToNext = () => playNext();

    // 暂停时保留音频会话和 Now Playing 状态，不启动静音音频。
    _handler.player.playingStream.listen((isPlaying) {
      playing.value = isPlaying;
    });

    // 监听位置变化以实现跳过片头片尾
    _handler.player.positionStream.listen((position) {
      positionTick.value = position.inMilliseconds;
      _checkSkip(position);
    });
  }

  void _handleAsyncPlaybackFailure(Object error) {
    _lastPlaybackSucceeded = false;
    currentPlayUrl.value = '';
    ToastUtils.show('播放中断，请重试或切换歌曲');
  }

  @override
  void onClose() {
    _cancelTimer();
    unawaited(PlaybackAudioSession.instance.deactivateAndNotifyOthers());
    _handler.disposeHandler();
    super.onClose();
  }

  // ===== 初始化 =====
  Future<void> init() async {
    await _handler.player.init();
  }

  /// 解析音乐详情可恢复的曲目索引。
  ///
  /// 按钮展示和实际播放必须使用同一份结果：优先使用历史/收藏入口传入的
  /// 有效曲目，其次匹配当前源的成功播放历史，最后回落到按详情保存的索引。
  /// 任何越界索引或已不存在的曲目名都不会被当作有效恢复记录。
  int? resolveResumeIndexForDetail({
    required String vodId,
    required List<Episode> episodes,
    int? explicitIndex,
    String? explicitName,
    String? apiUrl,
  }) {
    if (vodId.isEmpty || episodes.isEmpty) return null;

    int? matchIndex(int? value) {
      if (value == null || value < 0 || value >= episodes.length) return null;
      return value;
    }

    int? matchName(String? value) {
      final name = value?.trim() ?? '';
      if (name.isEmpty) return null;
      final index = episodes.indexWhere((episode) => episode.name == name);
      return index >= 0 ? index : null;
    }

    final explicit = matchName(explicitName) ?? matchIndex(explicitIndex);
    if (explicit != null) return explicit;

    if (_supportsHistory) {
      final normalizedApiUrl = apiUrl?.trim() ?? '';
      if (normalizedApiUrl.isNotEmpty) {
        for (final item in GStorage.getHistory()) {
          if (item['vod_id']?.toString() != vodId ||
              item['api_url']?.toString() != normalizedApiUrl ||
              item['detail_type']?.toString() != DetailType.audio) {
            continue;
          }
          final episodeIndex = item['episode_index'];
          final history =
              matchName(item['episode_name']?.toString()) ??
              matchIndex(episodeIndex is num ? episodeIndex.toInt() : null);
          if (history != null) return history;
        }
      }
    }

    return matchIndex(_loadCurrentIndex(vodId));
  }

  // ===== 播放列表 =====
  void setPlaylist(
    List<Episode> episodes, {
    int initialIndex = 0,
    String? vodId,
    String? sourceName, // 当前线路名
    int? resumeEpisodeIndex, // 历史恢复曲目索引
    String? resumeEpisodeName, // 历史恢复曲目名称（名称匹配优先）
    Future<PlayUrl?> Function(Episode episode)? urlFetcher,
    String channel = 't4',
    Map<String, dynamic>? playbackSite,
    bool supportsFavorite = true,
    bool supportsHistory = true,
    Future<bool> Function()? favoriteToggler,
    bool favoriteInitial = false,
    bool showLoadingWhileResolving = false,
    Future<void> Function()? playbackDisposer,
  }) {
    if (episodes.isEmpty) return;

    setChannel(channel);
    currentSourceKind.value = playbackSite?['key']?.toString().trim() ?? '';
    _externalFavoriteToggler = favoriteToggler;
    externalFavorite.value = favoriteInitial;
    _supportsFavorite = supportsFavorite || favoriteToggler != null;
    _supportsHistory = supportsHistory;
    _showLoadingWhileResolving = showLoadingWhileResolving;
    _currentPlaybackSite = playbackSite;
    _urlFetcher = urlFetcher;
    final previousDisposer = _playbackDisposer;
    if (previousDisposer != null && previousDisposer != playbackDisposer) {
      unawaited(previousDisposer());
    }
    _playbackDisposer = playbackDisposer;
    _currentSourceName = sourceName;

    skipStartDuration.value = 0;
    skipEndDuration.value = 0;

    playlist.value = episodes;
    _currentVodId = vodId;

    int savedIndex = initialIndex;

    // 优先级 1：历史记录传入的 resume 索引（名称优先匹配，防索引错位）
    if (resumeEpisodeIndex != null &&
        resumeEpisodeIndex >= 0 &&
        resumeEpisodeIndex < episodes.length) {
      savedIndex = resumeEpisodeIndex;
      if (resumeEpisodeName != null && resumeEpisodeName.isNotEmpty) {
        final found = episodes.indexWhere((e) => e.name == resumeEpisodeName);
        if (found >= 0) savedIndex = found;
      }
    } else if (vodId != null && vodId.isNotEmpty) {
      // 优先级 2：本地存储索引（收藏 / 常规进入）
      final loaded = _loadCurrentIndex(vodId);
      if (loaded != null && loaded >= 0 && loaded < episodes.length) {
        savedIndex = loaded;
      }
    }

    currentIndex.value = savedIndex;
  }

  Future<bool?> toggleExternalFavorite() async {
    final toggler = _externalFavoriteToggler;
    if (toggler == null) return null;
    final next = await toggler();
    externalFavorite.value = next;
    favoriteVersion.value++;
    return next;
  }

  void updateSongInfo({String? cover, String? author, String? album}) {
    if (cover != null) coverUrl.value = cover;
    if (author != null) this.author.value = author;
    if (album != null) albumName.value = album;

    _handler.updateMetadata(
      cover: cover,
      artist: author,
      album: album,
    );
  }

  void notifyFavoriteChanged() {
    favoriteVersion.value++;
  }

  void _addToHistory() {
    if (!_supportsHistory) return;
    if (_currentVodId == null || _currentVodId!.isEmpty) return;
    final episode = currentEpisode;
    if (episode == null) return;

    if (isLxChannel) return;

    final sourceManager = Get.find<SourceManager>();
    final site = currentPlaybackSite;
    final apiUrl = site?['api']?.toString() ?? '';
    if (apiUrl.isEmpty) return;

    final historyList = GStorage.getHistory();
    final existingIndex = historyList.indexWhere(
      (item) => item['vod_id'] == _currentVodId && item['api_url'] == apiUrl,
    );

    // ===== 拼装带源类型标签的显示名 =====
    final baseName = site?['name']?.toString() ?? '音乐';
    final typeLabel = SourceManager.sourceTypeLabel(site);
    final typeName = typeLabel.isEmpty ? baseName : '$baseName ($typeLabel)';

    final historyItem = {
      'vod_id': _currentVodId,
      'vod_name': episode.name,
      'vod_pic': coverUrl.value,
      'vod_remarks': episode.name,
      'vod_tag': '',
      'type_name': typeName,
      'api_url': apiUrl,
      'site_key': site?['key']?.toString() ?? '',
      'config_key': sourceManager.currentConfigKey.value,
      'progress': '', // 不记录进度
      'watchTime': DateTime.now().millisecondsSinceEpoch,
      'detail_type': DetailType.audio,
      // ===== 新增：集数与线路（供下次续播定位） =====
      'episode_index': currentIndex.value,
      'episode_name': episode.name,
      'source_index': 0, // 音频单线路，固定 0
      'source_name': _currentSourceName ?? '',
    };

    if (existingIndex != -1) {
      historyList[existingIndex] = historyItem;
    } else {
      historyList.insert(0, historyItem);
    }
    GStorage.saveHistory(historyList);
  }

  // ===== 核心播放方法 =====
  bool _isAudioFileUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final path = uri.path;
      final ext = path.split('.').last.toLowerCase();
      return _audioExtensions.contains('.$ext');
    } catch (_) {
      return false;
    }
  }

  Future<void> playWithUrl(PlayUrl playUrl, {int? index}) async {
    final targetIndex = index ?? currentIndex.value;
    if (targetIndex < 0 || targetIndex >= playlist.length) return;

    if (!isLxChannel) {
      currentChannel.value = 't4';
    }

    isLoading.value = true;
    _pauseReason = MusicPauseReason.none;
    _lastPlaybackSucceeded = false;
    currentIndex.value = targetIndex;
    _skipEndTriggered = false;
    final episode = playlist[targetIndex];

    if (_currentVodId != null && _currentVodId!.isNotEmpty) {
      _saveCurrentIndex(_currentVodId!, targetIndex);
    }

    try {
      final url = playUrl.defaultUrl;
      if (url != null && _isAudioFileUrl(url)) {
        await _handleDirectPlay(playUrl, episode);
        return;
      }

      if (playUrl.needParser) {
        await _handleParser(playUrl, episode);
        return;
      }

      if (playUrl.isDirect) {
        await _handleDirectPlay(playUrl, episode);
        return;
      }

      if (playUrl.needSniff) {
        await _handleSniff(playUrl, episode);
        return;
      }

      ToastUtils.show('未知的播放类型');
    } catch (e) {
      ToastUtils.show('播放失败: $e');
    } finally {
      isLoading.value = false;
    }
  }

  // ===== 直链播放 =====
  Future<void> _handleDirectPlay(PlayUrl playUrl, Episode episode) async {
    final url = playUrl.defaultUrl;
    if (url == null || url.isEmpty) {
      ToastUtils.show('获取播放地址失败');
      return;
    }

    currentPlayUrl.value = url;
    _handleLyric(playUrl);

    try {
      await _handler.player.stop();
      await Future.delayed(const Duration(milliseconds: 100));
      await _handler.play(
        music: episode,
        url: url,
        headers: playUrl.headers,
      );
      _lastPlaybackSucceeded = true;
      _addToHistory();
      _handler.current = episode;
      await _handler.player.audio.setSpeed(speed.value);
    } catch (e) {
      _lastPlaybackSucceeded = false;
      if (e.toString().contains('PlayerInterruptedException')) {
        return;
      }
      currentPlayUrl.value = '';
      rethrow;
    }
  }

  // ===== 嗅探播放 =====
  Future<void> _handleSniff(PlayUrl playUrl, Episode episode) async {
    final site = currentPlaybackSite;
    String? sniffUrl = playUrl.defaultUrl;

    if (sniffUrl == null || sniffUrl.isEmpty) {
      ToastUtils.show('嗅探URL无效');
      return;
    }

    if (!sniffUrl.startsWith('http://') && !sniffUrl.startsWith('https://')) {
      final apiBase = site?['api']?.toString() ?? '';
      if (apiBase.isNotEmpty) {
        final uri = Uri.parse(apiBase);
        final baseWithoutQuery = uri
            .replace(query: '', fragment: '')
            .toString();
        final baseUrl = baseWithoutQuery.endsWith('/')
            ? baseWithoutQuery
            : '$baseWithoutQuery/';
        final relativePath = sniffUrl.startsWith('/')
            ? sniffUrl.substring(1)
            : sniffUrl;
        sniffUrl = baseUrl + relativePath;
      } else {
        ToastUtils.show('无法获取播放地址');
        return;
      }
    }

    _showSniffLoading();

    final sniffedUrl = await ResourceSniffer.sniff(
      url: sniffUrl,
      headers: playUrl.headers,
      script: playUrl.script,
      useWebView: true,
    );

    SmartDialog.dismiss();

    if (sniffedUrl == null) {
      ToastUtils.show('嗅探失败，请尝试其他方式');
      return;
    }

    final sniffedPlayUrl = PlayUrl(
      parse: 0,
      qualities: [PlayQuality(label: '嗅探', url: sniffedUrl)],
      headers: playUrl.headers,
      lrc: playUrl.lrc,
      danmaku: playUrl.danmaku,
    );

    await _handleDirectPlay(sniffedPlayUrl, episode);
  }

  // ===== 解析播放 =====
  Future<void> _handleParser(PlayUrl playUrl, Episode episode) async {
    _loadParsers();

    if (parserSources.isEmpty) {
      ToastUtils.show('暂无可用解析源');
      return;
    }

    showParserButton.value = true;

    _showParserLoading();

    final result = await _parseWithAllParsers(
      playUrl,
      preferredParser: isManualParser.value ? currentParser.value : null,
    );

    SmartDialog.dismiss(force: true);

    if (result != null) {
      await _handleDirectPlay(result, episode);
    } else {
      if (isManualParser.value && currentParser.value != null) {
        ToastUtils.show('${currentParser.value!.name} 解析失败');
      } else {
        ToastUtils.show('所有解析源均失败，请切换线路');
      }
    }
  }

  // ===== 歌词处理 =====
  void _handleLyric(PlayUrl playUrl) {
    final episodeKey = currentEpisodeKey;
    if (playUrl.lrc != null && playUrl.lrc!.isNotEmpty) {
      _loadLyricFromUrl(playUrl.lrc!, episodeKey);
    } else if (playUrl.danmaku != null && playUrl.danmaku!.isNotEmpty) {
      setLyricForEpisode(episodeKey, playUrl.danmaku!);
    } else if (!isLxChannel) {
      // 洛雪歌词由 LxLyricApiService 异步获取。这里若立即清空，
      // 会把异步歌词结果覆盖掉，导致切歌后一直显示暂无歌词。
      setLyricForEpisode(episodeKey, '');
    }
  }

  Future<void> _loadLyricFromUrl(String url, String? episodeKey) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        setLyricForEpisode(episodeKey, response.body);
      }
    } catch (e) {}
  }

  // ===== 解析相关 =====
  void _loadParsers() {
    final parseList = _sourceManager.parses;
    if (parseList.isNotEmpty) {
      final sources = parseList
          .map((e) => ParserSource.fromJson(e))
          .where((e) => e.url.isNotEmpty)
          .toList();
      parserSources.value = sources;
    }
  }

  Future<PlayUrl?> _parseWithAllParsers(
    PlayUrl playUrl, {
    ParserSource? preferredParser,
  }) async {
    final sources = parserSources;
    if (sources.isEmpty) return null;

    if (preferredParser != null) {
      return _processWithParser(playUrl, preferredParser);
    }

    for (final parser in sources) {
      final result = await _processWithParser(playUrl, parser);
      if (result != null) {
        currentParser.value = parser;
        return result;
      }
    }
    return null;
  }

  Future<PlayUrl?> _processWithParser(
    PlayUrl playUrl,
    ParserSource parser,
  ) async {
    try {
      final fullUrl =
          '${parser.url}${Uri.encodeComponent(playUrl.defaultUrl ?? '')}';

      if (parser.type == 1) {
        final response = await Dio().get(
          fullUrl,
          options: Options(
            headers: parser.headers ?? {},
            sendTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
        final data = response.data;
        if (data is Map) {
          final url =
              data['url']?.toString() ??
              data['playUrl']?.toString() ??
              data['play_url']?.toString();
          if (url != null && url.startsWith('http')) {
            return PlayUrl(
              parse: 0,
              qualities: [PlayQuality(label: '解析', url: url)],
              headers: parser.headers,
            );
          }
        }
        return null;
      }

      if (parser.type == 0) {
        final sniffedUrl = await ResourceSniffer.sniff(
          url: fullUrl,
          headers: parser.headers,
          useWebView: true,
        );
        if (sniffedUrl != null) {
          return PlayUrl(
            parse: 0,
            qualities: [PlayQuality(label: '解析', url: sniffedUrl)],
            headers: parser.headers,
          );
        }
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // ===== 加载提示 =====
  void _showSniffLoading() {
    SmartDialog.show(
      maskColor: Colors.black54,
      animationType: SmartAnimationType.scale,
      builder: (_) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '正在嗅探播放地址...',
              style: TextStyle(color: Colors.white, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  void _showParserLoading() {
    SmartDialog.show(
      maskColor: Colors.black54,
      animationType: SmartAnimationType.scale,
      builder: (_) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '正在解析中...',
              style: TextStyle(color: Colors.white, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  // ===== 播放控制 =====
  Future<void> pause() async {
    _pauseReason = MusicPauseReason.user;
    // 暂停逻辑完全由 playingStream 统一处理（2 秒后启动静音保活）
    await _handler.pause();
  }

  /// 视频、短剧等场景进入时暂停音乐；退出场景不会自动继续。
  Future<void> pauseForExclusiveMedia() async {
    if (!_handler.player.isPlaying) return;
    _pauseReason = MusicPauseReason.exclusiveMedia;
    await _handler.pause();
  }

  Future<void> togglePlay() async {
    try {
      if (_handler.player.isPlaying) {
        _pauseReason = MusicPauseReason.user;
        await _handler.pause();
      } else {
        _pauseReason = MusicPauseReason.none;
        await _handler.play();
      }
    } catch (e) {
      ToastUtils.show('播放失败: $e');
    }
  }

  Future<void> playNext() async {
    final nextIndex = _getNextIndex();
    if (nextIndex < 0) {
      ToastUtils.show('已是最后一首');
      return;
    }
    await _playIndexWithFetcher(nextIndex);
  }

  Future<void> playPrev() async {
    final prevIndex = _getPrevIndex();
    if (prevIndex < 0) {
      ToastUtils.show('已是第一首');
      return;
    }
    await _playIndexWithFetcher(prevIndex);
  }

  /// 将歌曲插入当前曲目之后；已存在时移动到下一位置而不是重复添加。
  InsertNextResult insertNextTrack(Episode episode) {
    if (playlist.isEmpty) return InsertNextResult.emptyQueue;

    var current = currentIndex.value.clamp(0, playlist.length - 1);
    final existing = playlist.indexWhere((item) => item.url == episode.url);
    if (existing == current) return InsertNextResult.alreadyCurrent;
    if (existing == current + 1) return InsertNextResult.alreadyNext;

    var result = InsertNextResult.inserted;
    if (existing >= 0) {
      playlist.removeAt(existing);
      if (existing < current) current--;
      currentIndex.value = current;
      result = InsertNextResult.moved;
    }
    final insertIndex = (current + 1).clamp(0, playlist.length);
    playlist.insert(insertIndex, episode);
    if (_currentVodId != null && _currentVodId!.isNotEmpty) {
      _saveCurrentIndex(_currentVodId!, currentIndex.value);
    }
    _handler.notifyStateChanged();
    return result;
  }

  /// 播放队列中的指定歌曲。
  ///
  /// 队列 UI 不再直接修改 currentIndex 后调用详情页回调，避免详情页关闭后
  /// 只更新 UI 索引但不真正播放。
  Future<void> playIndex(int index) => _playIndexWithFetcher(index);

  /// 从当前队列移除指定位置的单曲。
  ///
  /// expectedTrackId 用于防止页面和控制器队列已经错位时误删其他歌曲。
  Future<bool> removeTrackAt(
    int removedIndex, {
    String? expectedTrackId,
  }) async {
    if (removedIndex < 0 || removedIndex >= playlist.length) return false;
    if (expectedTrackId != null &&
        playlist[removedIndex].url != expectedTrackId) {
      return false;
    }

    final previousIndex = currentIndex.value;
    final removingCurrent = removedIndex == previousIndex;

    if (removingCurrent) {
      try {
        await _handler.player.stop();
      } catch (_) {}
      playing.value = false;
      lyric.value = '';
      currentPlayUrl.value = '';
    }

    playlist.removeAt(removedIndex);

    if (playlist.isEmpty) {
      currentIndex.value = 0;
      _handler.current = null;
    } else if (removedIndex < previousIndex) {
      currentIndex.value = previousIndex - 1;
    } else if (removingCurrent) {
      currentIndex.value = removedIndex >= playlist.length
          ? playlist.length - 1
          : removedIndex;
    }

    if (_currentVodId != null && _currentVodId!.isNotEmpty) {
      _saveCurrentIndex(_currentVodId!, currentIndex.value);
    }
    _handler.notifyStateChanged();

    if (removingCurrent && playlist.isNotEmpty) {
      unawaited(playIndex(currentIndex.value));
    }
    return true;
  }

  /// 用户主动关闭播放条
  ///
  /// 停止音乐播放并释放音频会话，让其他应用恢复播放。
  Future<void> closePlayer() async {
    try {
      await _handler.player.stop();
    } catch (_) {}
    playing.value = false;

    await PlaybackAudioSession.instance.deactivateAndNotifyOthers();
  }

  /// 明确关闭并清空当前播放上下文。
  ///
  /// 与仅暂停不同，此方法用于小程序底部播放条的关闭按钮：关闭后不会在页面
  /// 重建时继续显示该播放条，也不会残留上一来源的收藏/歌词能力状态。
  Future<void> dismissPlayback() async {
    await closePlayer();
    currentPlayUrl.value = '';
    _pauseReason = MusicPauseReason.none;
    _cancelTimer();
    timerMinutes.value = 0;
    onPlayCompleted = null;
    _handler.isSwitchingTrack = false;
    _lastPlaybackSucceeded = false;
    _handlingCompleted = false;
    playlist.clear();
    currentIndex.value = 0;
    coverUrl.value = '';
    author.value = '';
    albumName.value = '';
    lyric.value = '';
    _currentVodId = null;
    _currentSourceName = null;
    _currentPlaybackSite = null;
    _urlFetcher = null;
    final disposer = _playbackDisposer;
    _playbackDisposer = null;
    if (disposer != null) {
      try {
        await disposer();
      } catch (_) {}
    }
    _externalFavoriteToggler = null;
    externalFavorite.value = false;
    _supportsFavorite = true;
    _supportsHistory = true;
    _showLoadingWhileResolving = false;
    skipStartDuration.value = 0;
    skipEndDuration.value = 0;
    currentSourceKind.value = '';
    setChannel('t4');
    _handler
      ..updateMetadata(cover: '', artist: '', album: '')
      ..notifyStateChanged();
    favoriteVersion.value++;
  }

  /// 内部切歌——统一路径
  Future<void> _playIndexWithFetcher(int index) async {
    if (index < 0 || index >= playlist.length) return;

    currentIndex.value = index;
    if (_currentVodId != null && _currentVodId!.isNotEmpty) {
      _saveCurrentIndex(_currentVodId!, index);
    }

    _handler.isSwitchingTrack = true;
    _handler.notifyStateChanged();

    try {
      final fetcher = _urlFetcher;
      if (fetcher != null) {
        if (_showLoadingWhileResolving) isLoading.value = true;
        try {
          final episode = playlist[index];
          final playUrl = await fetcher(episode);
          if (playUrl != null) {
            await playWithUrl(playUrl, index: index);
            return;
          }
        } catch (_) {}
      }
      // 兜底：走 UI 层回调
      onPlayCompleted?.call();
    } finally {
      if (_showLoadingWhileResolving) isLoading.value = false;
      _handler.isSwitchingTrack = false;
      _handler.notifyStateChanged();
    }
  }

  Future<void> seek(Duration position) async {
    await _handler.seek(position);
  }

  Future<void> resetPlayer() async {
    await _handler.player.stop();
    await _handler.player.seek(Duration.zero);
    lyric.value = '';
    currentPlayUrl.value = '';
    playing.value = false;
  }

  // ===== 播放模式 =====
  void togglePlayMode() {
    final modes = MusicPlayMode.values;
    final current = playMode.value;
    final index = modes.indexOf(current);
    playMode.value = modes[(index + 1) % modes.length];
    _savePlayMode(playMode.value);
    ToastUtils.show('切换到 ${playMode.value.name}');
  }

  bool get canPlayPrevious {
    if (playlist.isEmpty) return false;
    if (playMode.value == MusicPlayMode.listOrder) {
      return currentIndex.value > 0;
    }
    return true;
  }

  bool get canPlayNext {
    if (playlist.isEmpty) return false;
    if (playMode.value == MusicPlayMode.listOrder) {
      return currentIndex.value < playlist.length - 1;
    }
    return true;
  }

  // ===== 倍速方法 =====
  Future<void> setSpeed(double newSpeed) async {
    speed.value = newSpeed;
    await _handler.player.audio.setSpeed(newSpeed);
  }

  void toggleSpeed() {
    final current = speed.value;
    final index = speedOptions.indexOf(current);
    final nextIndex = (index + 1) % speedOptions.length;
    setSpeed(speedOptions[nextIndex]);
  }

  // ===== 跳过片头片尾 =====
  void _checkSkip(Duration position) {
    final start = skipStartDuration.value;
    final end = skipEndDuration.value;
    final duration = _handler.player.duration;
    if (duration.inSeconds == 0) return;

    if (start > 0 && position.inSeconds < start) {
      _handler.seek(Duration(seconds: start));
      return;
    }

    if (end > 0 && duration.inSeconds > end) {
      final target = duration.inSeconds - end;
      if (position.inSeconds < target || _skipEndTriggered) return;
      _skipEndTriggered = true;
      unawaited(_handleSkipEnd());
    }
  }

  Future<void> _handleSkipEnd() async {
    try {
      if (stopAfterCurrent.value) {
        stopAfterCurrent.value = false;
        timerMinutes.value = 0;
        await _handler.pause();
        return;
      }

      final nextIndex = _getNextIndex();
      await _handler.pause();
      if (nextIndex >= 0) {
        await _playIndexWithFetcher(nextIndex);
      }
    } catch (e) {
      ToastUtils.show('跳过片尾失败: $e');
    }
  }

  // ===== 定时器方法 =====
  void setTimer(int minutes) {
    _cancelTimer();
    stopAfterCurrent.value = false;
    if (minutes == -1) {
      stopAfterCurrent.value = true;
      timerMinutes.value = -1;
      ToastUtils.show('将在当前曲目播放完毕后暂停');
    } else if (minutes > 0) {
      timerMinutes.value = minutes;
      _timer = Timer(Duration(minutes: minutes), () {
        _handleTimerEnd();
      });
      ToastUtils.show('已设置 ${minutes} 分钟后暂停');
    } else {
      timerMinutes.value = 0;
      ToastUtils.show('已取消定时');
    }
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _handleTimerEnd() {
    _cancelTimer();
    timerMinutes.value = 0;
    if (isPlaying) {
      pause();
      ToastUtils.show('定时结束，已暂停播放');
    } else {
      ToastUtils.show('定时结束，但播放器已暂停');
    }
  }

  // ===== 内部方法 =====
  Future<void> _handlePlayCompleted() async {
    if (_handlingCompleted) return;
    _handlingCompleted = true;

    try {
      // 场景 1：定时"播放完当前曲目"
      if (stopAfterCurrent.value) {
        stopAfterCurrent.value = false;
        timerMinutes.value = 0;
        try {
          await _handler.player.stop();
        } catch (_) {}
        playing.value = false;
        ToastUtils.show('当前曲目已播放完毕，已暂停');
        // playingStream 会触发暂停逻辑，2 秒后启动静音保活
        await Future.delayed(const Duration(milliseconds: 500));
        return;
      }

      // 场景 2：正常切歌
      final nextIndex = _getNextIndex();
      if (nextIndex >= 0) {
        await _playIndexWithFetcher(nextIndex);
        await Future.delayed(const Duration(milliseconds: 300));
      } else {
        await _handler.pause();
        playing.value = false;
        ToastUtils.show('播放列表已结束');
        // playingStream 会触发暂停逻辑，2 秒后启动静音保活
        await Future.delayed(const Duration(milliseconds: 500));
      }
    } finally {
      _handlingCompleted = false;
    }
  }

  int _getNextIndex() {
    if (playlist.isEmpty) return -1;
    switch (playMode.value) {
      case MusicPlayMode.signalLoop:
        return currentIndex.value;
      case MusicPlayMode.random:
        return Random().nextInt(playlist.length);
      case MusicPlayMode.listLoop:
        return (currentIndex.value + 1) % playlist.length;
      case MusicPlayMode.listOrder:
        if (currentIndex.value >= playlist.length - 1) return -1;
        return currentIndex.value + 1;
    }
  }

  int _getPrevIndex() {
    if (playlist.isEmpty) return -1;
    switch (playMode.value) {
      case MusicPlayMode.signalLoop:
        return currentIndex.value;
      case MusicPlayMode.random:
        return Random().nextInt(playlist.length);
      case MusicPlayMode.listLoop:
        return (currentIndex.value - 1 + playlist.length) % playlist.length;
      case MusicPlayMode.listOrder:
        if (currentIndex.value <= 0) return -1;
        return currentIndex.value - 1;
    }
  }

  // ===== 播放索引存储 =====
  static const String _storageMusicIndex = 'music_index_';

  void _saveCurrentIndex(String vodId, int index) {
    // Hive 单 key 上限 255 字符，vod_id 可能是长 URL，用 hashCode 兜底
    final key = vodId.length <= 200
        ? '$_storageMusicIndex$vodId'
        : '$_storageMusicIndex${vodId.hashCode}_${vodId.length}';
    StorageManager.setSetting(key, index);
  }

  int? _loadCurrentIndex(String vodId) {
    final key = vodId.length <= 200
        ? '$_storageMusicIndex$vodId'
        : '$_storageMusicIndex${vodId.hashCode}_${vodId.length}';
    return StorageManager.getSetting<int>(key);
  }

  void _savePlayMode(MusicPlayMode mode) {
    StorageManager.setSetting(SettingBoxKey.musicPlayMode, mode.value);
  }

  void _loadPlayMode() {
    final value = StorageManager.getSetting<int>(SettingBoxKey.musicPlayMode);
    if (value != null) {
      playMode.value = MusicPlayMode.getByValue(value);
    }
  }

  // ===== 对外属性 =====
  bool get isPlaying => _handler.player.isPlaying;
  Duration get position => _handler.player.position;
  Duration get duration => _handler.player.duration;
  Stream<Duration> get positionStream => _handler.player.positionStream;
  String get currentSongName => currentEpisode?.name ?? '未选择歌曲';
}
