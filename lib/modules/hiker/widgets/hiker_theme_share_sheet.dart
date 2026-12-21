import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_home_theme.dart';
import 'package:yuanying/modules/hiker/services/hiker_cloud_paste_service.dart';
import 'package:yuanying/modules/hiker/services/hiker_home_theme_codec.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

enum HikerThemeShareKind { theme, filteredTheme, module, group, code }

class HikerThemeShareTarget {
  const HikerThemeShareTarget({
    required this.key,
    required this.label,
    required this.subtitle,
    required this.shareName,
    required this.token,
    required this.kind,
    this.isTheme = false,
  });

  final String key;
  final String label;
  final String subtitle;
  final String shareName;
  final String token;
  final HikerThemeShareKind kind;
  final bool isTheme;

  String get fileName {
    final safe = shareName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    return '${safe.isEmpty ? 'theme' : safe}.hiker';
  }

  String cloudClipboardText(String cloudUrl) {
    final suffix = isTheme ? '主题' : '元素';
    return '我的主页「$shareName」$suffix￥sharePaste￥$cloudUrl';
  }
}

List<HikerThemeShareTarget> hikerThemeShareTargets(HikerHomeTheme theme) {
  final targets = <HikerThemeShareTarget>[
    HikerThemeShareTarget(
      key: 'theme-full',
      label: '完整主题',
      subtitle: '保留全部模块与全局常量，适合备份迁移',
      shareName: theme.name,
      token: HikerHomeThemeCodec.encodeTheme(theme),
      kind: HikerThemeShareKind.theme,
      isTheme: true,
    ),
    HikerThemeShareTarget(
      key: 'theme-enabled',
      label: '仅启用项',
      subtitle: '过滤已关闭的顶层元素，更适合公开分享',
      shareName: theme.name,
      token: HikerHomeThemeCodec.encodeTheme(theme, enabledOnly: true),
      kind: HikerThemeShareKind.filteredTheme,
      isTheme: true,
    ),
  ];
  var index = 0;
  void addModules(Iterable<HikerHomeModule> modules, {String owner = ''}) {
    for (final module in modules) {
      final kind = module.pattern == 3
          ? HikerThemeShareKind.group
          : module.pattern == 2
          ? HikerThemeShareKind.code
          : HikerThemeShareKind.module;
      final detail = kind == HikerThemeShareKind.group
          ? '书签组 · ${module.children.length} 个元素'
          : kind == HikerThemeShareKind.code
          ? '代码模块'
          : '单项元素 · ${module.type}';
      targets.add(
        HikerThemeShareTarget(
          key: 'module-${index++}',
          label: module.displayName,
          subtitle: owner.isEmpty ? detail : '$detail · 位于「$owner」',
          shareName: module.name.trim().isEmpty
              ? module.displayName
              : module.name.trim(),
          token: HikerHomeThemeCodec.encodeModule(module),
          kind: kind,
        ),
      );
      if (kind == HikerThemeShareKind.group && module.children.isNotEmpty) {
        addModules(module.children, owner: module.displayName);
      }
    }
  }

  addModules(theme.modules);
  return targets;
}

Future<void> showHikerThemeShareSheet({
  required BuildContext context,
  required HikerHomeTheme theme,
  required Future<void> Function(HikerThemeShareTarget target) onCopy,
  required Future<void> Function(HikerThemeShareTarget target) onExportFile,
  required Future<void> Function(
    HikerThemeShareTarget target,
    HikerCloudPasteProvider provider,
  )
  onUploadCloud,
}) {
  return showHikerAdaptiveBottomSheet<void>(
    context: context,
    borderRadius: Style.mdRadius,
    builder: (sheetContext) => _HikerThemeShareSheet(
      theme: theme,
      targets: hikerThemeShareTargets(theme),
      onCopy: onCopy,
      onExportFile: onExportFile,
      onUploadCloud: onUploadCloud,
    ),
  );
}

class _HikerThemeShareSheet extends StatefulWidget {
  const _HikerThemeShareSheet({
    required this.theme,
    required this.targets,
    required this.onCopy,
    required this.onExportFile,
    required this.onUploadCloud,
  });

  final HikerHomeTheme theme;
  final List<HikerThemeShareTarget> targets;
  final Future<void> Function(HikerThemeShareTarget target) onCopy;
  final Future<void> Function(HikerThemeShareTarget target) onExportFile;
  final Future<void> Function(
    HikerThemeShareTarget target,
    HikerCloudPasteProvider provider,
  )
  onUploadCloud;

  @override
  State<_HikerThemeShareSheet> createState() => _HikerThemeShareSheetState();
}

class _HikerThemeShareSheetState extends State<_HikerThemeShareSheet> {
  String? _expandedKey;
  String? _busyKey;

  Future<void> _run(
    HikerThemeShareTarget target,
    String actionKey,
    Future<void> Function() task,
  ) async {
    if (_busyKey != null) return;
    setState(() => _busyKey = actionKey);
    try {
      await task();
    } catch (_) {
      if (mounted) showHikerToast('分享操作失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _busyKey = null);
      } else {
        _busyKey = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final themeTargets = widget.targets
        .where((target) => target.isTheme)
        .toList(growable: false);
    final moduleTargets = widget.targets
        .where((target) => !target.isTheme)
        .toList(growable: false);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '分享 / 导出',
                    style: hikerSheetTitleStyle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.theme.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '每个主题和模块都可直接复制、导出 .hiker 或上传云剪贴板',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            HikerSheetCloseButton(
              key: const ValueKey('hiker-theme-share-close'),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _sectionHeader(context, '主题数据', '${themeTargets.length} 项'),
        for (var index = 0; index < themeTargets.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _targetCard(context, themeTargets[index]),
        ],
        const SizedBox(height: 14),
        _sectionHeader(context, '单项模块', '${moduleTargets.length} 项'),
        if (moduleTargets.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                '当前主题还没有可单独分享的模块',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          )
        else
          for (var index = 0; index < moduleTargets.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            _targetCard(context, moduleTargets[index]),
          ],
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title, String count) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            count,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _targetCard(BuildContext context, HikerThemeShareTarget target) {
    final colors = Theme.of(context).colorScheme;
    final expanded = _expandedKey == target.key;
    final baseKey = 'hiker-theme-share-${target.key}';
    return DecoratedBox(
      key: ValueKey('$baseKey-card'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: Style.mdRadius,
        border: Border.all(
          color: expanded
              ? colors.primary.withValues(alpha: 0.6)
              : colors.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.62),
                    borderRadius: Style.mdRadius,
                  ),
                  child: SizedBox.square(
                    dimension: 34,
                    child: Icon(
                      _iconFor(target.kind),
                      size: 18,
                      color: colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        target.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        target.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: _actionButton(
                    context,
                    key: ValueKey('$baseKey-copy'),
                    icon: Icons.copy_rounded,
                    label: '复制',
                    onPressed: _busyKey == null
                        ? () => _run(
                            target,
                            '${target.key}:copy',
                            () => widget.onCopy(target),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _actionButton(
                    context,
                    key: ValueKey('$baseKey-file'),
                    icon: Icons.file_download_outlined,
                    label: '.hiker',
                    onPressed: _busyKey == null
                        ? () => _run(
                            target,
                            '${target.key}:file',
                            () => widget.onExportFile(target),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _actionButton(
                    context,
                    key: ValueKey('$baseKey-cloud'),
                    icon: Icons.cloud_upload_outlined,
                    label: '云剪贴板',
                    selected: expanded,
                    onPressed: _busyKey == null
                        ? () => setState(
                            () => _expandedKey = expanded ? null : target.key,
                          )
                        : null,
                  ),
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                key: ValueKey('$baseKey-providers'),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: Style.mdRadius,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '选择云剪贴板，上传后自动复制口令',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          for (
                            var index = 0;
                            index < HikerCloudPasteService.providers.length;
                            index++
                          ) ...[
                            if (index > 0) const SizedBox(width: 6),
                            Expanded(
                              child: _providerButton(
                                context,
                                target,
                                HikerCloudPasteService.providers[index],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionButton(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool selected = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: selected ? colors.primary : colors.onSurface,
        backgroundColor: selected
            ? colors.primaryContainer.withValues(alpha: 0.52)
            : colors.surface,
        side: BorderSide(
          color: selected
              ? colors.primary.withValues(alpha: 0.72)
              : colors.outlineVariant,
        ),
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      ),
    );
  }

  Widget _providerButton(
    BuildContext context,
    HikerThemeShareTarget target,
    HikerCloudPasteProvider provider,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isDefault =
        provider.name == HikerCloudPasteService.defaultProviderName;
    final busy = _busyKey == '${target.key}:cloud:${provider.name}';
    return OutlinedButton(
      key: ValueKey('hiker-theme-share-${target.key}-${provider.name}'),
      onPressed: _busyKey == null
          ? () => _run(
              target,
              '${target.key}:cloud:${provider.name}',
              () => widget.onUploadCloud(target, provider),
            )
          : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: colors.onSurface,
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.outlineVariant),
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            provider.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
          if (isDefault)
            Text(
              busy ? '上传中…' : '默认推荐',
              style: TextStyle(
                color: colors.primary,
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  static IconData _iconFor(HikerThemeShareKind kind) {
    return switch (kind) {
      HikerThemeShareKind.theme => Icons.layers_rounded,
      HikerThemeShareKind.filteredTheme => Icons.filter_alt_outlined,
      HikerThemeShareKind.group => Icons.folder_special_outlined,
      HikerThemeShareKind.code => Icons.code_rounded,
      HikerThemeShareKind.module => Icons.bookmark_outline_rounded,
    };
  }
}
