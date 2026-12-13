import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_page_insets.dart';

Future<String?> showHikerCodeEditor(
  BuildContext context, {
  required String title,
  required String initialValue,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => HikerCodeEditorDialog(
      title: title,
      initialValue: initialValue,
    ),
  );
}

class HikerCodeEditorDialog extends StatefulWidget {
  const HikerCodeEditorDialog({
    super.key,
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<HikerCodeEditorDialog> createState() => _HikerCodeEditorDialogState();
}

class _HikerCodeEditorDialogState extends State<HikerCodeEditorDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.initialValue,
  );
  final scrollController = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
          title: Text(widget.title),
          actions: [
            IconButton(
              tooltip: '粘贴',
              onPressed: _paste,
              icon: const Icon(Icons.content_paste),
            ),
            IconButton(
              tooltip: '复制全部',
              onPressed: _copyAll,
              icon: const Icon(Icons.copy_all_outlined),
            ),
            IconButton(
              tooltip: '清空',
              onPressed: () => setState(controller.clear),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('应用'),
            ),
            const SizedBox(width: 10),
          ],
        ),
        body: ColoredBox(
          color: colors.surfaceContainerLowest,
          child: Scrollbar(
            controller: scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: scrollController,
              padding: EdgeInsets.fromLTRB(
                14,
                12,
                14,
                HikerPageInsets.scrollBottom(context),
              ),
              child: TextField(
                controller: controller,
                autofocus: true,
                minLines: 30,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 14,
                  height: 1.5,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: '在此输入 JavaScript 或选择器规则',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    final next = controller.text.replaceRange(start, end, text);
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _copyAll() async {
    await Clipboard.setData(ClipboardData(text: controller.text));
    SmartDialog.showToast('已复制全部代码');
  }
}
