import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

import 'package:yuanying/common/widgets/adaptive_bottom_sheet_size.dart';
import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/music/models/direct_music_playlist.dart';
import 'package:yuanying/modules/music/services/direct_music_playback.dart';
import 'package:yuanying/modules/net_cloud/services/cloud_download_manager.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_file_actions.dart';
import 'package:yuanying/modules/net_cloud/services/net_cloud_visual_policy.dart';
import 'package:yuanying/modules/net_cloud/upstream/ui/common.dart';
import 'package:yuanying/modules/net_cloud/widgets/cloud_transfer_ui.dart';

class CloudDownloadsPage extends StatefulWidget {
  const CloudDownloadsPage({
    super.key,
    this.embedded = false,
    this.transportMode,
    this.onTransportModeChanged,
  });

  final bool embedded;
  final int? transportMode;
  final ValueChanged<int>? onTransportModeChanged;

  @override
  State<CloudDownloadsPage> createState() => _CloudDownloadsPageState();
}

class _CloudDownloadsPageState extends State<CloudDownloadsPage> {
  int _filter = 0;

  static const _filterLabels = ['全部', '下载中', '已完成', '失败'];

  bool _accepts(CloudDownloadStatus status, int filter) => switch (filter) {
    1 =>
      status == CloudDownloadStatus.waiting ||
          status == CloudDownloadStatus.downloading,
    2 => status == CloudDownloadStatus.completed,
    3 => status == CloudDownloadStatus.failed,
    _ => true,
  };

  Future<void> _openLocal(Map<String, dynamic> task) async {
    final path = task['savePath']?.toString() ?? '';
    if (path.isEmpty || !File(path).existsSync()) {
      SmartDialog.showToast('文件已被移动或删除');
      return;
    }
    final rawFile = task['file'];
    final name = rawFile is Map
        ? (rawFile['displayName'] ?? rawFile['name'] ?? '').toString()
        : path.split(Platform.pathSeparator).last;
    final fileUri = Uri.file(path).toString();
    switch (fileKind(name)) {
      case FileKind.video:
        await Get.toNamed(
          AppPages.detail,
          arguments: {
            'isPush': true,
            'isDirectPushMode': true,
            'directUrl': fileUri,
            'directTitle': name,
            'sourceName': '网盘',
            'directPlaySourceName': '网盘',
            'vodContent': '来自网盘播放',
            'directSupportsFavorite': true,
            'directSupportsHistory': false,
            '_controllerTag':
                'cloud_download_${DateTime.now().microsecondsSinceEpoch}',
          },
          preventDuplicates: false,
        );
      case FileKind.audio:
        DirectMusicPlayback.start(
          DirectMusicPlaylist(
            tracks: [
              DirectMusicTrack(
                title: name,
                url: fileUri,
                sourceId: 'cloud-download-${task['id']}',
              ),
            ],
            title: name,
            cover: '',
            sourceName: '网盘',
            vodId: 'cloud_download_${task['id']}',
            initialIndex: 0,
            resolver: null,
            supportsFavorite: false,
            supportsHistory: false,
          ),
        );
      case FileKind.image:
        await Get.to<void>(
          () => GalleryViewer(
            quality: 100,
            sources: [
              SourceModel(url: path, sourceType: SourceType.fileImage),
            ],
            initIndex: 0,
          ),
          routeName: '/cloud_download_image',
        );
      default:
        SmartDialog.showToast('暂不支持预览，请点“更多”用系统应用打开');
    }
  }

  String _nameOf(Map<String, dynamic> task) {
    final rawFile = task['file'];
    return rawFile is Map
        ? (rawFile['displayName'] ?? rawFile['name'] ?? '网盘文件').toString()
        : '网盘文件';
  }

  Future<void> _fileAction(
    Future<void> Function() action, {
    String fallback = '文件操作失败，请稍后重试',
  }) async {
    try {
      await action();
    } catch (error) {
      final text = error.toString().replaceFirst('AppException: ', '');
      SmartDialog.showToast(text.isEmpty ? fallback : text);
    }
  }

  Future<void> _showTaskActions(Map<String, dynamic> task) async {
    final manager = CloudDownloadManager.instance;
    final status = manager.statusOf(task);
    final path = task['savePath']?.toString() ?? '';
    final exists = path.isNotEmpty && File(path).existsSync();
    final name = _nameOf(task);
    final progress = manager.progressOf(task['id'].toString());
    final description = _sheetDescription(
      task,
      status,
      exists: exists,
      path: path,
      progress: progress,
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: Style.bottomSheetRadius,
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: AdaptiveBottomSheetSize(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: BottomSheetDragHandle()),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(
                          sheetContext,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  children: [
                    if (status == CloudDownloadStatus.completed && exists) ...[
                      ListTile(
                        leading: const Icon(Icons.apps_rounded),
                        title: const Text('用其他应用打开'),
                        onTap: () => Navigator.pop(sheetContext, 'open-with'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.share_rounded),
                        title: const Text('分享文件'),
                        onTap: () => Navigator.pop(sheetContext, 'share'),
                      ),
                      if (Platform.isWindows ||
                          Platform.isMacOS ||
                          Platform.isLinux)
                        ListTile(
                          leading: const Icon(Icons.folder_open_rounded),
                          title: const Text('打开所在文件夹'),
                          onTap: () => Navigator.pop(sheetContext, 'reveal'),
                        ),
                    ],
                    ListTile(
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: Theme.of(sheetContext).colorScheme.error,
                      ),
                      title: Text(
                        status == CloudDownloadStatus.completed
                            ? '移除下载记录'
                            : '删除任务',
                        style: TextStyle(
                          color: Theme.of(sheetContext).colorScheme.error,
                        ),
                      ),
                      onTap: () => Navigator.pop(sheetContext, 'delete'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open-with':
        await _fileAction(
          () => NetCloudFileActions.instance.openWith(path, name),
        );
      case 'share':
        await _fileAction(
          () => NetCloudFileActions.instance.shareFile(path, name),
        );
      case 'reveal':
        await _fileAction(
          () => NetCloudFileActions.instance.revealFile(path),
        );
      case 'delete':
        await _remove(task, completed: status == CloudDownloadStatus.completed);
    }
  }

  String _sheetDescription(
    Map<String, dynamic> task,
    CloudDownloadStatus status, {
    required bool exists,
    required String path,
    required CloudDownloadProgress? progress,
  }) {
    final date = formatDate((task['createdAt'] as num?)?.toInt() ?? 0);
    switch (status) {
      case CloudDownloadStatus.waiting:
        return '等待中 · $date';
      case CloudDownloadStatus.downloading:
        final total = progress?.total ?? 0;
        final received = progress?.received ?? 0;
        final parts = <String>[
          total > 0
              ? '下载中 ${(received / total * 100).clamp(0, 100).toStringAsFixed(0)}%'
              : '下载中',
          if ((progress?.speed ?? 0) > 0) '${formatBytes(progress!.speed)}/s',
          if ((progress?.retries ?? 0) > 0) '自动重试 ${progress!.retries} 次',
          date,
        ];
        return parts.join(' · ');
      case CloudDownloadStatus.paused:
        return '已暂停 · $date';
      case CloudDownloadStatus.failed:
        final error = task['error']?.toString().trim() ?? '';
        return '${error.isEmpty ? '下载失败' : error} · $date';
      case CloudDownloadStatus.completed:
        if (!exists) return '文件已被移动或删除 · 下载记录仍保留';
        var bytes = progress?.total ?? 0;
        if (bytes <= 0) {
          try {
            bytes = File(path).lengthSync();
          } on FileSystemException {
            bytes = 0;
          }
        }
        return bytes > 0
            ? '已完成 · ${formatBytes(bytes)} · $date'
            : '已完成 · $date';
    }
  }

  Future<void> _remove(
    Map<String, dynamic> task, {
    bool completed = false,
  }) async {
    final deleteFile = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final compact = MediaQuery.sizeOf(dialogContext).width < 480;
        final textStyle = compact
            ? TextButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              )
            : null;
        final filledStyle = compact
            ? FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              )
            : null;
        final cancel = TextButton(
          style: textStyle,
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('取消'),
        );
        final recordOnly = TextButton(
          style: textStyle,
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(completed ? '仅移除记录' : '仅删除任务'),
        );
        final deleteLocal = FilledButton(
          style: filledStyle,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(completed ? '同时删除本地文件' : '删除任务和文件'),
        );
        return AlertDialog(
          constraints: Style.dialogMaxWidthConstraints,
          title: Text(completed ? '移除下载记录' : '删除下载任务'),
          content: Text(
            completed ? '是否同时删除已经保存到本机的文件？' : '是否同时删除已经下载到本机的文件？',
          ),
          actions: [
            if (compact)
              SizedBox(
                width: double.infinity,
                child: Row(
                  children: [
                    Expanded(flex: 2, child: cancel),
                    const SizedBox(width: 4),
                    Expanded(flex: 3, child: recordOnly),
                    const SizedBox(width: 4),
                    Expanded(flex: 4, child: deleteLocal),
                  ],
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  cancel,
                  const SizedBox(width: 4),
                  recordOnly,
                  const SizedBox(width: 4),
                  deleteLocal,
                ],
              ),
          ],
        );
      },
    );
    if (deleteFile == null) return;
    await CloudDownloadManager.instance.remove(
      task,
      deleteFile: deleteFile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final manager = CloudDownloadManager.instance;
    final content = AnimatedBuilder(
      animation: manager,
      builder: (context, _) {
        final all = manager.tasks;
        final tasks = all
            .where((task) => _accepts(manager.statusOf(task), _filter))
            .toList(growable: false);
        final active = all
            .where(
              (task) =>
                  manager.statusOf(task) == CloudDownloadStatus.downloading ||
                  manager.statusOf(task) == CloudDownloadStatus.waiting,
            )
            .length;
        final completed = all
            .where(
              (task) => manager.statusOf(task) == CloudDownloadStatus.completed,
            )
            .length;
        final filters = [
          for (var index = 0; index < _filterLabels.length; index++)
            CloudTransferFilterEntry(
              _filterLabels[index],
              all
                  .where(
                    (task) => _accepts(manager.statusOf(task), index),
                  )
                  .length,
            ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CloudTransferControlBar(
              mode: widget.transportMode,
              onModeChanged: widget.onTransportModeChanged,
              filters: filters,
              selectedFilter: _filter,
              onFilterSelected: (value) => setState(() => _filter = value),
              keyPrefix: 'net-cloud-download-filter',
              trailing: _summaryText(
                context,
                active: active,
                completed: completed,
              ),
            ),
            Expanded(
              child: tasks.isEmpty
                  ? _emptyState(context, all.isEmpty)
                  : ListView.builder(
                      key: const PageStorageKey('net-cloud-downloads'),
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        MainBottomBarInsets.standaloneContentPadding(context),
                      ),
                      itemCount: tasks.length,
                      itemBuilder: (context, index) => Padding(
                        padding: EdgeInsets.only(
                          bottom: index == tasks.length - 1 ? 0 : 10,
                        ),
                        child: _taskCard(context, tasks[index], manager),
                      ),
                    ),
            ),
          ],
        );
      },
    );
    if (widget.embedded) return content;
    final background = NetCloudVisualPolicy.wallpaperActive
        ? Colors.transparent
        : Theme.of(context).colorScheme.surface;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        title: const Text('下载管理'),
      ),
      body: content,
    );
  }

  Widget _summaryText(
    BuildContext context, {
    required int active,
    required int completed,
  }) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        item(Theme.of(context).colorScheme.primary, '$active 个进行中'),
        const SizedBox(width: 16),
        item(muted.withValues(alpha: .55), '$completed 个已完成'),
      ],
    );
  }

  Widget _emptyState(BuildContext context, bool noTasks) {
    return CloudTransferEmptyState(
      icon: noTasks
          ? Icons.cloud_download_outlined
          : Icons.filter_alt_off_outlined,
      title: noTasks ? '暂无网盘下载' : '当前分类暂无任务',
      subtitle: noTasks ? '下载任务会保存在这里，并跟随源影的亮暗与壁纸主题' : '切换其他分类查看下载任务',
      steps: noTasks
          ? const [
              CloudTransferStep('在网盘选择文件'),
              CloudTransferStep('点击下载'),
              CloudTransferStep('在这里管理进度'),
            ]
          : const [],
    );
  }

  Widget _taskCard(
    BuildContext context,
    Map<String, dynamic> task,
    CloudDownloadManager manager,
  ) {
    final id = task['id'].toString();
    final status = manager.statusOf(task);
    final progress = manager.progressOf(id);
    final rawFile = task['file'];
    final name = rawFile is Map
        ? (rawFile['displayName'] ?? rawFile['name'] ?? '文件').toString()
        : '文件';
    final savedPath = task['savePath']?.toString() ?? '';
    final saved = File(savedPath);
    final missing =
        status == CloudDownloadStatus.completed &&
        savedPath.isNotEmpty &&
        !saved.existsSync();
    final received =
        progress?.received ??
        (status == CloudDownloadStatus.completed && saved.existsSync()
            ? saved.lengthSync()
            : 0);
    final total =
        progress?.total ??
        (rawFile is Map ? (rawFile['size'] as num?)?.toInt() ?? 0 : 0);
    final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final amber = dark ? const Color(0xffffca70) : const Color(0xffa3680c);
    final statusColor = switch (status) {
      CloudDownloadStatus.completed => missing ? amber : colors.primary,
      CloudDownloadStatus.failed => colors.error,
      CloudDownloadStatus.paused => amber,
      _ => colors.primary,
    };
    final statusIcon = switch (status) {
      CloudDownloadStatus.waiting => Icons.schedule_rounded,
      CloudDownloadStatus.downloading => Icons.downloading_rounded,
      CloudDownloadStatus.paused => Icons.pause_circle_outline_rounded,
      CloudDownloadStatus.completed =>
        missing ? Icons.folder_off_outlined : Icons.check_circle_rounded,
      CloudDownloadStatus.failed => Icons.error_outline_rounded,
    };
    final statusLabel = switch (status) {
      CloudDownloadStatus.waiting => '等待中',
      CloudDownloadStatus.downloading =>
        total > 0 ? '${(ratio * 100).toStringAsFixed(0)}% · 下载中' : '下载中',
      CloudDownloadStatus.paused => '已暂停',
      CloudDownloadStatus.completed => missing ? '文件已移动' : '已完成',
      CloudDownloadStatus.failed => '下载失败',
    };
    final kind = fileKind(name);
    final kindLabel = switch (kind) {
      FileKind.folder => '文件夹',
      FileKind.video => '视频',
      FileKind.audio => '音频',
      FileKind.image => '图片',
      FileKind.archive => '压缩包',
      FileKind.pdf => 'PDF',
      FileKind.android => '安装包',
      FileKind.text => '文本',
      _ => '文件',
    };
    final detailText = switch (status) {
      CloudDownloadStatus.completed =>
        missing
            ? '本地文件不存在，可从“更多”移除记录'
            : total > 0
            ? '${formatBytes(total)} · $kindLabel · 点击查看'
            : '$kindLabel · 点击查看',
      CloudDownloadStatus.failed =>
        '${task['error']?.toString().isNotEmpty == true ? task['error'] : '下载失败'} · 可重试',
      _ when total > 0 =>
        '${formatBytes(received)} / ${formatBytes(total)} · $kindLabel'
            '${progress != null && progress.speed > 0 ? ' · ${formatBytes(progress.speed)}/s' : ''}'
            '${progress != null && progress.retries > 0 ? ' · 自动重试 ${progress.retries} 次' : ''}',
      _ => '${formatBytes(received)} · $kindLabel',
    };
    final relativePath = task['relativePath']?.toString() ?? '';
    final location = savedPath.isNotEmpty
        ? savedPath
        : relativePath.isNotEmpty
        ? '下载目录 / $relativePath'
        : '默认下载目录';
    final base = backgroundSurface(context, color: colors.surface);
    final tint = switch (status) {
      CloudDownloadStatus.waiting ||
      CloudDownloadStatus.downloading => colors.primaryContainer.withValues(
        alpha: .14,
      ),
      CloudDownloadStatus.failed => colors.errorContainer.withValues(
        alpha: .16,
      ),
      _ => null,
    };
    final cardColor = tint == null ? base : Color.alphaBlend(tint, base);
    final cardBorder = switch (status) {
      CloudDownloadStatus.waiting ||
      CloudDownloadStatus.downloading => colors.primary.withValues(alpha: .38),
      CloudDownloadStatus.failed => colors.error.withValues(alpha: .32),
      _ => border(context).withValues(alpha: .76),
    };
    final leading = CloudTransferFileTile(
      name: name,
      directory: kind == FileKind.folder,
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              height: 23,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusIcon, size: 12, color: statusColor),
                  const SizedBox(width: 4),
                  Text(
                    statusLabel,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          detailText,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            height: 1.3,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              Icons.folder_outlined,
              size: 13,
              color: colors.onSurfaceVariant.withValues(alpha: .78),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                location,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.3,
                  color: colors.onSurfaceVariant.withValues(alpha: .82),
                ),
              ),
            ),
          ],
        ),
        if (status == CloudDownloadStatus.downloading) ...[
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: total > 0 ? ratio : null,
              minHeight: 6,
              color: colors.primary,
              backgroundColor: colors.primary.withValues(alpha: .12),
            ),
          ),
        ],
      ],
    );
    final actions = <Widget>[];
    if (status == CloudDownloadStatus.downloading) {
      actions.add(
        _actionButton(
          context,
          tooltip: '暂停',
          icon: Icons.pause_rounded,
          emphasized: true,
          onPressed: () => manager.pause(task),
        ),
      );
    } else if (status == CloudDownloadStatus.paused) {
      actions.add(
        _actionButton(
          context,
          tooltip: '继续',
          icon: Icons.play_arrow_rounded,
          emphasized: true,
          onPressed: () => manager.resume(task),
        ),
      );
    } else if (status == CloudDownloadStatus.failed) {
      actions.add(
        _actionButton(
          context,
          tooltip: '重试',
          icon: Icons.refresh_rounded,
          emphasized: true,
          onPressed: () => manager.retry(task),
        ),
      );
    } else if (status == CloudDownloadStatus.completed && !missing) {
      actions.add(
        _actionButton(
          context,
          tooltip: '打开',
          icon: switch (kind) {
            FileKind.video || FileKind.audio => Icons.play_arrow_rounded,
            FileKind.image => Icons.image_outlined,
            _ => Icons.open_in_new_rounded,
          },
          emphasized: true,
          onPressed: () => _openLocal(task),
        ),
      );
    }
    actions.addAll([
      _actionButton(
        context,
        tooltip: '更多',
        icon: Icons.more_horiz_rounded,
        onPressed: () => _showTaskActions(task),
      ),
    ]);

    return DecoratedBox(
      key: ValueKey('cloud-download-$id'),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: Style.lgRadius,
        border: Border.all(
          color: cardBorder,
          width: status == CloudDownloadStatus.downloading ? 1.25 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: Style.lgRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: status == CloudDownloadStatus.completed
              ? () => _openLocal(task)
              : null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 520;
              final actionRow = Row(
                mainAxisSize: MainAxisSize.min,
                children: actions,
              );
              return Padding(
                padding: compact
                    ? const EdgeInsets.fromLTRB(13, 12, 8, 12)
                    : const EdgeInsets.fromLTRB(16, 16, 12, 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 84),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      leading,
                      SizedBox(width: compact ? 10 : 14),
                      Expanded(child: info),
                      SizedBox(width: compact ? 5 : 8),
                      actionRow,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _actionButton(
    BuildContext context, {
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    bool emphasized = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final foreground = emphasized ? colors.primary : colors.onSurfaceVariant;
    final background = emphasized
        ? colors.primaryContainer.withValues(alpha: .68)
        : Colors.transparent;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: background,
        minimumSize: const Size(38, 38),
        maximumSize: const Size(38, 38),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: Icon(icon, size: 20),
    );
  }
}
