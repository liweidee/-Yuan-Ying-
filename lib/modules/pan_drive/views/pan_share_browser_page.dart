import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_visual_policy.dart';
import 'package:yuanying/services/pan_driver/pan_driver_client.dart';
import 'package:yuanying/services/pan_driver/pan_playback_session.dart';
import 'package:yuanying/services/pan_driver/pan_share_playback_catalog.dart';
import 'package:yuanying/services/pan_driver/pan_share_resolver.dart';
import 'package:yuanying/services/pan_driver/pan_share_video_catalog.dart';

class PanShareBrowserPage extends StatefulWidget {
  const PanShareBrowserPage({
    super.key,
    required this.resolver,
    required this.entry,
    this.catalog,
  });

  final PanShareResolver resolver;
  final PanShareEntry entry;
  final PanShareVideoCatalog? catalog;

  @override
  State<PanShareBrowserPage> createState() => _PanShareBrowserPageState();
}

class _PanShareBrowserPageState extends State<PanShareBrowserPage> {
  late final List<({String id, String name})> _breadcrumb;
  List<Map<String, dynamic>> _files = const [];
  bool _loading = false;
  bool _openingVideo = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _breadcrumb = [
      (
        id: widget.entry.share['rootId']?.toString() ?? '',
        name: '分享根目录',
      ),
    ];
    _files = widget.entry.files;
  }

  Future<void> _load(String parentId) async {
    if (parentId.isEmpty) {
      setState(() {
        _files = const [];
        _loading = false;
        _error = '分享目录缺少可用的目录标识';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final files = await widget.resolver.list(widget.entry, parentId);
      if (!mounted) return;
      setState(() {
        _files = files;
        _loading = false;
      });
    } on PanDriverException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '目录读取失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openDirectory(Map<String, dynamic> file) async {
    final id = _idOf(file);
    if (id.isEmpty) return;
    setState(() {
      _breadcrumb.add((
        id: id,
        name: file['name']?.toString() ?? '未命名文件夹',
      ));
    });
    await _load(id);
  }

  Future<void> _openVideo(Map<String, dynamic> file) async {
    if (_openingVideo) return;
    setState(() => _openingVideo = true);
    SmartDialog.showLoading(msg: '正在获取播放信息…');
    PanPlaybackSession? session;
    var transferred = false;
    try {
      session = await widget.resolver.preparePlayback(widget.entry, file);
      if (!mounted) return;
      SmartDialog.dismiss();
      Navigator.pop(
        context,
        PanSharePreparedPlayback(file: file, session: session),
      );
      transferred = true;
    } on PanDriverException catch (error) {
      SmartDialog.dismiss();
      if (mounted) SmartDialog.showToast(error.message);
    } catch (_) {
      SmartDialog.dismiss();
      if (mounted) {
        SmartDialog.showToast('获取播放链接失败，请稍后重试');
      }
    } finally {
      if (!transferred && session != null) {
        await session.release();
      }
      if (mounted) setState(() => _openingVideo = false);
    }
  }

  Future<void> _back() async {
    if (_breadcrumb.length <= 1) {
      Navigator.maybePop(context);
      return;
    }
    setState(() => _breadcrumb.removeLast());
    if (_breadcrumb.length == 1) {
      setState(() {
        _files = widget.entry.files;
        _loading = false;
        _error = '';
      });
      return;
    }
    await _load(_breadcrumb.last.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = NetCloudVisualPolicy.wallpaperActive
        ? Colors.transparent
        : colors.surface;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        leading: BackButton(onPressed: _back),
        title: const Text('选择播放内容'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _breadcrumbBar(context),
              if (widget.catalog != null)
                _fallbackBanner(context, widget.catalog!),
              _directorySummary(context),
              Expanded(child: _directoryBody(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _breadcrumbBar(BuildContext context) => SizedBox(
    height: 52,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      itemCount: _breadcrumb.length,
      separatorBuilder: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Icon(
          Icons.chevron_right_rounded,
          size: 17,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      itemBuilder: (context, index) {
        final current = index == _breadcrumb.length - 1;
        final colors = Theme.of(context).colorScheme;
        return Center(
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: current
                  ? colors.primaryContainer.withValues(alpha: .55)
                  : _surfaceColor(context),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: current
                    ? colors.primary.withValues(alpha: .24)
                    : colors.outlineVariant,
              ),
            ),
            child: Text(
              _breadcrumb[index].name,
              style: TextStyle(
                color: current ? colors.primary : colors.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _fallbackBanner(BuildContext context, PanShareVideoCatalog catalog) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final amber = dark ? const Color(0xffffca70) : const Color(0xffa3680c);
    final (title, description) = switch (catalog.fallback) {
      PanShareCatalogFallback.depthLimit => (
        '分享目录超过 4 层，已改为手动选择',
        '自动扫描不会进入第 5 层目录，可继续进入文件夹选择视频。',
      ),
      PanShareCatalogFallback.videoLimit => (
        '视频超过 500 个，已改为手动选择',
        '为避免详情页一次加载过多视频，可进入目录后选择播放。',
      ),
      PanShareCatalogFallback.rawEntryLimit => (
        '目录内容超过 2000 项，已改为手动选择',
        '分享结构较大，已停止自动扫描，可继续手动进入文件夹。',
      ),
      PanShareCatalogFallback.readFailed => (
        '部分目录读取失败，已改为手动选择',
        '${catalog.errorMessage.isEmpty ? '目录暂时无法读取' : catalog.errorMessage}，可继续查看其他目录或稍后重试。',
      ),
      PanShareCatalogFallback.noVideo => (
        '当前分享中未找到可播放视频',
        '可进入文件夹继续查看，其他类型文件已隐藏。',
      ),
      null => ('', ''),
    };
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: amber.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: amber.withValues(alpha: .28)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: _surfaceColor(context),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Icons.manage_search_rounded, color: amber, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  _metric('已扫描 ${catalog.scannedDirectories} 个目录'),
                  _metric('已发现 ${catalog.videos.length} 个视频'),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metric(String text) => Container(
    height: 30,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _surfaceColor(context).withValues(alpha: .78),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );

  List<Map<String, dynamic>> get _visibleFiles {
    final files = _files
        .where(
          (file) =>
              file['isDirectory'] == true ||
              isPanShareVideoFile(file['name']?.toString() ?? ''),
        )
        .toList();
    return files..sort((left, right) {
      final leftDirectory = left['isDirectory'] == true;
      final rightDirectory = right['isDirectory'] == true;
      if (leftDirectory != rightDirectory) return leftDirectory ? -1 : 1;
      final compared = comparePanShareNames(
        left['name']?.toString() ?? '',
        right['name']?.toString() ?? '',
      );
      return compared != 0
          ? compared
          : (left['name']?.toString() ?? '').compareTo(
              right['name']?.toString() ?? '',
            );
    });
  }

  Widget _directorySummary(BuildContext context) {
    final files = _visibleFiles;
    final folders = files.where((file) => file['isDirectory'] == true).length;
    final videos = files.length - folders;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        children: [
          const Text(
            '目录内容',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          Text(
            '$folders 个文件夹 · $videos 个视频 · 文件夹优先',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _directoryBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 36,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(_error, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () => _load(_breadcrumb.last.id),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final files = _visibleFiles;
    if (files.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _files.isEmpty
                    ? Icons.folder_off_outlined
                    : Icons.videocam_off_outlined,
                size: 38,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                _files.isEmpty ? '这个目录是空的' : '当前目录没有可播放的视频',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760 ? 2 : 1;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MainBottomBarInsets.standaloneContentPadding(context),
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 10,
            mainAxisExtent: columns == 2 ? 88 : 78,
          ),
          itemCount: files.length,
          itemBuilder: (context, index) => _fileCard(context, files[index]),
        );
      },
    );
  }

  Widget _fileCard(BuildContext context, Map<String, dynamic> file) {
    final directory = file['isDirectory'] == true;
    final colors = Theme.of(context).colorScheme;
    final accent = directory ? const Color(0xffd58a16) : colors.primary;
    return Material(
      key: ValueKey(
        'pan-share-item-${directory ? 'dir' : 'video'}-${_idOf(file).ifEmpty('${file['name']}')}',
      ),
      color: _surfaceColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: .82),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          if (directory) {
            await _openDirectory(file);
          } else {
            await _openVideo(file);
          }
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  directory
                      ? Icons.folder_rounded
                      : Icons.play_circle_outline_rounded,
                  color: accent,
                  size: 25,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file['name']?.toString() ?? '未命名文件',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      directory ? '文件夹' : '${_sizeText(file['size'])} · 视频',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: directory
                      ? colors.surfaceContainerLow
                      : colors.primaryContainer.withValues(alpha: .66),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  directory
                      ? Icons.chevron_right_rounded
                      : Icons.play_arrow_rounded,
                  size: 21,
                  color: directory
                      ? colors.onSurfaceVariant
                      : colors.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _surfaceColor(BuildContext context) {
    final color = Theme.of(context).colorScheme.surface;
    return NetCloudVisualPolicy.wallpaperActive
        ? color.withValues(alpha: .86)
        : color;
  }
}

String _idOf(Map<String, dynamic> file) =>
    file['id']?.toString() ?? file['fid']?.toString() ?? '';

String _sizeText(dynamic value) {
  final bytes = value is num ? value.toInt() : 0;
  if (bytes <= 0) return '大小未知';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  double size = bytes.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
