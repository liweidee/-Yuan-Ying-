part of 'hiker_list_renderer.dart';

class _ButtonGroup extends StatefulWidget {
  const _ButtonGroup({
    required this.items,
    required this.scroll,
    required this.onOpen,
    required this.onLongAction,
  });

  final List<HikerItem> items;
  final bool scroll;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, Map<String, dynamic> action) onLongAction;

  @override
  State<_ButtonGroup> createState() => _ButtonGroupState();
}

class _ButtonGroupState extends State<_ButtonGroup> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scroll) {
      return Padding(
        key: const ValueKey('hiker-scroll-group-padding'),
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var index = 0; index < widget.items.length; index++)
                      Padding(
                        key: ValueKey('hiker-scroll-button-spacing-$index'),
                        padding: EdgeInsets.only(
                          left: index == 0 ? 0 : 5,
                          right: index == widget.items.length - 1 ? 0 : 5,
                        ),
                        child: _button(context, widget.items[index]),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: HikerExpandButton(
                key: const ValueKey('hiker-button-expand'),
                onPressed: () => _showExpanded(context),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('hiker-button-group-padding'),
      padding: const EdgeInsets.all(10),
      child: Wrap(
        key: const ValueKey('hiker-button-wrap'),
        spacing: 9,
        runSpacing: 8,
        children: [
          for (final item in widget.items) _button(context, item),
        ],
      ),
    );
  }

  Widget _button(BuildContext context, HikerItem item) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final explicitColor = item.extra.textColor == 0
        ? null
        : Color(item.extra.textColor);
    final explicitBackground = _parseHikerColor(
      item.extra.backgroundColor,
    );
    // 883 的 scroll_button / flex_button 完全不读取 isSel。点击分类或线路
    // 后不能先套一层主题选中态，等待规则刷新后再替换。
    final defaultForeground = colors.onSurface;
    final defaultBackground = dark
        ? colors.surfaceContainerHighest
        : HikerStyleTokens.compactFill;
    final foreground = explicitColor ?? defaultForeground;
    return GestureDetector(
      onLongPress: () {
        final custom = item.extra.longClick;
        if (custom.isNotEmpty) {
          widget.onLongAction(item, custom.first);
        }
      },
      child: OutlinedButton(
        onPressed: () => widget.onOpen(item),
        style: OutlinedButton.styleFrom(
          backgroundColor: explicitBackground ?? defaultBackground,
          foregroundColor: foreground,
          side: BorderSide.none,
          padding: widget.scroll
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: widget.scroll ? const Size(0, 30) : const Size(40, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: HikerStyledText(
          item.title,
          maxLines: 1,
          allowCssStyles: !widget.scroll,
          textAlign: item.extra.textAlign.toLowerCase() == 'left'
              ? TextAlign.left
              : TextAlign.center,
          style: TextStyle(
            color: foreground,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Future<void> _showExpanded(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return showHikerChoiceGridDialog<HikerItem>(
      context: context,
      title: '请选择',
      entries: [
        for (final item in widget.items) _expandedEntry(item, colors),
      ],
    ).then((item) {
      if (item != null) widget.onOpen(item);
    });
  }

  HikerChoiceEntry<HikerItem> _expandedEntry(
    HikerItem item,
    ColorScheme colors,
  ) {
    final explicitColor = item.extra.textColor == 0
        ? null
        : Color(item.extra.textColor);
    // 883 展开弹窗通过 with(list, 3, ...) 创建，未设置 selectedIndex。
    // 深色背景按钮在弹窗中使用去掉富文本标记的标题，避免白字失去对比。
    final plainTitle = _isDeepHighlightBackground(
      item.extra.backgroundColor,
    );
    return HikerChoiceEntry(
      value: item,
      label: item.title,
      selected: false,
      textColor: plainTitle ? colors.onSurface : explicitColor,
      builder: (context) => plainTitle
          ? Text(
              hikerPlainText(item.title),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurface, fontSize: 14),
            )
          : HikerStyledText(
              item.title,
              maxLines: 1,
              allowCssStyles: !widget.scroll,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: explicitColor ?? colors.onSurface,
                fontSize: 14,
              ),
            ),
    );
  }
}

bool _isDeepHighlightBackground(String value) {
  final color = _parseHikerColor(value);
  if (color == null) return false;
  final luminance = color.r * 0.299 + color.g * 0.587 + color.b * 0.114;
  return luminance <= 0.5;
}

Color? _parseHikerColor(String value) {
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  return parsed == null ? null : Color(parsed);
}

class _HikerInput extends StatefulWidget {
  const _HikerInput({
    required this.item,
    required this.revision,
    required this.forceSyncRevision,
    required this.onSubmit,
    this.onChange,
  });

  final HikerItem item;
  final int revision;
  final int forceSyncRevision;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String>? onChange;

  @override
  State<_HikerInput> createState() => _HikerInputState();
}

class _HikerInputState extends State<_HikerInput> {
  late final TextEditingController controller = TextEditingController(
    text: widget.item.extra.defaultValue.isNotEmpty
        ? widget.item.extra.defaultValue
        : widget.item.extra.lastText,
  );
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = controller.text.isNotEmpty;
  }

  @override
  void didUpdateWidget(covariant _HikerInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousValue = oldWidget.item.extra.defaultValue.isNotEmpty
        ? oldWidget.item.extra.defaultValue
        : oldWidget.item.extra.lastText;
    final nextValue = widget.item.extra.defaultValue.isNotEmpty
        ? widget.item.extra.defaultValue
        : widget.item.extra.lastText;
    final pageRefreshed = oldWidget.revision != widget.revision;
    final forceSync = oldWidget.forceSyncRevision != widget.forceSyncRevision;
    final shouldSync =
        forceSync ||
        (!_focusNode.hasFocus && (pageRefreshed || previousValue != nextValue));
    if (shouldSync && controller.text != nextValue) {
      controller.value = TextEditingValue(
        text: nextValue,
        selection: TextSelection.collapsed(offset: nextValue.length),
      );
      _hasText = nextValue.isNotEmpty;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extra = widget.item.extra;
    final colors = Theme.of(context).colorScheme;
    final textarea =
        extra.inputType.toLowerCase() == 'textarea' || extra.highlight;
    final heightMultiplier = extra.height == 0 ? 3 : extra.height.clamp(1, 12);
    final inputHeight = !textarea
        ? 44.0
        : extra.height < 0
        ? null
        : 44.0 * heightMultiplier;
    const inputTextSize = 14.0;
    final explicitColor = extra.textColor == 0 ? null : Color(extra.textColor);
    final actionTitle = widget.item.title.isEmpty ? '确定' : widget.item.title;
    final searchGlyph = const {
      '🔍',
      '🔎',
      '搜索图标',
    }.contains(actionTitle.trim());
    final searchLike = searchGlyph || actionTitle.trim() == '搜索';
    // 883 TextWatcher：非 textarea 输入框有内容时显示 clearBtn，
    // textarea（含高亮多行编辑）始终隐藏。清空只改文本并触发 onChange，
    // 不会触发右侧搜索/确定动作。
    final showClearButton = !textarea && _hasText;
    const actionTextStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.bold,
    );
    final actionTextPainter = TextPainter(
      text: TextSpan(text: actionTitle, style: actionTextStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final actionWidth = searchGlyph
        ? 44.0
        : (actionTextPainter.width + 32).clamp(68.0, 160.0).toDouble();
    final inputHint = widget.item.desc.trim().isNotEmpty
        ? widget.item.desc.trim()
        : searchLike
        ? '搜索'
        : '请输入';
    final textField = TextField(
      controller: controller,
      focusNode: _focusNode,
      obscureText: extra.inputType.toLowerCase() == 'password',
      keyboardType:
          extra.inputType.toLowerCase() == 'number' ||
              extra.inputType.toLowerCase() == 'numeric'
          ? TextInputType.number
          : TextInputType.text,
      minLines: 1,
      maxLines: textarea ? null : 1,
      textAlignVertical: textarea
          ? TextAlignVertical.top
          : TextAlignVertical.center,
      style: TextStyle(fontSize: inputTextSize, color: explicitColor),
      onChanged: (value) {
        if (_hasText != value.isNotEmpty) {
          setState(() => _hasText = value.isNotEmpty);
        }
        widget.onChange?.call(value);
      },
      decoration: InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.fromLTRB(
          17,
          textarea ? 12 : 0,
          5,
          textarea ? 12 : 0,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        suffixIconConstraints: const BoxConstraints.tightFor(
          width: 32,
          height: 32,
        ),
        suffixIcon: showClearButton
            ? IconButton(
                key: const ValueKey('hiker-input-clear'),
                padding: const EdgeInsets.all(8),
                tooltip: '清除内容',
                onPressed: () {
                  controller.clear();
                  setState(() => _hasText = false);
                  widget.onChange?.call('');
                },
                icon: Icon(
                  Icons.cancel,
                  size: 16,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              )
            : null,
      ),
      onSubmitted: extra.highlight ? null : widget.onSubmit,
    );
    final action = extra.titleVisible && !extra.highlight
        ? InkWell(
            onTap: () => widget.onSubmit(controller.text),
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: searchGlyph ? 10 : 8,
                ),
                child: searchGlyph
                    ? Icon(
                        Icons.search_rounded,
                        key: const ValueKey('hiker-input-search-icon'),
                        size: 22,
                        color: explicitColor ?? HikerStyleTokens.selectedText,
                      )
                    : HikerStyledText(
                        actionTitle,
                        key: const ValueKey('hiker-input-action-text'),
                        maxLines: 1,
                        style: TextStyle(
                          color: explicitColor ?? HikerStyleTokens.selectedText,
                          fontWeight: actionTextStyle.fontWeight,
                          fontSize: actionTextStyle.fontSize,
                        ),
                      ),
              ),
            ),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Container(
        key: const ValueKey('hiker-input-shell'),
        height: inputHeight,
        constraints: inputHeight == null
            ? const BoxConstraints(minHeight: 44)
            : null,
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? colors.surfaceContainerHighest.withValues(alpha: 0.3)
              : Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        foregroundDecoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? colors.outline
                : HikerStyleTokens.text,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          fit: inputHeight == null ? StackFit.loose : StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: textarea && inputHeight != null
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.center,
              children: [
                Expanded(child: textField),
                if (action != null) SizedBox(width: actionWidth),
              ],
            ),
            if (!_hasText)
              Positioned(
                left: 17,
                right: (action == null ? 0 : actionWidth) + 5,
                top: textarea ? 12 : 0,
                bottom: textarea ? null : 0,
                child: IgnorePointer(
                  child: Align(
                    alignment: textarea
                        ? Alignment.topLeft
                        : Alignment.centerLeft,
                    child: Text(
                      inputHint,
                      key: const ValueKey('hiker-input-placeholder'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF888888),
                        fontSize: inputTextSize,
                      ),
                    ),
                  ),
                ),
              ),
            if (action != null)
              Positioned(
                key: const ValueKey('hiker-input-action-region'),
                top: 0,
                right: 0,
                bottom: 0,
                width: actionWidth,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Container(
                        key: const ValueKey('hiker-input-divider'),
                        width: 1,
                        color: colors.outlineVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    Expanded(child: action),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
