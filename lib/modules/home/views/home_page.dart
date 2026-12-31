import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/common/widgets/button/icon_button.dart';
import 'package:yuanying/common/widgets/flutter/refresh_indicator.dart'
    as custom;
import 'package:yuanying/common/widgets/video_card/video_card_v.dart';
import 'package:yuanying/common/widgets/video_card/video_card_h.dart';
import 'package:yuanying/common/skeleton/video_card_v.dart';
import 'package:yuanying/t4/models/video_item.dart';
import 'package:yuanying/modules/home/controllers/home_controller.dart';
import 'package:yuanying/modules/home/controllers/category_controller.dart';
import 'package:yuanying/modules/home/views/category_page.dart';
import 'package:yuanying/modules/home/views/recommend_page.dart';
import 'package:yuanying/t4/services/source_manager.dart';
import 'package:yuanying/utils/grid.dart';
import 'package:yuanying/modules/action/widgets/action_renderer.dart';
import 'package:yuanying/common/widgets/marquee.dart';
import 'package:yuanying/modules/push/views/push_dialog.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/services/search_filter_service.dart';
import 'package:yuanying/utils/storage.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/modules/setting/views/site_config_page.dart';
import 'package:yuanying/common/widgets/custom_height_widget.dart';
import 'package:yuanying/models/common/bar_hide_type.dart';
import 'package:yuanying/modules/common/base/common_page.dart';
import 'package:yuanying/common/widgets/scroll_physics.dart';
import 'package:yuanying/modules/webview/views/webview_page.dart';
import 'package:yuanying/modules/music/controllers/music_player_controller.dart';
import 'package:yuanying/utils/storage_manager.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/modules/tmdb/views/tmdb_detail_page.dart';
import 'package:yuanying/services/tmdb_match_cache_service.dart';
import 'package:yuanying/t4/models/video_detail.dart';
import 'package:yuanying/modules/setting/models/setting_pref.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends CommonPageState<HomePage>
    with AutomaticKeepAliveClientMixin {
  late final HomeController controller;
  late final SourceManager sourceManager;
  late final ActionRenderer actionRenderer;

  /// 防止"一次点击触发多次 _navigateToDetail"导致弹窗重复。
  /// 只在 Action 卡片分支生效，不影响普通视频卡片。
  bool _actionNavigating = false;

  @override
  bool get wantKeepAlive => true;

  @override
  bool get needsCorrection => controller.hideTopBar.value; // 覆写校正开关

  bool _shouldUseTmdb(String siteKey) {
    // 1. 检查 TMDB 总开关
    final tmdbEnabled =
        StorageManager.getSetting<bool>(SettingBoxKey.tmdbEnabled) ?? false;
    if (!tmdbEnabled) return false;

    // 2. 检查当前站点是否在启用列表中
    final rawMap = StorageManager.getSetting<Map<dynamic, dynamic>>(
      SettingBoxKey.tmdbSiteEnabledMap,
    );
    if (rawMap == null) return false;
    return rawMap[siteKey] as bool? ?? false;
  }

  @override
  void initState() {
    super.initState();
    controller = Get.put(HomeController());
    sourceManager = Get.find<SourceManager>();
    actionRenderer = Get.find<ActionRenderer>();
  }

  // 跳转详情
  void _navigateToDetail(VideoItem item) {
    final site = sourceManager.currentSite.value;
    final siteKey = site?['key']?.toString() ?? '';
    final siteName = site?['name']?.toString() ?? '';
    final pwd = site?['ext'] is Map
        ? (site!['ext'] as Map)['pwd']?.toString() ?? 'tinydust'
        : 'tinydust';

    // ---- 小说判断（优先） ----
    if (siteKey.contains('[书]') ||
        siteName.contains('[书]') ||
        siteName.contains('小说')) {
      Get.toNamed(
        '/novelDetail',
        arguments: {
          'vodId': item.vodId,
          'pwd': pwd,
          'site': site,
        },
      );
      return;
    }

    // ---- 判断是否为漫画 ----
    if (siteKey.contains('[画]') || siteName.contains('[画]')) {
      Get.toNamed(
        AppPages.mangaDetail,
        arguments: {
          'vodId': item.vodId,
          'pwd': pwd,
          'site': site,
        },
      );
      return;
    }

    if (siteKey.contains('[听]') ||
        siteName.contains('[听]') ||
        siteName.contains('音乐') ||
        siteName.contains('有声') ||
        siteName.contains('听书')) {
      Get.toNamed(
        AppPages.musicDetail,
        arguments: {
          'vodId': item.vodId,
          'pwd': pwd,
          'site': site,
        },
      );
      return;
    }

    // if (siteKey.contains('[听]') || siteName.contains('[听]')) {
    //   _jumpToMusicPlayer(item, site, pwd);
    //   return;
    // }

    // 猫影视 nodejs_baseset 配置中心
    if (sourceManager.currentConfigType.value == 'catvod' &&
        siteKey == 'nodejs_baseset' &&
        item.vodId == 'config-center') {
      Get.to(
        () => WebviewPage(
          url: 'http://127.0.0.1:9988/website',
          title: '配置中心',
          inApp: true,
        ),
      );
      return;
    }

    // Action 卡片
    if (item.isAction) {
      // 避免卡片多层手势导致一次点击触发多次回调
      if (_actionNavigating) {
        debugPrint('[HomePage] Action 正在处理中，忽略重复点击: ${item.vodId}');
        return;
      }
      _actionNavigating = true;

      // 确保在异步链路结束后复位（用 Future.microtask 是因为后续调用
      // 都是 fire-and-forget，无法 await，只能在下一个微任务/下一帧释放）
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) _actionNavigating = false;
      });

      final module = sourceManager.currentSite.value?['key'] ?? '';
      final extend = sourceManager.currentSite.value?['ext'];
      final apiUrl = sourceManager.currentSite.value?['api'];

      // 1. vod_id 是 JSON（含 actionId），直接弹窗
      final config = item.actionConfig;
      if (config != null) {
        actionRenderer.showAction(
          config.toJson(),
          module: module,
          extend: extend,
          apiUrl: apiUrl,
        );
        return;
      }

      // 2. vod_id 是纯字符串（如 '夸克扫码' / 'set-cookie'），
      //    需要先请求服务端 ac=action&action=xxx 拿到真正的配置
      final raw = item.vodId.trim();
      if (raw.isNotEmpty && !raw.startsWith('{') && !raw.startsWith('[')) {
        actionRenderer.showStringAction(
          raw,
          module: module,
          extend: extend,
          apiUrl: apiUrl,
        );
        return;
      }

      // 3. 兜底
      SmartDialog.showToast('Action 配置解析失败');
      return;
    }

    // 文件夹
    if (item.vodTag == 'folder') {
      final category = Category(
        typeId: item.vodId,
        typeName: item.vodName,
      );
      controller.switchCategory(category);
      return;
    }

    // 豆瓣/TMDB 源
    if (siteName.contains('豆瓣[官]') || siteName.contains('TMDB[官]')) {
      final filterService = Get.find<SearchFilterService>();
      List<String> sourceKeys;
      final bool onlyDefault = filterService.onlyDefaultSource.value;
      if (onlyDefault) {
        final currentKey =
            sourceManager.currentSite.value?['key']?.toString() ?? '';
        sourceKeys = currentKey.isNotEmpty ? [currentKey] : [];
      } else {
        sourceKeys = filterService.enabledSourceKeyList;
      }
      if (sourceKeys.isEmpty) {
        final currentKey =
            sourceManager.currentSite.value?['key']?.toString() ?? '';
        if (currentKey.isNotEmpty) sourceKeys = [currentKey];
      }
      if (sourceKeys.isEmpty) {
        SmartDialog.showToast('没有可用的搜索源');
        return;
      }
      Get.toNamed(
        AppPages.searchResult,
        arguments: {
          'keyword': item.vodName,
          'sources': sourceKeys,
          'onlyDefault': onlyDefault,
        },
      );
      return;
    }

    // 合并列表模式（仅对"正常卡片"生效）
    if (site != null &&
        siteKey.isNotEmpty &&
        controller.isMergeListMode(siteKey)) {
      _mergeListPlay(item, site, pwd);
      return;
    }

    // TMDB 集成拦截 - 首页进入（fromHome: true）
    if (_shouldUseTmdb(siteKey)) {
      // ↓ 查缓存
      final cacheService = Get.find<TmdbMatchCacheService>();
      final cached = cacheService.get(siteKey, item.vodId);

      Get.to(
        () => TmdbDetailPage(
          videoItem: item,
          site: site!,
          fromHome: true,
          tmdbId: cached?.tmdbId, // 命中缓存则直接带 ID
          mediaType: cached?.mediaType, // 命中缓存则直接带类型
        ),
        routeName: AppPages.tmdbDetail,
      );
      return;
    }

    // 普通视频
    Get.toNamed(
      AppPages.detail,
      arguments: {
        'vodId': item.vodId,
        'pwd': pwd,
      },
    );
  }

  // 直接跳转音乐播放页（跳过详情页）
  // void _jumpToMusicPlayer(VideoItem item, Map<String, dynamic>? site, String pwd) async {
  //   // 显示加载提示
  //   SmartDialog.showLoading(msg: '加载中...');
  //   try {
  //     final sourceManager = Get.find<SourceManager>();
  //     final api = site != null
  //         ? sourceManager.createIndependentService(site!)
  //         : sourceManager.currentApiService;

  //     // 1. 获取详情
  //     final detail = await api.getDetail(vodId: item.vodId, pwd: pwd);
  //     if (detail == null || detail.playSources.isEmpty) {
  //       SmartDialog.dismiss();
  //       SmartDialog.showToast('未获取到歌曲列表');
  //       return;
  //     }

  //     final episodes = detail.playSources.first.episodes;
  //     final sourceName = detail.playSources.first.name;

  //     // 2. 设置播放器数据
  //     final controller = Get.find<MusicPlayerController>();
  //     controller.setPlaylist(episodes, initialIndex: 0, vodId: item.vodId);
  //     controller.updateSongInfo(
  //       cover: detail.vodPic,
  //       author: detail.vodActor ?? '',
  //       album: detail.vodName,
  //     );

  //     // 数据准备好后立即关闭 loading，不再等待播放地址加载
  //     SmartDialog.dismiss();

  //     // 3. 跳转到播放页（此时列表和封面已就绪）
  //     Get.toNamed(AppPages.musicPlayer);

  //     // 4. 异步获取播放地址并播放（不阻塞UI，避免loading延迟）
  //     final firstEpisode = episodes.first;
  //     final playUrl = await api.getPlayUrl(
  //       playParams: firstEpisode.url,
  //       flag: sourceName,
  //       pwd: pwd,
  //     );
  //     if (playUrl != null) {
  //       await controller.playWithUrl(playUrl, index: 0);
  //     } else {
  //       SmartDialog.showToast('获取播放地址失败');
  //     }
  //   } catch (e) {
  //     SmartDialog.dismiss();
  //     SmartDialog.showToast('加载失败：$e');
  //   }
  // }

  /// 合并列表播放：把当前分类的已加载列表拼成播放列表并跳转
  ///
  /// 注意：Episode.url 直接使用 vodId，播放时由 DetailController
  /// 走"先 getDetail 拿 play 参数 → 再 getPlayUrl 换真实地址"的懒加载流程。
  void _mergeListPlay(
    VideoItem clickedItem,
    Map<String, dynamic> site,
    String pwd,
  ) {
    // ---- 1. 定位当前分类 ----
    final cat = controller.currentCategory.value;
    if (cat == null) {
      SmartDialog.showToast('无法定位当前分类');
      return;
    }

    // ---- 2. 取当前分类的已加载列表 ----
    List<VideoItem> list;
    if (cat.typeId == 'recommend') {
      list = controller.recommendList;
    } else {
      // 尝试直接查（主分类模式，且当前显示的确实是主分类）
      CategoryController? ctrl = controller.getCategoryController(cat.typeId);

      // 查不到 → 说明当前是"子文件夹模式"
      // 子文件夹不是独立分类，它的列表存在"主分类控制器"的 videoList 里，
      // 且主分类控制器的 videoList 永远是"当前显示的（最深）子目录列表"，
      // 因为 switchToSubCategory 每次都会 clear + 重新加载。
      if (ctrl == null) {
        final mainCat = controller.selectedMainCategory.value;
        if (mainCat != null) {
          ctrl = controller.getCategoryController(mainCat.typeId);
        }
      }

      if (ctrl == null) {
        SmartDialog.showToast('分类未加载');
        return;
      }

      list = ctrl.videoList.toList();
    }

    // ---- 3. 过滤掉文件夹和 Action ----
    final playable = list
        .where((it) => it.vodTag != 'folder' && !it.isAction)
        .toList();

    if (playable.isEmpty) {
      SmartDialog.showToast('当前列表无可播放内容');
      return;
    }

    // ---- 4. 构造 VideoDetail（episode.url = vodId）----
    final episodes = playable
        .map((it) => Episode(name: it.vodName, url: it.vodId))
        .toList();

    final detail = VideoDetail(
      vodId: clickedItem.vodId,
      vodName: clickedItem.vodName,
      vodPic: clickedItem.vodPic,
      vodContent: '合并播放（共 ${episodes.length} 项）',
      vodRemarks: clickedItem.vodRemarks,
      typeName: cat.typeName,
      playSources: [
        PlaySource(name: cat.typeName, episodes: episodes),
      ],
    );

    // ---- 5. 跳转播放页 ----
    Get.toNamed(
      AppPages.detail,
      arguments: {
        'vodId': clickedItem.vodId,
        'pwd': pwd,
        'site': site,
        'mergeDetail': detail,
        'mergeStartVodId': clickedItem.vodId, // vod_id，用于定位起始集
      },
    );
  }

  void _showPushDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: bottomInset),
          child: const PushDialog(),
        );
      },
    );
  }

  Widget _buildEmptyConfig(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Column(
      children: [
        _buildNormalTopBar(theme),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.api_outlined,
                        size: 24,
                        color: colorScheme.outline.withValues(alpha: 0.6),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        '暂无接口配置',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.normal,
                          color: colorScheme.onSurface,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Get.toNamed(AppPages.setting),
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          Style.mdRadius.topLeft.x,
                        ),
                      ),
                    ),
                    child: const Text(
                      '去添加接口',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConfigError(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final isCatvod = sourceManager.currentConfigType.value == 'catvod';
    final isManualEmpty = sourceManager.isManualConfigEmpty.value;
    final isAvailableSourceEmpty = sourceManager.isAvailableSourceEmpty.value;
    // 业务异常时优先展示具体原因（如"未安装 Node.js 运行时"）
    final specificError = sourceManager.configLoadErrorMessage.value;

    // 四种场景文案：
    //   1. 手动源为空（最优先）
    //   2. 过滤后没有可用爬虫源
    //   3. 猫影视配置失败
    //   4. 其他（remote / local / file）配置失败
    final String title;
    final String subtitle;
    final IconData icon;
    final Color iconColor;

    if (isManualEmpty) {
      title = '手动源为空';
      subtitle = specificError.isNotEmpty
          ? specificError
          : '请前往「手动源管理」上传 py / dr2 / dr3 等源文件';
      icon = Icons.folder_off_outlined;
      iconColor = colorScheme.primary;
    } else if (isAvailableSourceEmpty) {
      title = '可用爬虫源为空';
      subtitle = specificError.isNotEmpty ? specificError : '当前配置过滤后没有可用爬虫源';
      icon = Icons.playlist_remove;
      iconColor = colorScheme.primary;
    } else if (isCatvod) {
      title = '猫影视配置获取失败';
      subtitle = specificError.isNotEmpty ? specificError : '如果点击重试无效则需要重启 App';
      icon = Icons.error_outline;
      iconColor = colorScheme.error;
    } else {
      title = '配置加载失败';
      subtitle = specificError.isNotEmpty ? specificError : '请检查网络连接或配置内容是否正确';
      icon = Icons.error_outline;
      iconColor = colorScheme.error;
    }

    return Column(
      children: [
        _buildNormalTopBar(theme),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 48, color: iconColor),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.outline,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  // 手动源为空：主按钮"前往手动源管理"，次按钮"重试"
                  // 其他场景：仅"重试"
                  if (isManualEmpty)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: () {
                            sourceManager.configLoadError.value = false;
                            sourceManager.isAvailableSourceEmpty.value = false;
                            sourceManager.loadConfig();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colorScheme.primary,
                          ),
                          child: const Text('重试'),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: () => Get.toNamed(AppPages.manualSource),
                          icon: const Icon(Icons.folder_special, size: 18),
                          label: const Text('前往手动源管理'),
                          style: FilledButton.styleFrom(
                            backgroundColor: colorScheme.primary,
                            foregroundColor: colorScheme.onPrimary,
                          ),
                        ),
                      ],
                    )
                  else
                    FilledButton(
                      onPressed: () {
                        sourceManager.configLoadError.value = false;
                        sourceManager.isAvailableSourceEmpty.value = false;
                        sourceManager.loadConfig();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                      ),
                      child: const Text('重试'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBarContent(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(
        left: Style.safeSpace,
        right: 0,
      ),
      child: Row(
        children: [
          Expanded(child: _buildSourceInfo(theme)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '搜索',
                icon: const Icon(Icons.search, size: 22),
                onPressed: () => Get.toNamed(AppPages.search),
                splashRadius: 22,
              ),
              IconButton(
                tooltip: '推送',
                icon: const Icon(Icons.send, size: 20),
                onPressed: _showPushDialog,
                splashRadius: 20,
              ),
              IconButton(
                tooltip: '播放历史',
                icon: const Icon(Icons.history, size: 22),
                onPressed: () => Get.toNamed(AppPages.history),
                splashRadius: 22,
              ),
              IconButton(
                tooltip: '收藏',
                icon: const Icon(Icons.favorite_border, size: 22),
                onPressed: () => Get.toNamed(AppPages.favorite),
                splashRadius: 22,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSourceInfo(ThemeData theme) {
    return Obx(() {
      final site = sourceManager.currentSite.value;
      final name = site?['name']?.toString() ?? '';
      final logo = site?['logo']?.toString() ?? sourceManager.configLogo.value;

      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: _showSwitchInterfaceDialog,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6.0),
              child: Container(
                width: 28,
                height: 28,
                color: theme.colorScheme.primaryContainer,
                child: logo.isNotEmpty
                    ? Image.network(
                        logo,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.api,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                      )
                    : Icon(
                        Icons.api,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _showSourceSwitchDialog,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              width: 100,
              child: MarqueeText(
                key: ValueKey(name),
                name,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurface,
                ),
                velocity: 25,
                spacing: 30,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Icon(
            Icons.arrow_drop_down,
            size: 18,
            color: theme.colorScheme.outline,
          ),
        ],
      );
    });
  }

  void _showSourceSwitchDialog() {
    final sites = sourceManager.sites;
    if (sites.isEmpty) return;

    final allTags = <String>[];
    for (final site in sites) {
      final name = site['name']?.toString() ?? '';
      final regExp = RegExp(r'\[([^\]]+)\]');
      final matches = regExp.allMatches(name);
      for (final match in matches) {
        final tag = match.group(1)?.trim() ?? '';
        if (tag.isNotEmpty && !allTags.contains(tag)) {
          allTags.add(tag);
        }
      }
    }
    final tagList = allTags;

    final double screenWidth = MediaQuery.of(context).size.width;
    final double dialogWidth = screenWidth > 600 ? 400.0 : screenWidth * 0.85;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '切换接口源',
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: dialogWidth,
              constraints: BoxConstraints(
                maxHeight: 500.0,
                minHeight: 300.0,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: _SourceSwitchDialogContent(
                sites: sites,
                tagList: tagList,
                currentSiteKey:
                    sourceManager.currentSite.value?['key']?.toString() ?? '',
                onSelectSite: (site) {
                  sourceManager.switchSite(site);
                  Navigator.of(context).pop();
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showSwitchInterfaceDialog() {
    final customSites = GStorage.getCustomSites();
    if (customSites.isEmpty) {
      SmartDialog.showToast('暂无接口配置，请先添加');
      return;
    }

    String currentKey =
        GStorage.getSetting<String>('selected_config_key') ?? '';
    if (currentKey.isEmpty ||
        !customSites.any((site) => site['key']?.toString() == currentKey)) {
      final firstKey = customSites.first['key']?.toString();
      if (firstKey != null && firstKey.isNotEmpty) {
        currentKey = firstKey;
        GStorage.setSetting('selected_config_key', currentKey);
      }
    }

    String currentLogo = '';
    for (final site in customSites) {
      if (site['key']?.toString() == currentKey) {
        currentLogo = site['logo']?.toString() ?? '';
        break;
      }
    }

    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final dialogWidth = screenWidth > 600 ? 400.0 : screenWidth * 0.85;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: Container(
            width: dialogWidth,
            constraints: const BoxConstraints(maxHeight: 500),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
                  child: Row(
                    children: [
                      if (currentLogo.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.network(
                            currentLogo,
                            width: 28,
                            height: 28,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.api,
                              color: Colors.green[700],
                              size: 28,
                            ),
                          ),
                        )
                      else
                        Icon(Icons.api, color: Colors.green[700], size: 28),
                      const SizedBox(width: 12),
                      Text(
                        '切换接口',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.black,
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () {
                          Navigator.pop(dialogContext);
                          Get.to(const SiteConfigPage());
                        },
                        child: Icon(
                          Icons.settings,
                          color: Colors.grey[600],
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    physics: const BouncingScrollPhysics(),
                    children: customSites.map((site) {
                      final key = site['key']?.toString() ?? '';
                      final isSelected = key == currentKey;
                      final name = site['name']?.toString() ?? '未命名';
                      final source = site['_source']?.toString() ?? 'remote';

                      return GestureDetector(
                        onTap: () {
                          GStorage.setSetting('selected_config_key', key);

                          if (source == 'manual' || key == 'manual_source') {
                            GStorage.setSetting('selected_config_key', key);
                            sourceManager.switchToManualConfig();
                            Navigator.pop(dialogContext);
                            return;
                          }

                          if (source == 'local') {
                            final configKey = site['_configKey']?.toString();
                            if (configKey != null && configKey.isNotEmpty) {
                              final package = GStorage.getConfigPackage(
                                configKey,
                              );
                              if (package != null) {
                                final sites =
                                    (package['sites'] as List?)
                                        ?.map(
                                          (e) => Map<String, dynamic>.from(e),
                                        )
                                        .toList() ??
                                    [];
                                final parses =
                                    (package['parses'] as List?)
                                        ?.map(
                                          (e) => Map<String, dynamic>.from(e),
                                        )
                                        .toList() ??
                                    [];
                                sourceManager.applyLocalConfigPackage(
                                  sites: sites,
                                  parses: parses,
                                  siteKey: key,
                                  packageKey: configKey,
                                );
                              }
                            }
                          } else if (source == 'local_file') {
                            final filePath = site['api']?.toString();
                            if (filePath != null && filePath.isNotEmpty) {
                              sourceManager.loadFileConfig(
                                filePath,
                                siteKey: key,
                              );
                            }
                          } else {
                            sourceManager.switchConfig(key);
                          }

                          Navigator.pop(dialogContext);
                        },
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFE8F5E9)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              if (isSelected)
                                Icon(
                                  Icons.radio_button_checked,
                                  color: Colors.green[700],
                                  size: 20,
                                )
                              else
                                Icon(
                                  Icons.radio_button_unchecked,
                                  color: Colors.grey[400],
                                  size: 20,
                                ),
                              const SizedBox(width: 12),
                              Text(
                                name,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: isSelected
                                      ? FontWeight.w500
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? const Color(0xFF2E7D32)
                                      : Colors.grey[800],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  double _getTextWidth(BuildContext context, String text, TextStyle style) {
    final textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return textPainter.width.clamp(
      0.0,
      MediaQuery.of(context).size.width * 0.25,
    );
  }

  /// 获取顶栏背景色：开启壁纸时全透明，否则实色
  Color _getTopBarColor(ThemeData theme) {
    return SettingPref.bgActive
        ? Colors.transparent
        : theme.colorScheme.surface;
  }

  /// 开启壁纸时，全透明底（仅保留一条 0.5px 的极细分割线，用于区分滚动内容）
  Widget _maybeBlur(Widget child) {
    if (!SettingPref.bgActive) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(
              context,
            ).colorScheme.outline.withValues(alpha: 0.08),
            width: 0.5,
          ),
        ),
      ),
      child: child,
    );
  }

  Widget _buildNormalContent(ThemeData theme) {
    final mainController = Get.find<MainController>();
    // navigationBarStyle 本身来自 StorageManager，通过版本号建立响应式依赖。
    final _ = mainController.navStyleVersion.value;
    final bottomContentPadding = MainBottomBarInsets.contentPadding(context);

    // -------- 顶部栏 --------
    final Widget topBarContent = _buildTopBarContent(theme);
    Widget topBar;
    if (controller.hideTopBar.value) {
      if (mainController.isInstantMode) {
        topBar = Obx(() {
          final bool show = mainController.showTopBar.value;
          return AnimatedOpacity(
            opacity: show ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 300),
            child: _maybeBlur(
              AnimatedContainer(
                curve: Curves.easeInOutCubicEmphasized,
                duration: const Duration(milliseconds: 500),
                height: show ? Style.topBarHeight : 0,
                color: _getTopBarColor(theme), // 使用动态颜色
                padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
                child: topBarContent,
              ),
            ),
          );
        });
      } else {
        topBar = Obx(() {
          final offset = mainController.barOffset.value.clamp(
            0.0,
            Style.topBarHeight,
          );
          return _maybeBlur(
            CustomHeightWidget(
              height: Style.topBarHeight - offset,
              offset: Offset(0, -offset),
              child: Container(
                height: Style.topBarHeight,
                color: _getTopBarColor(theme), // 使用动态颜色
                padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
                child: topBarContent,
              ),
            ),
          );
        });
      }
    } else {
      topBar = _maybeBlur(
        Container(
          height: Style.topBarHeight,
          color: _getTopBarColor(theme), // 使用动态颜色
          padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
          child: topBarContent,
        ),
      );
    }

    // -------- TabBar（分类栏） --------
    final categories = controller.categories;
    final siteKey = sourceManager.currentSite.value?['key'] ?? '';
    final showFilter = controller.getFilterVisibility(siteKey);

    Widget tabBar = Material(
      type: MaterialType.transparency,
      child: Container(
        // height: 46,
        color: _getTopBarColor(theme),
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(left: Style.safeSpace),
                child: TabBar(
                  controller: controller.tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  dividerHeight: 0,
                  padding: EdgeInsets.zero,
                  indicatorColor: theme.colorScheme.primary,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorWeight: 0.1,
                  labelColor: theme.colorScheme.primary,
                  unselectedLabelColor: theme.colorScheme.onSurface,
                  labelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.normal,
                  ),
                  overlayColor: WidgetStateProperty.all(Colors.transparent),
                  splashFactory: NoSplash.splashFactory,
                  tabs: categories
                      .map((item) => Tab(text: item.typeName))
                      .toList(),
                  onTap: (index) =>
                      controller.switchCategory(categories[index]),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.only(left: 6.0, right: Style.safeSpace),
              color: Colors.transparent,
              child: Row(
                children: [
                  // 合并播放按钮（仅 mergeList=1 的源显示）
                  Obx(() {
                    final site = sourceManager.currentSite.value;
                    if (site == null || !SourceManager.isMergeListSite(site)) {
                      return const SizedBox.shrink();
                    }
                    final curSiteKey = site['key']?.toString() ?? '';
                    final isOn = controller.mergeListMode[curSiteKey] ?? false;
                    return IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        isOn ? Icons.playlist_play : Icons.playlist_remove,
                        size: 24,
                      ),
                      onPressed: () =>
                          controller.toggleMergeListMode(curSiteKey),
                      tooltip: isOn ? '关闭合并播放' : '开启合并播放',
                      splashRadius: 20,
                    );
                  }),
                  const SizedBox(width: 4),
                  Obx(() {
                    final cid = controller.currentCategory.value?.typeId;
                    final hasFilter =
                        cid != null &&
                        controller.filters.containsKey(cid) &&
                        controller.filters[cid]!.isNotEmpty;
                    if (!hasFilter) return const SizedBox.shrink();
                    return IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        showFilter ? Icons.filter_alt : Icons.filter_alt_off,
                        size: 20,
                      ),
                      onPressed: () => controller.toggleFilterBar(siteKey),
                      tooltip: showFilter ? '隐藏筛选' : '筛选',
                      splashRadius: 20,
                    );
                  }),
                  const SizedBox(width: 4),
                  Obx(() {
                    final mode = controller.cardLayoutMode.value;
                    return IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(mode.icon, size: 20),
                      onPressed: controller.toggleCardLayout,
                      tooltip: mode.label,
                      splashRadius: 20,
                    );
                  }),
                  const SizedBox(width: 4),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.expand_more, size: 20),
                    onPressed: () => _showAllCategoriesDialog(context),
                    tooltip: '全部分类',
                    splashRadius: 20,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // -------- TabBarView --------
    Widget tabView = TabBarView(
      controller: controller.tabController!,
      physics: clampingScrollPhysics,
      children: categories.map((category) {
        if (category.typeId == 'recommend') {
          return RecommendPage(
            data: controller.recommendList,
            onVideoTap: _navigateToDetail,
            bottomContentPadding: bottomContentPadding,
          );
        }
        final ctrl = controller.getOrCreateController(category.typeId);
        return CategoryPage(
          key: ValueKey('${siteKey}_${category.typeId}'),
          controller: ctrl!,
          onVideoTap: _navigateToDetail,
          bottomContentPadding: bottomContentPadding,
        );
      }).toList(),
    );

    // -------- 用 onBuild 包裹 TabBarView 以监听滚动 --------
    Widget wrappedTabView = onBuild(tabView);
    print('wrappedTabView 类型: ${wrappedTabView.runtimeType}');

    return Column(
      children: [
        topBar,
        tabBar,
        // const SizedBox(height: 8),
        Expanded(child: wrappedTabView),
      ],
    );
  }

  void _showAllCategoriesDialog(BuildContext context) {
    final categories = controller.categories;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outline.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Text(
                      '全部分类',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Icon(
                        Icons.close,
                        size: 20,
                        color: colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 2.5,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final c = categories[index];
                    final isSelected =
                        controller.currentCategory.value?.typeId == c.typeId;
                    return GestureDetector(
                      onTap: () {
                        controller.switchCategory(c);
                        Navigator.pop(context);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          c.typeName,
                          style: TextStyle(
                            fontSize: 13,
                            color: isSelected
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNormalTopBar(ThemeData theme) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
      color: _getTopBarColor(theme), // 使用动态颜色
      child: _buildTopBarContent(theme),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Obx(() {
        if (sourceManager.isConfigLoading.value) {
          return Column(
            children: [
              _buildNormalTopBar(theme),
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        if (sourceManager.configLoadError.value) {
          return _buildConfigError(theme);
        }

        if (controller.isHomeLoading.value) {
          return Column(
            children: [
              _buildNormalTopBar(theme),
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        if (controller.isSwitchingSource.value ||
            sourceManager.isSwitchingSite.value) {
          return Column(
            children: [
              _buildNormalTopBar(theme),
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        if (sourceManager.sites.isEmpty) {
          return _buildEmptyConfig(theme);
        }

        if (controller.isHomeError.value) {
          return Column(
            children: [
              _buildNormalTopBar(theme),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          controller.errorMsg.value.isNotEmpty
                              ? controller.errorMsg.value
                              : '暂无数据',
                          style: TextStyle(
                            fontSize: 14,
                            color: theme.colorScheme.outline,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () {
                            controller.refreshData();
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return _buildNormalContent(theme);
      }),
    );
  }

  @override
  void dispose() {
    super.dispose();
  }
}

// ===== 源切换弹窗内部组件 =====

class _SourceSwitchDialogContent extends StatefulWidget {
  final List<Map<String, dynamic>> sites;
  final List<String> tagList;
  final String currentSiteKey;
  final void Function(Map<String, dynamic>) onSelectSite;

  const _SourceSwitchDialogContent({
    required this.sites,
    required this.tagList,
    required this.currentSiteKey,
    required this.onSelectSite,
  });

  @override
  State<_SourceSwitchDialogContent> createState() =>
      _SourceSwitchDialogContentState();
}

class _SourceSwitchDialogContentState
    extends State<_SourceSwitchDialogContent> {
  String _searchQuery = '';
  String _selectedTag = '全部';
  bool _isGridView = true;
  late ScrollController _scrollController;

  String get _scrollOffsetKey =>
      'source_switch_scroll_${_isGridView ? 'grid' : 'list'}';
  String get _viewModeKey => 'source_switch_view_mode';
  String get _selectedTagKey => 'source_switch_selected_tag';

  @override
  void initState() {
    super.initState();
    _isGridView = GStorage.getSetting<bool>(_viewModeKey) ?? true;

    // 恢复上次选中的标签
    _selectedTag = GStorage.getSetting<String>(_selectedTagKey) ?? '全部';
    if (_selectedTag != '全部' && !widget.tagList.contains(_selectedTag)) {
      _selectedTag = '全部';
    }

    _scrollController = ScrollController();
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        final offset = _scrollController.position.pixels;
        GStorage.setSetting(_scrollOffsetKey, offset);
      }
    });
    final savedOffset = GStorage.getSetting<double>(_scrollOffsetKey) ?? 0.0;
    if (savedOffset > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(savedOffset);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _switchView() {
    setState(() {
      _isGridView = !_isGridView;
      GStorage.setSetting(_viewModeKey, _isGridView);
      final oldController = _scrollController;
      _scrollController = ScrollController();
      _scrollController.addListener(() {
        if (_scrollController.hasClients) {
          final offset = _scrollController.position.pixels;
          GStorage.setSetting(_scrollOffsetKey, offset);
        }
      });
      oldController.dispose();
      final savedOffset = GStorage.getSetting<double>(_scrollOffsetKey) ?? 0.0;
      if (savedOffset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(savedOffset);
          }
        });
      }
    });
  }

  void _selectTag(String tag) {
    setState(() {
      _selectedTag = tag;
    });
    GStorage.setSetting(_selectedTagKey, tag);
  }

  List<Map<String, dynamic>> get _filteredSites {
    var list = widget.sites;
    if (_selectedTag != '全部') {
      list = list.where((site) {
        final name = site['name']?.toString() ?? '';
        return name.contains('[$_selectedTag]');
      }).toList();
    }
    if (_searchQuery.isNotEmpty) {
      list = list.where((site) {
        final name = site['name']?.toString() ?? '';
        return name.toLowerCase().contains(_searchQuery.toLowerCase());
      }).toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        // ---------- 搜索框 ----------
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                flex: 85,
                child: TextField(
                  onChanged: (value) {
                    setState(() {
                      _searchQuery = value;
                    });
                  },
                  decoration: InputDecoration(
                    hintText: '搜索源...',
                    hintStyle: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurface.withOpacity(0.5),
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      color: colorScheme.onSurface.withOpacity(0.6),
                      size: 20,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  style: textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: _switchView,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isGridView ? Icons.list : Icons.grid_view,
                    size: 24,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),

        // ---------- 筛选标签 ----------
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Container(
            width: double.infinity, // 强制容器宽度填满父级
            alignment: Alignment.centerLeft, // 让内部子组件左对齐
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.start, // 显式左对齐
                children: [
                  _buildTagChip(
                    label: '全部',
                    isSelected: _selectedTag == '全部',
                    onTap: () => _selectTag('全部'),
                  ),
                  const SizedBox(width: 8),
                  ...widget.tagList.map((tag) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _buildTagChip(
                        label: '[$tag]', // 加中括号显示
                        isSelected: _selectedTag == tag, // 选中判断仍用原始 tag
                        onTap: () => _selectTag(tag), // 选中值仍用原始 tag
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),

        // ---------- 列表区域 ----------
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            child: _isGridView
                ? CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 8,
                              childAspectRatio: 3.2,
                            ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final site = _filteredSites[index];
                            return _buildSiteTile(site);
                          },
                          childCount: _filteredSites.length,
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    controller: _scrollController,
                    itemCount: _filteredSites.length,
                    padding: EdgeInsets.zero,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final site = _filteredSites[index];
                      return _buildSiteTile(site);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildTagChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? colorScheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? colorScheme.primary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: textTheme.bodyMedium?.copyWith(
            color: isSelected ? colorScheme.primary : colorScheme.onSurface,
            fontWeight: isSelected ? FontWeight.w500 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildSiteTile(Map<String, dynamic> site) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final siteKey = site['key']?.toString() ?? '';
    final isCurrent = siteKey == widget.currentSiteKey;
    final name = site['name']?.toString() ?? '未命名';
    final searchable = site['searchable'] as int? ?? 0;

    final searchFilterService = Get.find<SearchFilterService>();
    final isSearchEnabled = searchFilterService.isSourceEnabled(siteKey);

    final isGrid = _isGridView;

    final verticalPadding = isGrid ? 10.0 : 8.0;

    Color? backgroundColor;
    if (isGrid) {
      backgroundColor = isCurrent
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHighest;
    } else {
      backgroundColor = isCurrent ? colorScheme.primaryContainer : null;
    }

    Border? border;
    if (isGrid && isCurrent) {
      border = Border.all(
        color: colorScheme.primary,
        width: 1.5,
      );
    } else {
      border = Border.all(color: Colors.transparent, width: 1.5);
    }

    final bool canSearch = searchable != 0;

    return InkWell(
      onTap: () => widget.onSelectSite(site),
      borderRadius: BorderRadius.circular(10),
      hoverColor: colorScheme.primaryContainer.withOpacity(0.3),
      splashColor: colorScheme.primaryContainer.withOpacity(0.2),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: verticalPadding,
        ),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(10),
          border: border,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: canSearch
                  ? () {
                      searchFilterService.toggleSourceEnabled(
                        siteKey,
                        !isSearchEnabled,
                      );
                      setState(() {});
                    }
                  : null,
              icon: Icon(
                canSearch
                    ? (isSearchEnabled ? Icons.search : Icons.search_off)
                    : Icons.search_off,
                size: 18,
                color: canSearch
                    ? (isSearchEnabled
                          ? colorScheme.primary
                          : colorScheme.outline.withOpacity(0.5))
                    : colorScheme.outline.withOpacity(0.3),
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              splashRadius: 16,
              tooltip: canSearch
                  ? (isSearchEnabled ? '禁用搜索' : '启用搜索')
                  : '不支持搜索',
            ),
          ],
        ),
      ),
    );
  }
}
