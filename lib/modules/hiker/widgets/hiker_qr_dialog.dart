import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/services/hiker_qr_service.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_action_dialog.dart';

Future<String?> showHikerQrInputDialog(
  BuildContext context,
  String initialValue,
) async {
  final value = await showHikerInputDialog(
    context,
    title: '生成二维码',
    initialValue: initialValue,
    hint: '输入文本或者网址',
    confirmText: '生成',
  );
  return value?.trim();
}

Future<void> showHikerQrDialog(
  BuildContext context,
  String text, {
  Uint8List? png,
}) async {
  final bytes = png ?? HikerQrService.createPng(text);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogMaxWidthConstraints,
      title: const Text('二维码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360, maxHeight: 360),
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
          const SizedBox(height: 12),
          SelectableText(
            text,
            maxLines: 4,
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: text));
            SmartDialog.showToast('内容已复制');
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制内容'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
