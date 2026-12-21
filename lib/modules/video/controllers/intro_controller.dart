import 'package:get/get.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/storage.dart';

/// 简介控制器 - 管理详情数据
class IntroController extends GetxController {
  final Rx<VideoDetail?> videoDetail = Rx<VideoDetail?>(null);
  final RxInt displaySourceIndex = 0.obs;
  final RxInt currentSourceIndex = 0.obs;
  final RxInt currentEpisodeIndex = 0.obs;
  final RxBool isExpanded = false.obs;
  final RxBool isFavorite = false.obs;
  final RxBool episodeOrderReversed = false.obs;
  final RxString sourceName = ''.obs;
  bool _supportsFavorite = true;
  bool _supportsHistory = true;
  Future<bool> Function()? _externalFavoriteToggler;
  bool _externalFavoriteInitial = false;
  bool get supportsFavorite => _supportsFavorite;
  bool get supportsHistory => _supportsHistory;
  bool get usesExternalFavorite => _externalFavoriteToggler != null;

  // 路由传入的原始 vodId（完整 URL）
  String? originalVodId;

  // 新增：当前源的完整 API URL
  String? currentApiUrl;

  // 本详情页实际生效的站点配置（独立站点页为 args['site']，常规页为全局 currentSite）
  //
  // 由 DetailController 在 onInit / _initMergeListMode 中注入。
  // 收藏写入时必须用它而不是全局 currentSite，否则独立站点页的收藏记录
  // api_url / site_key 全错，恢复时会跳到错误的源。
  // null 时（推送模式等）回退全局 currentSite，保持旧行为。
  Map<String, dynamic>? siteConfig;

  // setter 方法
  void setOriginalVodId(String id) {
    originalVodId = id;
  }

  void setCurrentApiUrl(String url) {
    currentApiUrl = url;
  }

  void setSiteConfig(Map<String, dynamic>? site) {
    siteConfig = site;
  }

  void setPlaybackCapabilities({
    bool supportsFavorite = true,
    bool supportsHistory = true,
    Future<bool> Function()? favoriteToggler,
    bool externalFavoriteInitial = false,
  }) {
    _externalFavoriteToggler = favoriteToggler;
    _externalFavoriteInitial = externalFavoriteInitial;
    _supportsFavorite = supportsFavorite || favoriteToggler != null;
    _supportsHistory = supportsHistory;
    if (favoriteToggler != null) {
      isFavorite.value = externalFavoriteInitial;
    } else if (!_supportsFavorite) {
      isFavorite.value = false;
    }
  }

  void setVideoDetail(VideoDetail detail) {
    videoDetail.value = detail;
    displaySourceIndex.value = 0;
    currentSourceIndex.value = 0;
    currentEpisodeIndex.value = 0;

    _loadFavoriteStatus(); // 使用 originalVodId 检查收藏
  }

  void setSourceName(String name) {
    sourceName.value = name;
  }

  void _loadFavoriteStatus() {
    if (_externalFavoriteToggler != null) {
      isFavorite.value = _externalFavoriteInitial;
      return;
    }
    if (!_supportsFavorite) {
      isFavorite.value = false;
      return;
    }
    final vodId = originalVodId;
    if (vodId == null || vodId.isEmpty) {
      isFavorite.value = false;
      return;
    }
    try {
      final favorites = GStorage.getFavorites();
      final api =
          currentApiUrl ??
          Get.find<SourceManager>().currentSite.value?['api']?.toString() ??
          '';
      isFavorite.value = favorites.any(
        (item) =>
            item['vod_id'] == vodId &&
            (item['api_url']?.toString() ?? '') == api,
      );
    } catch (e) {
      isFavorite.value = false;
    }
  }

  // ===== 收藏时存储 api_url =====
  Future<void> toggleFavorite() async {
    final detail = videoDetail.value;

    if (detail == null) return;
    final externalToggler = _externalFavoriteToggler;
    if (externalToggler != null) {
      final next = await externalToggler();
      _externalFavoriteInitial = next;
      isFavorite.value = next;
      SmartDialog.showToast(next ? '已收藏' : '已取消收藏');
      return;
    }
    if (!_supportsFavorite) {
      SmartDialog.showToast('小程序暂不支持收藏');
      return;
    }

    // 推送模式（本地文件 / WebDAV / Emby / Jellyfin / FTP / SMB / AList / 飞牛 等）没有 originalVodId，
    // 无法构造收藏记录，直接提示用户
    if (originalVodId == null || originalVodId!.isEmpty) {
      SmartDialog.showToast('推送模式暂不支持收藏');
      return;
    }

    // 优先用本详情页实际生效的站点（独立站点页），null 时回退全局（保持旧行为）
    final site = siteConfig ?? Get.find<SourceManager>().currentSite.value;
    final sourceName = site?['name']?.toString() ?? (detail.typeName ?? '');
    final apiUrl = currentApiUrl ?? site?['api']?.toString() ?? '';
    final siteKey = site?['key']?.toString() ?? '';
    final detailType = SourceManager.getDetailTypeFromSite(site);

    if (isFavorite.value) {
      GStorage.removeFavorite(originalVodId!, apiUrl);
      isFavorite.value = false;
    } else {
      final typeLabel = SourceManager.sourceTypeLabel(site);
      final typeName = typeLabel.isEmpty
          ? sourceName
          : '$sourceName ($typeLabel)';

      final item = {
        'vod_id': originalVodId!,
        'vod_name': detail.vodName,
        'vod_pic': detail.vodPic,
        'vod_remarks': detail.vodRemarks ?? '',
        'vod_tag': detail.vodTag ?? '',
        'type_name': typeName,
        'api_url': apiUrl,
        'site_key': siteKey,
        'config_key': Get.find<SourceManager>().currentConfigKey.value,
        'detail_type': detailType,
      };
      GStorage.addFavorite(item);
      isFavorite.value = true;
    }
  }

  // ===== 以下方法保持不变 =====
  PlaySource? getSource(int index) {
    final detail = videoDetail.value;
    if (detail == null || detail.playSources.isEmpty) return null;
    if (index >= detail.playSources.length) return null;
    return detail.playSources[index];
  }

  PlaySource? getCurrentPlaySource() {
    return getSource(currentSourceIndex.value);
  }

  PlaySource? getDisplaySource() {
    return getSource(displaySourceIndex.value);
  }

  void switchDisplaySource(int index) {
    if (displaySourceIndex.value != index) {
      displaySourceIndex.value = index;
    }
  }

  void switchPlaySource(int index) {
    if (currentSourceIndex.value != index) {
      currentSourceIndex.value = index;
    }
  }

  void switchEpisode(int index) {
    if (currentEpisodeIndex.value != index) {
      currentEpisodeIndex.value = index;
    }
  }

  void toggleExpand() {
    isExpanded.value = !isExpanded.value;
  }

  void toggleEpisodeOrder() {
    episodeOrderReversed.value = !episodeOrderReversed.value;
  }

  List<Episode> get displayEpisodes {
    final source = getDisplaySource();
    return source?.episodes ?? [];
  }

  /// 仅供剧集区域渲染使用；播放索引始终使用原始 [displayEpisodes] 下标。
  List<int> get orderedDisplayEpisodeIndices {
    final length = displayEpisodes.length;
    return List<int>.generate(
      length,
      (index) => episodeOrderReversed.value ? length - 1 - index : index,
      growable: false,
    );
  }

  List<Episode> get playEpisodes {
    final source = getCurrentPlaySource();
    return source?.episodes ?? [];
  }

  Episode? get currentPlayEpisode {
    final episodes = playEpisodes;
    if (episodes.isEmpty) return null;
    if (currentEpisodeIndex.value >= episodes.length) return null;
    return episodes[currentEpisodeIndex.value];
  }

  List<Episode> get currentEpisodes {
    return playEpisodes;
  }

  Episode? get currentEpisode {
    return currentPlayEpisode;
  }

  List<String> get sourceNames {
    final detail = videoDetail.value;
    if (detail == null) return [];
    return detail.playSources.map((s) => s.name).toList();
  }

  @override
  void onClose() {
    videoDetail.value = null;
    siteConfig = null;
    _supportsFavorite = true;
    _supportsHistory = true;
    super.onClose();
  }
}
