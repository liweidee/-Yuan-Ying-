import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:yuanying/common/widgets/clearable_text_field.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/net_cloud/upstream/data/state_store.dart'
    show CloudAccountProfile;
import '../app_services.dart';
import '../data/cloud_favorites.dart';
import '../domain/models.dart';
import 'app_popup_menu.dart';
import 'app_context_menu.dart';
import 'browser_page.dart';
import 'cloud_favorite_dialog.dart';
import 'common.dart';

Future<void> openCloudFavorite(
  BuildContext context,
  AppServices services,
  CloudFavorite favorite,
) async {
  final value = await busy(
    context,
    () => services.favorites.open(favorite),
    label: '正在打开收藏位置…',
  );
  if (value == null || !context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => BrowserPage(
        services,
        value.session,
        initialItems: value.files,
        initialTrail: value.trail,
        initialCursor: value.cursor,
        highlightedFileId: value.highlight,
      ),
    ),
  );
}

ParsedLink? _favoriteCopyLink(CloudFavorite favorite) {
  final link = favorite.session.sourceLink;
  return link != null && link.url.isNotEmpty ? link : null;
}

String _favoriteCopyLabel(CloudFavorite favorite) =>
    _favoriteCopyLink(favorite) == null ? '复制名称' : '复制分享链接';

Future<void> _copyCloudFavorite(
  BuildContext context,
  AppServices services,
  CloudFavorite favorite,
) async {
  final link = _favoriteCopyLink(favorite);
  try {
    await services.copyText(link?.textForCopy ?? favorite.name);
    if (context.mounted) {
      message(context, link == null ? '名称已复制' : '分享链接已复制');
    }
  } catch (e) {
    if (context.mounted) message(context, errorText(e));
  }
}

List<AppMenuAction<String>> _favoriteActions(CloudFavorite favorite) => [
  const AppMenuAction(
    value: 'open',
    label: '打开收藏位置',
    icon: CupertinoIcons.folder_open,
  ),
  const AppMenuAction(
    value: 'edit',
    label: '编辑收藏',
    icon: CupertinoIcons.pencil,
  ),
  AppMenuAction(
    value: favorite.pinned ? 'unpin' : 'pin',
    label: favorite.pinned ? '取消置顶' : '置顶',
    icon: favorite.pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin,
  ),
  AppMenuAction(
    value: 'copy',
    label: _favoriteCopyLabel(favorite),
    icon: CupertinoIcons.doc_on_doc,
  ),
  if (_favoriteCopyLink(favorite) != null)
    const AppMenuAction(
      value: 'copy-name',
      label: '复制名称',
      icon: CupertinoIcons.textformat,
    ),
  const AppMenuAction(
    value: 'remove',
    label: '取消收藏',
    icon: Icons.favorite_border_rounded,
  ),
];

class _FavoriteSortMenu extends StatelessWidget {
  const _FavoriteSortMenu(this.services, {this.enabled = true});
  final AppServices services;
  final bool enabled;

  @override
  Widget build(BuildContext context) => AppPopupMenuButton<CloudFavoriteSort>(
    tooltip: '收藏排序',
    icon: CupertinoIcons.sort_down,
    plain: true,
    actions: [
      for (final sort in CloudFavoriteSort.values)
        AppMenuAction(
          value: sort,
          label: sort.label,
          icon: switch (sort) {
            CloudFavoriteSort.manual => CupertinoIcons.hand_draw,
            CloudFavoriteSort.newest => CupertinoIcons.time,
            CloudFavoriteSort.recent => CupertinoIcons.clock,
            CloudFavoriteSort.name => CupertinoIcons.textformat_abc,
          },
          selected: services.favorites.sort == sort,
          enabled: enabled,
        ),
    ],
    onSelected: (sort) async {
      try {
        await services.favorites.setSort(sort);
      } catch (e) {
        if (context.mounted) message(context, errorText(e));
      }
    },
  );
}

class CloudFavoritesPage extends StatefulWidget {
  const CloudFavoritesPage(
    this.services, {
    super.key,
    this.platform,
    this.accountId,
    this.organize = false,
  });
  final AppServices services;
  final CloudPlatform? platform;
  final String? accountId;
  final bool organize;
  @override
  State<CloudFavoritesPage> createState() => _CloudFavoritesPageState();
}

class _CloudFavoritesPageState extends State<CloudFavoritesPage> {
  final _search = TextEditingController();
  late bool _organizing = widget.organize;
  bool _saving = false;
  String? _folder;

  Future<void> _editFolder([CloudFavoriteFolder? folder]) async {
    final name = await askText(
      context,
      folder == null ? '新建收藏文件夹' : '重命名文件夹',
      initial: folder?.name ?? '',
      hint: '1–80 字',
    );
    if (name == null || !mounted) return;
    await busy(context, () async {
      if (folder == null) {
        final id = await widget.services.favorites.createFolder(name);
        if (mounted) setState(() => _folder = id);
      } else {
        await widget.services.favorites.renameFolder(folder.id, name);
      }
    });
  }

  Future<void> _deleteFolder(CloudFavoriteFolder folder) async {
    if (!await confirm(
          context,
          '删除收藏文件夹',
          '“${folder.name}”中的收藏将移到未分类，收藏内容会保留。',
        ) ||
        !mounted) {
      return;
    }
    await busy(
      context,
      () => widget.services.favorites.deleteFolder(folder.id),
    );
    if (mounted) setState(() => _folder = '');
  }

  Future<void> _move(CloudFavorite favorite) async {
    final folder = await chooseCloudFavoriteFolder(
      context,
      widget.services.favorites,
      selectedId: widget.services.favorites.folderOf(favorite),
      resourceName: favorite.name,
    );
    if (folder == null || !mounted) return;
    await busy(
      context,
      () => widget.services.favorites.moveToFolder(favorite.id, folder),
    );
  }

  Widget _folderBar() {
    final all = widget.services.favorites.all;
    final folders = widget.services.favorites.folders;
    final current = folders.where((f) => f.id == _folder).firstOrNull;
    int countOf(String? id) => switch (id) {
      null => all.length,
      '' =>
        all
            .where(
              (favorite) =>
                  widget.services.favorites.folderOf(favorite).isEmpty,
            )
            .length,
      _ =>
        all
            .where(
              (favorite) => widget.services.favorites.folderOf(favorite) == id,
            )
            .length,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            _folderChip(
              label: '全部',
              count: countOf(null),
              selected: _folder == null,
              onTap: () => setState(() => _folder = null),
            ),
            _folderChip(
              label: '未分类',
              count: countOf(''),
              selected: _folder == '',
              onTap: () => setState(() => _folder = ''),
            ),
            for (final folder in folders)
              _folderChip(
                key: ValueKey('favorite-folder-${folder.id}'),
                label: folder.name,
                count: countOf(folder.id),
                icon: CupertinoIcons.folder,
                selected: _folder == folder.id,
                onTap: () => setState(() => _folder = folder.id),
              ),
            if (_organizing)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  key: const Key('favorite-folder-create'),
                  avatar: const Icon(
                    CupertinoIcons.folder_badge_plus,
                    size: 16,
                  ),
                  label: const Text('新建文件夹'),
                  onPressed: _saving ? null : () => _editFolder(),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: border(context)),
                ),
              ),
            if (_organizing && current != null)
              AppPopupMenuButton<String>(
                tooltip: '文件夹操作',
                icon: CupertinoIcons.ellipsis,
                actions: const [
                  AppMenuAction(
                    value: 'rename',
                    label: '重命名文件夹',
                    icon: CupertinoIcons.pencil,
                  ),
                  AppMenuAction(
                    value: 'delete',
                    label: '删除文件夹',
                    icon: CupertinoIcons.trash,
                  ),
                ],
                onSelected: (action) => action == 'rename'
                    ? _editFolder(current)
                    : _deleteFolder(current),
              ),
          ],
        ),
      ),
    );
  }

  Widget _folderChip({
    Key? key,
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      key: key,
      avatar: icon == null ? null : Icon(icon, size: 15),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 6),
            Container(
              constraints: const BoxConstraints(minWidth: 19),
              height: 19,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '$count',
                style: const TextStyle(fontSize: 10, height: 1),
              ),
            ),
          ],
        ),
      ),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      backgroundColor: backgroundSurface(
        context,
        color: Theme.of(context).colorScheme.surfaceContainerLow,
      ),
      selectedColor: Theme.of(context).colorScheme.primaryContainer,
      side: BorderSide(
        color: selected
            ? Theme.of(context).colorScheme.primary.withValues(alpha: .35)
            : border(context),
      ),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
  );

  bool get _desktop => const {
    TargetPlatform.windows,
    TargetPlatform.macOS,
  }.contains(Theme.of(context).platform);
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(CloudFavorite favorite) =>
      openCloudFavorite(context, widget.services, favorite);

  Future<void> _action(CloudFavorite selected, String action) async {
    final favorite = widget.services.favorites.all
        .where((f) => f.id == selected.id)
        .firstOrNull;
    if (favorite == null) return;
    switch (action) {
      case 'open':
        await _open(favorite);
      case 'edit':
        await editCloudFavorite(context, widget.services.favorites, favorite);
      case 'pin':
      case 'unpin':
        await busy(
          context,
          () =>
              widget.services.favorites.setPinned(favorite.id, action == 'pin'),
        );
      case 'copy':
        await _copyCloudFavorite(context, widget.services, favorite);
      case 'remove':
        await busy(
          context,
          () => widget.services.favorites.remove(favorite.id),
        );
      case 'copy-name':
        await widget.services.copyText(favorite.name);
        if (mounted) message(context, '名称已复制');
    }
  }

  Future<void> _reorder(
    List<CloudFavorite> visible,
    int oldIndex,
    int newIndex,
  ) async {
    if (_saving || (!_organizing && !_desktop)) return;
    if (oldIndex == newIndex) return;
    final favorite = visible[oldIndex];
    final ids = visible.map((item) => item.id).toList();
    ids.removeAt(oldIndex);
    final pinnedCount = visible.where((item) => item.pinned).length;
    final destination = favorite.pinned
        ? newIndex.clamp(0, pinnedCount - 1)
        : newIndex.clamp(pinnedCount, ids.length);
    if (destination == oldIndex) return;
    ids.insert(destination, favorite.id);
    setState(() => _saving = true);
    try {
      await widget.services.favorites.reorder(ids);
    } catch (e) {
      if (mounted) message(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _contextMenu(CloudFavorite favorite, Widget child) =>
      AppContextMenu<String>(
        key: ValueKey(favorite.id),
        identity: favorite.id,
        enabled: !_organizing && !_saving,
        actions: () =>
            widget.services.favorites.all.any((f) => f.id == favorite.id)
            ? _favoriteActions(favorite)
            : [],
        onSelected: (action) => _action(favorite, action),
        child: child,
      );

  Widget _favoriteIconButton({
    Key? key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) => IconButton(
    key: key,
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints.tightFor(width: 38, height: 42),
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, size: 20),
  );

  Widget _favoriteCard(
    BuildContext context,
    CloudFavorite favorite,
    CloudAccountProfile? account,
    int index,
  ) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = favorite.isShareLink
        ? dark
              ? const Color(0xffffca70)
              : const Color(0xffa66b0a)
        : themeAccent(context);
    final pinColor = dark ? const Color(0xffffca70) : const Color(0xffa3680c);
    final owner = [
      favorite.session.platform.shortName,
      if (account != null && account.name.isNotEmpty) account.name,
    ].join(' · ');
    final location = favorite.isShareLink ? '分享链接' : favorite.location;
    final base = backgroundSurface(context, color: colors.surface);
    final cardColor = favorite.pinned
        ? Color.alphaBlend(
            colors.primaryContainer.withValues(alpha: .075),
            base,
          )
        : base;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_organizing)
          _favoriteIconButton(
            key: ValueKey('favorite-move-${favorite.id}'),
            tooltip: '移动到文件夹',
            icon: CupertinoIcons.folder,
            onPressed: _saving ? null : () => _move(favorite),
          )
        else ...[
          _favoriteIconButton(
            key: ValueKey('favorite-copy-${favorite.id}'),
            tooltip: _favoriteCopyLabel(favorite),
            icon: CupertinoIcons.doc_on_doc,
            onPressed: () => _action(favorite, 'copy'),
          ),
          AppPopupMenuButton<String>(
            tooltip: '${favorite.name}的收藏操作',
            icon: CupertinoIcons.ellipsis,
            plain: true,
            actions: _favoriteActions(
              favorite,
            ).where((action) => action.value != 'open').toList(),
            onSelected: (action) => _action(favorite, action),
          ),
        ],
        if (_organizing) _dragHandle(favorite, index),
      ],
    );
    final cardMain = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(14),
          ),
          child: favorite.isShareLink
              ? Icon(CupertinoIcons.link, color: accent, size: 25)
              : FileGlyph(
                  favorite.file.name,
                  directory: favorite.file.isDirectory,
                  size: 25,
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      favorite.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (favorite.pinned) ...[
                    const SizedBox(width: 8),
                    Container(
                      key: ValueKey('favorite-pin-${favorite.id}'),
                      height: 23,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: pinColor.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.pin_fill,
                            size: 11,
                            color: pinColor,
                            semanticLabel: '已置顶',
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '置顶',
                            style: TextStyle(
                              color: pinColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      favorite.session.platform.shortName.characters.first,
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      owner,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.25,
                        color: secondary(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    favorite.isShareLink
                        ? CupertinoIcons.link
                        : CupertinoIcons.folder,
                    size: 13,
                    color: secondary(context),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: secondary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        actions,
      ],
    );

    return Material(
      key: ValueKey('favorite-${favorite.id}'),
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: Style.lgRadius,
        side: BorderSide(
          color: favorite.pinned
              ? colors.primary.withValues(alpha: .30)
              : border(context).withValues(alpha: .76),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _organizing || _saving ? null : () => _open(favorite),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
          child: cardMain,
        ),
      ),
    );
  }

  Widget _dragHandle(
    CloudFavorite favorite,
    int index,
  ) {
    final handle = Tooltip(
      message: '拖动排序',
      triggerMode: TooltipTriggerMode.manual,
      child: MouseRegion(
        cursor: _saving ? SystemMouseCursors.basic : SystemMouseCursors.grab,
        child: const SizedBox(
          width: 34,
          height: 42,
          child: Icon(CupertinoIcons.line_horizontal_3, size: 20),
        ),
      ),
    );
    return ReorderableDragStartListener(
      key: ValueKey('favorite-drag-${favorite.id}'),
      index: index,
      enabled: !_saving,
      child: handle,
    );
  }

  Widget _favoritesToolbar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Builder(
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return Row(
          children: [
            Expanded(
              child: ClearableTextField(
                key: const Key('favorites-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: '搜索收藏名称、目录或分享链接',
                  prefixIcon: Icon(
                    CupertinoIcons.search,
                    size: 19,
                    color: colors.onSurfaceVariant,
                  ),
                  filled: true,
                  fillColor: backgroundSurface(
                    context,
                    color: colors.surface,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 13,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: border(context).withValues(alpha: .86),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.primary, width: 1.4),
                  ),
                ),
              ),
            ),
            if (_desktop) ...[
              const SizedBox(width: 10),
              _FavoriteSortMenu(widget.services, enabled: !_saving),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('favorites-organize'),
                onPressed: _saving
                    ? null
                    : () => setState(() => _organizing = !_organizing),
                style: FilledButton.styleFrom(
                  elevation: 0,
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(CupertinoIcons.line_horizontal_3, size: 18),
                label: Text(_organizing ? '完成' : '整理'),
              ),
            ],
          ],
        );
      },
    ),
  );

  Widget _favoriteSectionHeader(
    BuildContext context,
    List<CloudFavorite> favorites,
  ) {
    final folderName = switch (_folder) {
      null => '全部收藏',
      '' => '未分类',
      final id =>
        widget.services.favorites.folders
                .where((folder) => folder.id == id)
                .firstOrNull
                ?.name ??
            '收藏列表',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Row(
        children: [
          Text(
            folderName,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          Text(
            favorites.isEmpty
                ? '暂无项目'
                : _organizing
                ? '长按拖动排序 · 置顶优先'
                : '${widget.services.favorites.sort.label} · 置顶优先',
            style: TextStyle(fontSize: 11, color: secondary(context)),
          ),
        ],
      ),
    );
  }

  Widget _favoriteList(List<CloudFavorite> favorites) {
    CloudAccountProfile? accountOf(CloudFavorite favorite) => widget
        .services
        .vault
        .profiles(favorite.session.platform)
        .where((account) => account.id == favorite.session.accountId)
        .firstOrNull;

    return ReorderableListView.builder(
      key: const Key('favorites-reorder-list'),
      buildDefaultDragHandles: false,
      onReorderItem: (oldIndex, newIndex) =>
          unawaited(_reorder(favorites, oldIndex, newIndex)),
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MainBottomBarInsets.standaloneContentPadding(context),
      ),
      itemCount: favorites.length,
      itemBuilder: (context, index) {
        final favorite = favorites[index];
        return Padding(
          key: ValueKey('favorite-row-${favorite.id}'),
          padding: EdgeInsets.only(
            bottom: index == favorites.length - 1 ? 0 : 8,
          ),
          child: _contextMenu(
            favorite,
            _favoriteCard(
              context,
              favorite,
              accountOf(favorite),
              index,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.services.store,
    builder: (context, _) => PageFrame(
      extendBodyUnderBottomSafeArea: true,
      title: '网盘收藏',
      maxWidth: null,
      actions: _desktop
          ? const []
          : [
              if (!_organizing) ...[
                _FavoriteSortMenu(widget.services, enabled: !_saving),
                IconButton(
                  key: const Key('favorites-organize'),
                  tooltip: '整理收藏',
                  onPressed: _saving
                      ? null
                      : () => setState(() => _organizing = true),
                  style: IconButton.styleFrom(
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    foregroundColor: Theme.of(
                      context,
                    ).colorScheme.onPrimaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(
                    CupertinoIcons.line_horizontal_3,
                    size: 20,
                  ),
                ),
              ] else
                TextButton(
                  key: const Key('favorites-organize'),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _organizing = false),
                  child: const Text('完成'),
                ),
              const SizedBox(width: 8),
            ],
      child: Builder(
        builder: (context) {
          final query = _search.text.trim().toLowerCase();
          final favorites = widget.services.favorites.all
              .where(
                (f) =>
                    (_folder == null ||
                        widget.services.favorites.folderOf(f) == _folder) &&
                    (widget.platform == null ||
                        widget.platform == f.session.platform) &&
                    (widget.accountId == null ||
                        widget.accountId == f.session.accountId) &&
                    (query.isEmpty ||
                        f.name.toLowerCase().contains(query) ||
                        f.file.name.toLowerCase().contains(query) ||
                        (f.isShareLink &&
                            (f.session.sourceLink?.url.toLowerCase().contains(
                                  query,
                                ) ??
                                false)) ||
                        f.location.toLowerCase().contains(query)),
              )
              .toList();
          return Column(
            children: [
              _favoritesToolbar(),
              _folderBar(),
              if (_organizing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.info_circle,
                        size: 14,
                        color: secondary(context),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '拖动右侧手柄调整顺序，自动保存；置顶收藏始终在前。',
                          style: TextStyle(
                            fontSize: 12,
                            color: secondary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _favoriteSectionHeader(context, favorites),
              Expanded(
                child: favorites.isEmpty
                    ? const EmptyPanel(
                        '暂无收藏',
                        '可收藏文件、文件夹，也可在解析结果顶部收藏分享链接。',
                        icon: Icons.favorite_border_rounded,
                      )
                    : _favoriteList(favorites),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class CloudFavoritesSummary extends StatefulWidget {
  const CloudFavoritesSummary(
    this.services, {
    super.key,
    required this.desktop,
    this.enabled = true,
  });
  final AppServices services;
  final bool desktop, enabled;

  @override
  State<CloudFavoritesSummary> createState() => _CloudFavoritesSummaryState();
}

class _CloudFavoritesSummaryState extends State<CloudFavoritesSummary> {
  final _scroll = ScrollController();
  bool _opening = false, _menuOpen = false, _saving = false;
  String? _dragging;
  bool get _android => Theme.of(context).platform == TargetPlatform.android;

  List<AppMenuAction<String>> _homeActions(CloudFavorite favorite) => [
    ..._favoriteActions(
      favorite,
    ).where((action) => action.value != 'copy' && action.value != 'copy-name'),
    const AppMenuAction(
      value: 'organize',
      label: '整理收藏',
      icon: CupertinoIcons.line_horizontal_3,
    ),
  ];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open(CloudFavorite favorite) async {
    if (_opening || _saving || _dragging != null || !widget.enabled) return;
    setState(() => _opening = true);
    try {
      await openCloudFavorite(context, widget.services, favorite);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _action(String id, String action) async {
    if (!mounted || !widget.enabled || _opening || _saving) return;
    final favorite = widget.services.favorites.all
        .where((f) => f.id == id)
        .firstOrNull;
    if (favorite == null) return;
    switch (action) {
      case 'open':
        await _open(favorite);
      case 'edit':
        await editCloudFavorite(context, widget.services.favorites, favorite);
      case 'pin':
      case 'unpin':
        await busy(
          context,
          () => widget.services.favorites.setPinned(id, action == 'pin'),
        );
      case 'organize':
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => CloudFavoritesPage(widget.services, organize: true),
          ),
        );
      case 'remove':
        await busy(context, () => widget.services.favorites.remove(id));
    }
  }

  Future<void> _menu(CloudFavorite favorite) async {
    if (_menuOpen || _opening || _saving || !widget.enabled) return;
    _menuOpen = true;
    String? action;
    try {
      action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    favorite.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(_location(favorite)),
                ),
                for (final action in _homeActions(favorite))
                  ListTile(
                    leading: Icon(action.icon),
                    title: Text(action.label),
                    onTap: () => Navigator.pop(context, action.value),
                  ),
              ],
            ),
          ),
        ),
      );
    } finally {
      _menuOpen = false;
    }
    if (action != null) await _action(favorite.id, action);
  }

  Future<void> _drop(String source, String target) async {
    if (!mounted || !widget.enabled || _saving || _opening) return;
    final favorites = widget.services.favorites.all;
    final from = favorites.indexWhere((favorite) => favorite.id == source);
    final to = favorites.indexWhere((favorite) => favorite.id == target);
    if (from < 0 ||
        to < 0 ||
        from == to ||
        favorites[from].pinned != favorites[to].pinned) {
      return;
    }
    final ids = favorites.map((favorite) => favorite.id).toList();
    ids.removeAt(from);
    ids.insert(to, source);
    setState(() => _saving = true);
    try {
      await widget.services.favorites.reorder(ids);
    } catch (e) {
      if (mounted) message(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dragTarget(CloudFavorite favorite, Widget child, bool enabled) {
    if (!const {
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }.contains(Theme.of(context).platform)) {
      return child;
    }
    return DragTarget<String>(
      key: ValueKey('home-favorite-drag-${favorite.id}'),
      onWillAcceptWithDetails: (details) {
        final source = widget.services.favorites.all
            .where((item) => item.id == details.data)
            .firstOrNull;
        return enabled &&
            source != null &&
            source.id != favorite.id &&
            source.pinned == favorite.pinned;
      },
      onAcceptWithDetails: (details) =>
          unawaited(_drop(details.data, favorite.id)),
      builder: (context, candidates, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: candidates.isEmpty
              ? null
              : themeAccent(context).withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Draggable<String>(
          data: favorite.id,
          maxSimultaneousDrags: enabled ? 1 : 0,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () => setState(() => _dragging = favorite.id),
          onDragEnd: (_) {
            if (mounted) setState(() => _dragging = null);
          },
          feedback: Material(
            color: Colors.transparent,
            child: Opacity(
              opacity: .85,
              child: Container(
                width: 88,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border(context)),
                  boxShadow: const [
                    BoxShadow(color: Color(0x24000000), blurRadius: 14),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      backgroundColor: _favoriteColor(favorite.id),
                      foregroundColor: Colors.white,
                      child: Text(_favoriteInitial(favorite.name)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      favorite.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: .3, child: child),
          child: child,
        ),
      ),
    );
  }

  Widget _grid(List<CloudFavorite> favorites, bool enabled) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      final android = _android;
      final displayed = android
          ? favorites.take(12).toList(growable: false)
          : favorites;
      final fontSize = android ? 11.0 : 13.0;
      final scaler = MediaQuery.textScalerOf(context);
      final scale = scaler.scale(fontSize) / fontSize;
      final minWidth = widget.desktop ? 64.0 : 68.0;
      final columns = android
          ? 4
          : ((constraints.maxWidth + gap) /
                    (minWidth * scale.clamp(1, 2.5) + gap))
                .floor()
                .clamp(1, 8);
      final diameter = android
          ? 40.0
          : (widget.desktop ? 46.0 : 50.0) * scale.clamp(1, 1.35);
      final captionHeight =
          (scaler.scale(fontSize) * 1.3 * (android ? 1 : 2)).ceilToDouble() + 2;
      final extent = diameter + 14 + captionHeight;
      final rows = (displayed.length / columns).ceil();
      final visibleRows = android ? rows : rows.clamp(1, 4);
      // Android previews twelve favorites; the full collection stays in All.
      final grid = GridView.builder(
        key: const Key('home-favorites-grid'),
        controller: _scroll,
        primary: false,
        physics: rows > visibleRows
            ? const ClampingScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
          mainAxisExtent: extent,
        ),
        itemCount: displayed.length,
        itemBuilder: (context, index) {
          final favorite = displayed[index];
          return _dragTarget(
            favorite,
            AppContextMenu<String>(
              key: ValueKey('home-favorite-${favorite.id}'),
              identity: favorite.id,
              enabled: enabled,
              actions: () =>
                  widget.services.favorites.all.any((f) => f.id == favorite.id)
                  ? _homeActions(favorite)
                  : [],
              onSelected: (action) => _action(favorite.id, action),
              child: Tooltip(
                message: '${favorite.name}\n${_location(favorite)}',
                excludeFromSemantics: true,
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: enabled ? () => _open(favorite) : null,
                    onLongPress: enabled ? () => _menu(favorite) : null,
                    child: Opacity(
                      opacity: enabled ? 1 : .5,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                SizedBox(
                                  height: diameter,
                                  width: diameter,
                                  child: ExcludeSemantics(
                                    child: CircleAvatar(
                                      key: ValueKey(
                                        'favorite-avatar-${favorite.id}',
                                      ),
                                      radius: diameter / 2,
                                      backgroundColor: _favoriteColor(
                                        favorite.id,
                                      ),
                                      foregroundColor: Colors.white,
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            _favoriteInitial(favorite.name),
                                            style: TextStyle(
                                              fontSize: android ? 20 : 25,
                                              height: 1.1,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (favorite.pinned)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surface,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: Icon(
                                          CupertinoIcons.pin_fill,
                                          key: ValueKey(
                                            'home-favorite-pin-${favorite.id}',
                                          ),
                                          size: 12,
                                          color: themeAccent(context),
                                          semanticLabel: '已置顶',
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: android ? 6 : 4),
                            Text(
                              android
                                  ? _favoriteCaption(favorite.name)
                                  : favorite.name,
                              key: ValueKey('favorite-caption-${favorite.id}'),
                              semanticsLabel: favorite.name,
                              maxLines: android ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: fontSize,
                                height: 1.3,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            enabled,
          );
        },
      );
      return SizedBox(
        height: visibleRows * extent + (visibleRows - 1) * gap,
        child: android
            ? grid
            : Scrollbar(
                controller: _scroll,
                thumbVisibility: rows > visibleRows,
                thickness: 3,
                radius: const Radius.circular(3),
                child: grid,
              ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.services.store,
    builder: (context, _) {
      final favorites = widget.services.favorites.all;
      final enabled = widget.enabled && !_opening && !_saving;
      final accent = Theme.of(context).brightness == Brightness.dark
          ? const Color(0xffffca70)
          : const Color(0xffa66b0a);
      return Padding(
        padding: EdgeInsets.all(
          widget.desktop ? (favorites.isEmpty ? 20 : 16) : 18,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const Key('parse-favorites'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: enabled
                        ? () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  CloudFavoritesPage(widget.services),
                            ),
                          )
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            size: 18,
                            color: accent,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              '网盘收藏',
                              style: TextStyle(
                                fontSize: widget.desktop ? 14 : 18,
                                fontWeight: widget.desktop
                                    ? FontWeight.w600
                                    : FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            favorites.isEmpty ? '全部' : '全部 ${favorites.length}',
                            style: TextStyle(fontSize: 12, color: accent),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 14,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (favorites.isNotEmpty)
                  _FavoriteSortMenu(
                    widget.services,
                    enabled: enabled && _dragging == null,
                  ),
              ],
            ),
            SizedBox(height: favorites.isEmpty ? 10 : 14),
            if (favorites.isEmpty)
              Text(
                '收藏分享链接、文件或文件夹，下次从这里直达',
                style: TextStyle(fontSize: 13, color: secondary(context)),
              )
            else
              _grid(favorites, enabled),
          ],
        ),
      );
    },
  );

  String _location(CloudFavorite favorite) {
    final account = widget.services.vault
        .profiles(favorite.session.platform)
        .where((a) => a.id == favorite.session.accountId)
        .firstOrNull;
    return '${favorite.session.platform.shortName}'
        '${account == null ? '' : ' · ${account.name}'}'
        ' · ${favorite.isShareLink
            ? '分享链接 · ${favorite.session.sourceLink?.url ?? ''}'
            : favorite.file.isDirectory
            ? '直达文件夹'
            : '打开所在文件夹'}';
  }
}

String _favoriteInitial(String name) {
  final first = name.trim().characters.firstOrNull;
  return first == null ? '藏' : first.toUpperCase().characters.first;
}

String _favoriteCaption(String name) {
  final characters = name.trim().replaceAll(RegExp(r'\s+'), ' ').characters;
  return characters.length <= 6
      ? characters.toString()
      : '${characters.take(5)}…';
}

Color _favoriteColor(String id) {
  const colors = [
    Color(0xff56877f),
    Color(0xff7b8d50),
    Color(0xff6385af),
    Color(0xff9b6a80),
    Color(0xff8870a6),
    Color(0xffaa784b),
    Color(0xff558b9e),
    Color(0xff828076),
    Color(0xff63896e),
    Color(0xff777f9f),
  ];
  // The same favorite keeps its color after a rename, reorder or app restart.
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return colors[hash % colors.length];
}
