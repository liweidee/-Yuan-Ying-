import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_import_request.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

/// 从工作台顶部发起导入时，先选择来源。
///
/// 选择结果返回前不会启动文件选择器、链接输入框或解析流程，保证一次只保留
/// 一个主要模态。
Future<HikerImportSource?> showHikerImportSourceSheet({
  required BuildContext context,
}) {
  return showHikerAdaptiveBottomSheet<HikerImportSource>(
    context: context,
    builder: (sheetContext) => const _HikerImportSourceSheet(),
  );
}

class _HikerImportSourceSheet extends StatelessWidget {
  const _HikerImportSourceSheet();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      key: const ValueKey('hiker-import-source-sheet'),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '导入小程序',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '选择导入来源',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          _SourceTile(
            key: const ValueKey('hiker-import-source-clipboard'),
            icon: Icons.content_paste_go_rounded,
            title: '从剪贴板识别',
            subtitle: '自动识别分享口令、规则文本或云口令',
            onTap: () => Navigator.pop(
              context,
              HikerImportSource.clipboard,
            ),
          ),
          const SizedBox(height: 9),
          _SourceTile(
            key: const ValueKey('hiker-import-source-file'),
            icon: Icons.folder_zip_outlined,
            title: '从文件导入',
            subtitle: '支持规则文件、合集和小程序压缩包',
            onTap: () => Navigator.pop(context, HikerImportSource.file),
          ),
          const SizedBox(height: 9),
          _SourceTile(
            key: const ValueKey('hiker-import-source-link'),
            icon: Icons.link_rounded,
            title: '从链接导入',
            subtitle: '从订阅地址或远程规则包下载',
            onTap: () => Navigator.pop(context, HikerImportSource.link),
          ),
          const SizedBox(height: 10),
          TextButton(
            key: const ValueKey('hiker-import-source-cancel'),
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(42),
              foregroundColor: colors.onSurfaceVariant,
              backgroundColor: colors.surfaceContainerHighest.withValues(
                alpha: 0.62,
              ),
              shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
            ),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: Style.mdRadius,
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 67,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Container(
                  width: 37,
                  height: 37,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 19, color: colors.primary),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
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
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
