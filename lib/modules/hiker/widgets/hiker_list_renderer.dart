import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:yuanying/modules/action/widgets/simple_html_text.dart';
import 'package:yuanying/modules/hiker/models/hiker_item.dart';

abstract final class HikerColTypeRegistry {
  static const all = <String>[
    'text_1',
    'text_2',
    'text_3',
    'text_4',
    'text_5',
    'text_center_1',
    'long_text',
    'rich_text',
    'avatar',
    'text_icon',
    'movie_1',
    'movie_2',
    'movie_3',
    'movie_1_left_pic',
    'movie_1_vertical_pic',
    'movie_1_vertical_pic_blur',
    'movie_3_marquee',
    'pic_1',
    'pic_1_full',
    'pic_1_center',
    'pic_1_card',
    'pic_2',
    'pic_2_card',
    'pic_3',
    'pic_3_square',
    'icon_4',
    'icon_4_card',
    'icon_small_4',
    'icon_round_4',
    'icon_round_small_4',
    'icon_5',
    'icon_5_no_crop',
    'icon_2',
    'icon_2_round',
    'icon_small_3',
    'icon_3_fill',
    'icon_3_round_fill',
    'icon_1_search',
    'icon_1_left_pic',
    'card_pic_1',
    'card_pic_2',
    'card_pic_3',
    'card_pic_3_center',
    'card_pic_2_2',
    'card_pic_2_2_left',
    'flex_button',
    'scroll_button',
    'input',
    'line',
    'line_blank',
    'blank_block',
    'big_blank_block',
    'big_big_blank_block',
    'header',
    'footer',
    'x5_webview_single',
    'video',
  ];

  static const _portrait = <String, int>{
    'text_1': 60,
    'text_2': 30,
    'text_3': 20,
    'text_4': 15,
    'text_5': 12,
    'text_center_1': 60,
    'long_text': 60,
    'rich_text': 60,
    'avatar': 60,
    'text_icon': 60,
    'movie_1': 60,
    'movie_2': 30,
    'movie_3': 20,
    'movie_1_left_pic': 60,
    'movie_1_vertical_pic': 60,
    'movie_1_vertical_pic_blur': 60,
    'movie_3_marquee': 20,
    'pic_1': 60,
    'pic_1_full': 60,
    'pic_1_center': 60,
    'pic_1_card': 60,
    'pic_2': 30,
    'pic_2_card': 30,
    'pic_3': 20,
    'pic_3_square': 20,
    'icon_4': 15,
    'icon_4_card': 15,
    'icon_small_4': 15,
    'icon_round_4': 15,
    'icon_round_small_4': 15,
    'icon_5': 12,
    'icon_5_no_crop': 12,
    'icon_2': 30,
    'icon_2_round': 30,
    'icon_small_3': 20,
    'icon_3_fill': 20,
    'icon_3_round_fill': 20,
    'icon_1_search': 60,
    'icon_1_left_pic': 60,
    'card_pic_1': 60,
    'card_pic_2': 30,
    'card_pic_3': 20,
    'card_pic_3_center': 20,
    'card_pic_2_2': 30,
    'card_pic_2_2_left': 30,
    'flex_button': 60,
    'scroll_button': 60,
    'input': 60,
    'line': 60,
    'line_blank': 60,
    'blank_block': 60,
    'big_blank_block': 60,
    'big_big_blank_block': 60,
    'header': 60,
    'footer': 60,
    'x5_webview_single': 60,
    'video': 60,
  };

  static const _landscape = <String, int>{
    'text_2': 15,
    'movie_2': 15,
    'movie_3': 10,
    'pic_2': 15,
    'pic_2_card': 15,
    'icon_4': 10,
    'icon_4_card': 10,
    'icon_small_4': 10,
    'icon_round_4': 10,
    'icon_round_small_4': 10,
    'icon_2': 15,
    'icon_2_round': 15,
    'card_pic_2': 15,
    'card_pic_3': 10,
    'card_pic_3_center': 10,
    'card_pic_2_2': 15,
    'card_pic_2_2_left': 15,
  };

  static bool contains(String value) => all.contains(value);

  static String normalize(HikerItem item) {
    final configured = item.colType;
    return contains(configured) ? configured : 'movie_3';
  }

  static int span(String type, {required bool landscape}) {
    if (!contains(type)) type = 'movie_3';
    return landscape
        ? (_landscape[type] ?? _portrait[type] ?? 20)
        : (_portrait[type] ?? 20);
  }
}

class HikerListRenderer extends StatelessWidget {
  const HikerListRenderer({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onInput,
    required this.onLoadMore,
  });

  final List<HikerItem> items;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final children = <Widget>[];
        for (var index = 0; index < items.length; index++) {
          final item = items[index];
          final type = HikerColTypeRegistry.normalize(item);
          if (type == 'flex_button' || type == 'scroll_button') {
            final group = <HikerItem>[item];
            while (index + 1 < items.length) {
              final next = HikerColTypeRegistry.normalize(items[index + 1]);
              if (next != type) break;
              group.add(items[++index]);
            }
            children.add(
              SizedBox(
                width: width,
                child: _ButtonGroup(
                  items: group,
                  scroll: type == 'scroll_button',
                  onOpen: onOpen,
                ),
              ),
            );
            continue;
          }
          final span = HikerColTypeRegistry.span(type, landscape: landscape);
          final itemWidth = width * span / 60;
          children.add(
            SizedBox(
              width: itemWidth,
              child: _HikerGridItem(
                item: item,
                type: type,
                onOpen: onOpen,
                onInput: onInput,
                onLoadMore: onLoadMore,
              ),
            ),
          );
        }
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.start,
          children: children,
        );
      },
    );
  }
}

class _HikerGridItem extends StatelessWidget {
  const _HikerGridItem({
    required this.item,
    required this.type,
    required this.onOpen,
    required this.onInput,
    required this.onLoadMore,
  });

  final HikerItem item;
  final String type;
  final ValueChanged<HikerItem> onOpen;
  final void Function(HikerItem item, String value) onInput;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (type == 'line') {
      return Divider(
        height: 1,
        thickness: 1,
        color: Theme.of(context).colorScheme.outlineVariant,
      );
    }
    if (type == 'line_blank') return const SizedBox(height: 8);
    if (type == 'blank_block') return const SizedBox(height: 16);
    if (type == 'big_blank_block') return const SizedBox(height: 36);
    if (type == 'big_big_blank_block') return const SizedBox(height: 72);
    if (type == 'footer') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        child: TextButton(
          onPressed: onLoadMore,
          child: Text(item.title.isEmpty ? '加载更多' : item.title),
        ),
      );
    }
    if (type == 'input') {
      return _HikerInput(item: item, onSubmit: (value) => onInput(item, value));
    }
    if (type == 'video' || type == 'x5_webview_single') {
      return _TapSurface(
        onTap: () => onOpen(item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                type == 'video' ? Icons.play_circle_outline : Icons.public,
                size: 36,
              ),
              const SizedBox(height: 6),
              Text(
                item.title.isEmpty
                    ? (type == 'video' ? '播放' : '打开网页')
                    : item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      );
    }
    if (type == 'long_text' || type == 'rich_text') {
      return _TapSurface(
        onTap: () => onOpen(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: SimpleHtmlText(
            data: item.content.isEmpty ? item.title : item.content,
            baseStyle: const TextStyle(fontSize: 16, height: 1.6),
          ),
        ),
      );
    }
    if (type.startsWith('pic_')) {
      return _PictureItem(item: item, type: type, onTap: () => onOpen(item));
    }
    if (type.startsWith('movie_')) {
      return _MovieItem(item: item, type: type, onTap: () => onOpen(item));
    }
    if (type.startsWith('icon_') || type == 'text_icon') {
      return _IconItem(item: item, type: type, onTap: () => onOpen(item));
    }
    if (type.startsWith('card_pic_')) {
      return _PictureItem(
        item: item,
        type: type,
        card: true,
        onTap: () => onOpen(item),
      );
    }
    if (type == 'avatar') {
      return _AvatarItem(item: item, onTap: () => onOpen(item));
    }
    return _TextItem(item: item, type: type, onTap: () => onOpen(item));
  }
}

class _TextItem extends StatelessWidget {
  const _TextItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = type == 'text_3' || type == 'text_4' || type == 'text_5';
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 10,
          vertical: compact ? 8 : 10,
        ),
        child: Column(
          crossAxisAlignment: type == 'text_center_1'
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            Text(
              item.title,
              maxLines: compact ? 2 : 3,
              overflow: TextOverflow.ellipsis,
              textAlign: type == 'text_center_1'
                  ? TextAlign.center
                  : TextAlign.start,
              style: TextStyle(
                fontSize: compact ? 13 : 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (item.desc.isNotEmpty && item.desc != '*') ...[
              const SizedBox(height: 3),
              Text(
                item.desc,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MovieItem extends StatelessWidget {
  const _MovieItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final horizontal =
        type == 'movie_1' ||
        type.contains('left_pic') ||
        type.contains('vertical_pic');
    final picture = _HikerImage(
      url: item.pic,
      width: horizontal ? 96 : double.infinity,
      height: horizontal ? 126 : null,
      aspectRatio: horizontal ? null : 3 / 4,
    );
    if (horizontal) {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(8), child: picture),
              const SizedBox(width: 10),
              Expanded(child: _MovieText(item: item)),
            ],
          ),
        ),
      );
    }
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(8), child: picture),
            const SizedBox(height: 6),
            _MovieText(item: item),
          ],
        ),
      ),
    );
  }
}

class _MovieText extends StatelessWidget {
  const _MovieText({required this.item});

  final HikerItem item;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        if (item.desc.isNotEmpty && item.desc != '*')
          Text(
            item.desc,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _PictureItem extends StatelessWidget {
  const _PictureItem({
    required this.item,
    required this.type,
    required this.onTap,
    this.card = false,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final square = type.contains('square');
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(card ? 6 : 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(card ? 10 : 6),
              child: _HikerImage(url: item.pic, aspectRatio: square ? 1 : 0.72),
            ),
            if (item.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IconItem extends StatelessWidget {
  const _IconItem({
    required this.item,
    required this.type,
    required this.onTap,
  });

  final HikerItem item;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final round = type.contains('round');
    final image = item.pic.isEmpty
        ? Icon(
            Icons.widgets_outlined,
            size: 30,
            color: Theme.of(context).colorScheme.primary,
          )
        : _HikerImage(url: item.pic, width: 36, height: 36);
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(round ? 30 : 8),
              child: image,
            ),
            const SizedBox(height: 5),
            Text(
              item.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvatarItem extends StatelessWidget {
  const _AvatarItem({required this.item, required this.onTap});

  final HikerItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundImage: item.pic.startsWith('http')
            ? NetworkImage(item.pic)
            : null,
        child: item.pic.startsWith('http')
            ? null
            : const Icon(Icons.person_outline),
      ),
      title: Text(item.title),
      subtitle: item.desc.isEmpty ? null : Text(item.desc),
    );
  }
}

class _TapSurface extends StatelessWidget {
  const _TapSurface({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onLongPress: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (context) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.copy),
                    title: const Text('复制链接'),
                    onTap: () async {
                      await Clipboard.setData(
                        ClipboardData(text: itemUrl(context)),
                      );
                      if (context.mounted) Navigator.pop(context);
                      SmartDialog.showToast('链接已复制');
                    },
                  ),
                ],
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  String itemUrl(BuildContext context) {
    final box = context.findAncestorWidgetOfExactType<_HikerGridItem>();
    return box?.item.url ?? '';
  }
}

class _HikerImage extends StatelessWidget {
  const _HikerImage({
    required this.url,
    this.width,
    this.height,
    this.aspectRatio,
  });

  final String url;
  final double? width;
  final double? height;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (url.isEmpty || url == '*') {
      image = ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Center(child: Icon(Icons.image_outlined)),
      );
    } else {
      final resolved = url.startsWith('//') ? 'https:$url' : url;
      image = Image.network(
        resolved,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Center(child: Icon(Icons.broken_image_outlined)),
        ),
      );
    }
    if (aspectRatio != null) {
      return AspectRatio(aspectRatio: aspectRatio!, child: image);
    }
    return image;
  }
}

class _ButtonGroup extends StatelessWidget {
  const _ButtonGroup({
    required this.items,
    required this.scroll,
    required this.onOpen,
  });

  final List<HikerItem> items;
  final bool scroll;
  final ValueChanged<HikerItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final item in items)
        Padding(
          padding: const EdgeInsets.all(3),
          child: OutlinedButton(
            onPressed: () => onOpen(item),
            child: Text(item.title),
          ),
        ),
    ];
    if (scroll) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: buttons),
      );
    }
    return Wrap(spacing: 4, runSpacing: 2, children: buttons);
  }
}

class _HikerInput extends StatefulWidget {
  const _HikerInput({required this.item, required this.onSubmit});

  final HikerItem item;
  final ValueChanged<String> onSubmit;

  @override
  State<_HikerInput> createState() => _HikerInputState();
}

class _HikerInputState extends State<_HikerInput> {
  late final TextEditingController controller = TextEditingController(
    text: widget.item.extra.raw['defaultValue']?.toString() ?? '',
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: widget.item.title.isEmpty ? '请输入' : widget.item.title,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: widget.onSubmit,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => widget.onSubmit(controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
