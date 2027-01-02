import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/modules/net_cloud/widgets/cloud_transfer_ui.dart';
import '../app_services.dart';
import '../domain/uploads.dart';
import '../upload/upload_task.dart';
import '../transfer/rapid_transfer_task.dart';
import 'rapid_transfers_page.dart';
import 'browser_page.dart';
import 'common.dart';
import 'app_context_menu.dart';
import 'app_popup_menu.dart';
import 'download_progress.dart';
import 'transfer_widgets.dart';
import 'download_concurrency_dialog.dart';

class UploadsPage extends StatefulWidget {
  const UploadsPage(
    this.services, {
    super.key,
    this.active = true,
    this.transportMode,
    this.onTransportModeChanged,
  });
  final AppServices services;
  final bool active;
  final int? transportMode;
  final ValueChanged<int>? onTransportModeChanged;
  @override
  State<UploadsPage> createState() => _UploadsPageState();
}

class _UploadsPageState extends State<UploadsPage> with WidgetsBindingObserver {
  int filter = 0;
  bool foreground = true, detailsOpen = false, continuing = false;
  final busyIds = <String>{}, busyCrossIds = <String>{};
  Color get accent => themeCompanion(context);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => foreground = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool accepts(UploadTask t, int value) => switch (value) {
    1 => t.active,
    2 => t.status == UploadStatus.completed,
    3 => t.canRetry,
    _ => true,
  };

  bool acceptsCross(RapidTransferTask t, int value) => switch (value) {
    1 => t.active,
    2 => t.status == RapidTaskStatus.completed && !t.canRetry,
    3 => t.canRetry,
    _ => true,
  };

  Future<void> action(UploadTask t, Future<void> Function() work) async {
    if (!mounted || continuing || !busyIds.add(t.id)) return;
    setState(() {});
    try {
      await work();
    } catch (e) {
      if (mounted) message(context, errorText(e));
    } finally {
      if (mounted) setState(() => busyIds.remove(t.id));
    }
  }

  Future<void> _continueAll() async {
    if (!mounted ||
        continuing ||
        busyIds.isNotEmpty ||
        busyCrossIds.isNotEmpty) {
      return;
    }
    final uploads = widget.services.uploads;
    final transfers = widget.services.rapidTransfers;
    // Capture once: a task that fails again must wait for the next user action.
    final candidates = [
      for (final t in uploads.tasks.where((t) => t.canRetry))
        (id: t.id, cross: false),
      for (final t in transfers.tasks.where((t) => t.canRetry))
        (id: t.id, cross: true),
    ];
    if (candidates.isEmpty) return;
    setState(() => continuing = true);
    var queued = 0, failed = 0;
    String? firstError;
    try {
      for (final candidate in candidates) {
        final retryable = candidate.cross
            ? transfers.task(candidate.id)?.canRetry == true
            : uploads.task(candidate.id)?.canRetry == true;
        if (!retryable) continue;
        try {
          if (candidate.cross) {
            await transfers.retry(candidate.id);
          } else {
            await uploads.retry(candidate.id);
          }
          queued++;
        } catch (e) {
          failed++;
          firstError ??= errorText(e);
        }
      }
      if (mounted) {
        message(
          context,
          failed == 0
              ? '已加入队列 $queued 个任务'
              : '已加入队列 $queued 个任务；$failed 个未能继续：$firstError',
        );
      }
    } finally {
      if (mounted) setState(() => continuing = false);
    }
  }

  Future<void> cancel(UploadTask t) async {
    if (await confirm(
      context,
      '取消上传',
      t.isFolder ? '停止这个文件夹的上传？已完成的文件会保留，继续时只上传未完成文件。' : '停止这个文件的上传？重新上传会从头开始。',
    )) {
      if (mounted) await action(t, () => widget.services.uploads.cancel(t.id));
    }
  }

  Future<void> openFolder(UploadTask t) async {
    final session = await busy(
      context,
      () => widget.services.cloud.reopenSpace(t.session),
      label: '正在打开目标目录…',
    );
    if (!mounted || session == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => BrowserPage(
          widget.services,
          session,
          initialTrail: [
            (session.rootId, '全部文件'),
            if (t.parent != session.rootId) (t.parent, t.folderName),
          ],
          highlightedFileId: t.fileId.isEmpty ? null : t.fileId,
        ),
      ),
    );
  }

  Color _tint(UploadTask t) => switch (t.status) {
    UploadStatus.completed => const Color(0xff30b866),
    UploadStatus.failed || UploadStatus.interrupted => const Color(0xffe05a51),
    UploadStatus.pending || UploadStatus.running => accent,
    _ => secondary(context),
  };

  String _amount(UploadTask t) => t.isFolder
      ? '${t.folder!.completedFiles}/${t.folder!.files.length} 个文件 · ${t.folder!.directories.length} 个目录 · ${formatBytes(t.sent.clamp(0, t.size))} / ${formatBytes(t.size)}'
      : t.status == UploadStatus.running && t.phase == UploadPhase.uploading
      ? '${formatBytes(t.sent.clamp(0, t.size))} / ${formatBytes(t.size)}'
      : formatBytes(t.size);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.services.uploads,
      widget.services.rapidTransfers,
      widget.services.store,
    ]),
    builder: (context, _) {
      final all = widget.services.uploads.tasks;
      final cross = widget.services.rapidTransfers.tasks;
      final tasks =
          <({UploadTask? upload, RapidTransferTask? cross})>[
            for (final t in all.where((t) => accepts(t, filter)))
              (upload: t, cross: null),
            for (final t in cross.where((t) => acceptsCross(t, filter)))
              (upload: null, cross: t),
          ]..sort((a, b) {
            int rank(({UploadTask? upload, RapidTransferTask? cross}) t) =>
                t.upload?.status == UploadStatus.running ||
                    t.cross?.status == RapidTaskStatus.running
                ? 0
                : (t.upload?.active ?? t.cross!.active)
                ? 1
                : (t.upload?.canRetry ?? t.cross!.canRetry)
                ? 2
                : 3;
            final order = rank(a).compareTo(rank(b));
            return order != 0
                ? order
                : (b.upload?.createdAt ?? b.cross!.createdAt).compareTo(
                    a.upload?.createdAt ?? a.cross!.createdAt,
                  );
          });
      final indices = {
        for (var i = 0; i < tasks.length; i++)
          ValueKey(tasks[i].upload?.id ?? tasks[i].cross!.id): i,
      };
      final filters = [
        for (var index = 0; index < 4; index++)
          CloudTransferFilterEntry(
            ['全部', '进行中', '已完成', '待处理'][index],
            all.where((task) => accepts(task, index)).length +
                cross.where((task) => acceptsCross(task, index)).length,
          ),
      ];
      final canContinue =
          all.any((task) => task.canRetry) ||
          cross.any((task) => task.canRetry);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CloudTransferControlBar(
                mode: widget.transportMode,
                onModeChanged: widget.onTransportModeChanged,
                filters: filters,
                selectedFilter: filter,
                onFilterSelected: (value) => setState(() => filter = value),
                keyPrefix: 'upload-filter',
                trailing: _shellTrailing(canContinue),
              ),
              _summary(all, cross),
              Expanded(
                child: tasks.isEmpty
                    ? CloudTransferEmptyState(
                        icon: CupertinoIcons.cloud_upload,
                        title: filter == 0
                            ? '暂无上传或跨盘任务'
                            : '暂无${['', '进行中', '已完成', '待处理'][filter]}任务',
                        subtitle: filter == 0
                            ? '在网盘文件列表中选择上传或跨盘传输，离开页面后任务仍会继续'
                            : '切换其他分类查看上传与跨盘记录',
                        steps: filter == 0
                            ? const [
                                CloudTransferStep('在网盘选择上传内容'),
                                CloudTransferStep('等待或重试任务'),
                                CloudTransferStep('在这里查看进度'),
                              ]
                            : const [],
                      )
                    : ListView.builder(
                        key: const PageStorageKey('uploads'),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          MainBottomBarInsets.standaloneContentPadding(context),
                        ),
                        itemCount: tasks.length,
                        findChildIndexCallback: (key) => indices[key],
                        itemBuilder: (context, index) =>
                            tasks[index].upload != null
                            ? _task(tasks[index].upload!)
                            : CrossTransferRow(
                                widget.services,
                                tasks[index].cross!,
                                key: ValueKey(tasks[index].cross!.id),
                                active: widget.active && foreground,
                                enabled: !continuing,
                                onBusyChanged: (busy) {
                                  if (!mounted) return;
                                  setState(() {
                                    final id = tasks[index].cross!.id;
                                    if (busy) {
                                      busyCrossIds.add(id);
                                    } else {
                                      busyCrossIds.remove(id);
                                    }
                                  });
                                },
                              ),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _shellTrailing(bool canContinue) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _concurrencySelector(),
      if (canContinue || continuing) ...[
        const SizedBox(width: 8),
        _continueButton(),
      ],
    ],
  );

  Widget _concurrencySelector() {
    final concurrent = widget.services.settings.crossTransferConcurrent;
    final options = {1, 2, 3, 5, 8, concurrent}.toList()..sort();
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('cross-transfer-concurrency-setting'),
      height: 38,
      padding: const EdgeInsets.only(left: 11, right: 5),
      decoration: BoxDecoration(
        color: backgroundSurface(context, color: colors.surface),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: border(context).withValues(alpha: .86)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '同时处理',
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(width: 2),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              key: const Key('cross-transfer-concurrency'),
              value: concurrent,
              isDense: true,
              padding: EdgeInsets.zero,
              iconSize: 15,
              iconEnabledColor: colors.onSurfaceVariant,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
              items: [
                for (final value in options)
                  DropdownMenuItem(value: value, child: Text('$value')),
                const DropdownMenuItem(value: 0, child: Text('自定义…')),
              ],
              selectedItemBuilder: (context) =>
                  List.generate(options.length + 1, (_) => Text('$concurrent')),
              onChanged: (value) {
                if (value == 0) {
                  editCrossTransferConcurrency(context, widget.services);
                } else if (value != null) {
                  busy(
                    context,
                    () => widget.services.updateSettings({
                      'crossTransferConcurrent': value,
                    }),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _continueButton() {
    final colors = Theme.of(context).colorScheme;
    return FilledButton.icon(
      key: const ValueKey('upload-continue-all'),
      onPressed: continuing || busyIds.isNotEmpty || busyCrossIds.isNotEmpty
          ? null
          : _continueAll,
      icon: const Icon(CupertinoIcons.play_fill, size: 13),
      label: Text(continuing ? '正在继续…' : '一键继续'),
      style: FilledButton.styleFrom(
        elevation: 0,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: colors.primaryContainer,
        foregroundColor: colors.onPrimaryContainer,
        disabledBackgroundColor: colors.surfaceContainerLow,
        disabledForegroundColor: colors.onSurfaceVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
        ),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _summary(List<UploadTask> all, List<RapidTransferTask> cross) {
    final active =
        all.where((t) => t.active).length + cross.where((t) => t.active).length;
    final pending =
        all.where((t) => t.status == UploadStatus.pending).length +
        cross.where((t) => t.status == RapidTaskStatus.pending).length;
    final speed =
        all
            .where(
              (t) =>
                  t.status == UploadStatus.running &&
                  t.phase == UploadPhase.uploading,
            )
            .fold<int>(0, (n, t) => n + t.speed) +
        cross
            .where(
              (t) =>
                  t.active &&
                  t.entries.any(
                    (e) =>
                        e.status == RapidEntryStatus.downloading ||
                        e.status == RapidEntryStatus.uploading,
                  ),
            )
            .fold<int>(0, (n, t) => n + t.speed);
    final retryable =
        all.where((task) => task.canRetry).length +
        cross.where((task) => task.canRetry).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              active > 0
                  ? '传输 ${active - pending} · 等待 $pending'
                  : all.any((t) => t.isFolder) || cross.isNotEmpty
                  ? '共 ${all.length + cross.length} 个任务'
                  : '共 ${all.length} 个文件',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: secondary(context)),
            ),
          ),
          if (active > 0) ...[
            const SizedBox(width: 8),
            Icon(
              cross.any((t) => t.active)
                  ? CupertinoIcons.arrow_up_arrow_down
                  : CupertinoIcons.arrow_up,
              size: 12,
              color: accent,
            ),
            const SizedBox(width: 4),
            Text(
              speed > 0 ? '${formatBytes(speed)}/s' : '准备中',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: accent,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ] else if (retryable > 0) ...[
            const SizedBox(width: 8),
            Text(
              '待处理 $retryable 个',
              style: TextStyle(fontSize: 12, color: secondary(context)),
            ),
          ],
        ],
      ),
    );
  }

  List<AppMenuAction<String>> _actions(String id) {
    final task = widget.services.uploads.task(id);
    if (task == null || continuing || busyIds.contains(id)) return const [];
    return [
      const AppMenuAction(
        value: 'details',
        label: '任务详情',
        icon: CupertinoIcons.info_circle,
      ),
      const AppMenuAction(
        value: 'folder',
        label: '打开目标目录',
        icon: CupertinoIcons.folder_open,
      ),
      const AppMenuAction(
        value: 'copy-name',
        label: '复制文件名',
        icon: CupertinoIcons.doc_on_doc,
      ),
      if (task.active)
        const AppMenuAction(
          value: 'cancel',
          label: '取消上传',
          icon: CupertinoIcons.stop_circle,
          destructive: true,
        )
      else ...[
        if (task.canRetry)
          AppMenuAction(
            value: 'retry',
            label: task.isFolder ? '继续上传' : '重新上传',
            icon: CupertinoIcons.arrow_clockwise,
          ),
        const AppMenuAction(
          value: 'remove',
          label: '删除记录',
          icon: CupertinoIcons.trash,
          destructive: true,
        ),
      ],
    ];
  }

  Widget _task(UploadTask t) {
    return AppContextMenu<String>(
      key: ValueKey(t.id),
      enabled: !busyIds.contains(t.id),
      identity: t.id,
      actions: () => _actions(t.id),
      onSelected: (selected) => _taskAction(t.id, selected),
      child: _taskContent(t),
    );
  }

  Widget _taskContent(UploadTask t) {
    final manager = widget.services.uploads;
    final locked = continuing || busyIds.contains(t.id);
    final tint = _tint(t);
    return TransferTaskRow(
      key: ValueKey(t.id),
      rowKey: ValueKey('upload-row-${t.id}'),
      name: t.name,
      directory: t.isFolder,
      onTap: () => _details(t.id),
      statusLabel: t.stage,
      statusColor: tint,
      failed:
          t.status == UploadStatus.failed ||
          t.status == UploadStatus.interrupted,
      meta: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${_amount(t)} · 上传到 ${t.session.platform.label}',
            ),
            if (t.active && t.phase == UploadPhase.uploading && t.speed > 0)
              TextSpan(
                text: ' · ${formatBytes(t.speed)}/s',
                style: TextStyle(color: accent),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          color: secondary(context),
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      location: '目标目录 / ${t.folderName}',
      platformMark: PlatformMark(platform: t.session.platform, size: 14),
      progress: TransferProgress.upload(
        t,
        compact: true,
        enabled:
            widget.active &&
            foreground &&
            ModalRoute.of(context)?.isCurrent != false,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TransferActionButton(
            key: ValueKey('upload-action-${t.id}'),
            color: t.active || t.canRetry ? accent : const Color(0xff30b866),
            icon: t.active
                ? CupertinoIcons.stop
                : t.canRetry
                ? CupertinoIcons.arrow_clockwise
                : CupertinoIcons.folder,
            label: t.active
                ? '取消上传'
                : t.canRetry
                ? t.isFolder
                      ? '继续上传'
                      : '重新上传'
                : '打开目标目录：${t.folderName}',
            onPressed: locked
                ? null
                : () {
                    if (t.active) {
                      cancel(t);
                    } else if (t.canRetry) {
                      action(t, () => manager.retry(t.id));
                    } else {
                      action(t, () => openFolder(t));
                    }
                  },
          ),
          if (!locked) ...[
            const SizedBox(width: 4),
            AppPopupMenuButton<String>(
              tooltip: '更多上传操作',
              icon: CupertinoIcons.ellipsis,
              plain: true,
              actions: _actions(t.id),
              onSelected: (selected) => _taskAction(t.id, selected),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _details(String id) async {
    if (detailsOpen) return;
    detailsOpen = true;
    String? selected;
    try {
      selected = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (context) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .82,
            ),
            child: AnimatedBuilder(
              animation: widget.services.uploads,
              builder: (context, _) {
                final task = widget.services.uploads.task(id);
                if (task == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('这条上传记录已移除'),
                  );
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          FileGlyph(
                            task.name,
                            directory: task.isFolder,
                            size: 34,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              task.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '${task.stage} · ${_amount(task)}',
                        style: TextStyle(color: _tint(task), fontSize: 13),
                      ),
                      TransferProgress.upload(task, enabled: foreground),
                      const SizedBox(height: 16),
                      _detailLine(
                        context,
                        '上传账号',
                        '${task.session.platform.shortName} · ${task.accountName}',
                      ),
                      _detailLine(context, '目标目录', task.folderName),
                      if (task.isFolder && task.folder!.currentItem.isNotEmpty)
                        _detailLine(context, '当前文件', task.folder!.currentItem),
                      _detailLine(context, '创建时间', formatDate(task.createdAt)),
                      if (task.error.isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _tint(task).withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SelectableText(
                            task.error,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: _tint(task),
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(CupertinoIcons.folder, color: accent),
                        title: const Text('打开目标目录'),
                        onTap: () => Navigator.pop(context, 'folder'),
                      ),
                      if (task.active)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            CupertinoIcons.stop_circle,
                            color: Colors.red,
                          ),
                          title: const Text('取消上传'),
                          subtitle: Text(
                            task.isFolder ? '已完成的文件保留，可继续未完成文件' : '重新上传会从头开始',
                          ),
                          onTap: () => Navigator.pop(context, 'cancel'),
                        )
                      else ...[
                        if (task.canRetry)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              CupertinoIcons.arrow_clockwise,
                              color: accent,
                            ),
                            title: Text(task.isFolder ? '继续上传' : '重新上传'),
                            onTap: () => Navigator.pop(context, 'retry'),
                          ),
                        ListTile(
                          key: const Key('uploads-remove-record'),
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            CupertinoIcons.trash,
                            color: Colors.red,
                          ),
                          title: const Text('删除记录'),
                          subtitle: const Text('保留网盘中的文件'),
                          onTap: () => Navigator.pop(context, 'remove'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    } finally {
      detailsOpen = false;
    }
    if (!mounted || selected == null) return;
    await _taskAction(id, selected);
  }

  Future<void> _taskAction(String id, String selected) async {
    if (!mounted || busyIds.contains(id)) return;
    final task = widget.services.uploads.task(id);
    if (task == null) return;
    switch (selected) {
      case 'details':
        await _details(id);
      case 'copy-name':
        await widget.services.copyText(task.name);
        if (mounted) message(context, '文件名已复制');
      case 'folder':
        await action(task, () => openFolder(task));
      case 'cancel':
        if (task.active) await cancel(task);
      case 'retry':
        if (task.canRetry) {
          await action(task, () => widget.services.uploads.retry(id));
        }
      case 'remove':
        if (!task.active) {
          await action(task, () => widget.services.uploads.remove(id));
        }
    }
  }

  Widget _detailLine(
    BuildContext context,
    String label,
    String value,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: secondary(context))),
        const SizedBox(width: 18),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 12, height: 1.5)),
        ),
      ],
    ),
  );
}
