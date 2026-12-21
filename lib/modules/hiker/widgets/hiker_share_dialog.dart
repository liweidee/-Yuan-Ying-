import 'package:flutter/material.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

Future<String?> showHikerShareDialog({
  required BuildContext context,
  required HikerRule rule,
}) {
  const options = <({String value, IconData icon, String label})>[
    (value: 'token', icon: Icons.copy_all_rounded, label: '明文口令'),
    (value: 'file1', icon: Icons.description_outlined, label: '文件形式1'),
    (
      value: 'file2',
      icon: Icons.insert_drive_file_outlined,
      label: '文件形式2',
    ),
    (value: 'package1', icon: Icons.folder_zip_outlined, label: '小程序包1'),
    (value: 'package2', icon: Icons.archive_outlined, label: '小程序包2'),
    (
      value: 'cloud6',
      icon: Icons.cloud_upload_outlined,
      label: '云剪贴板6',
    ),
    (value: 'cloud2', icon: Icons.cloud_queue_rounded, label: '云剪贴板2'),
    (value: 'cloud5', icon: Icons.cloud_outlined, label: '云剪贴板5'),
  ];
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final colors = Theme.of(dialogContext).colorScheme;
      return Dialog(
        backgroundColor: colors.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '分享小程序',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  rule.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: options.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 40,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemBuilder: (context, index) {
                    final option = options[index];
                    return _ShareOptionButton(
                      option: option,
                      onTap: () => Navigator.pop(dialogContext, option.value),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _ShareOptionButton extends StatelessWidget {
  const _ShareOptionButton({required this.option, required this.onTap});

  final ({String value, IconData icon, String label}) option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.52),
      borderRadius: Style.mdRadius,
      child: InkWell(
        key: ValueKey('hiker-share-option-${option.value}'),
        borderRadius: Style.mdRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Icon(option.icon, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
