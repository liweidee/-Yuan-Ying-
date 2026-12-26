part of 'hiker_list_renderer.dart';

class _IconItem extends StatelessWidget {
  const _IconItem({
    required this.item,
    required this.type,
    required this.index,
    required this.onTap,
    this.dense = false,
  });

  final HikerItem item;
  final String type;
  final int index;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    if (type == 'icon_1_search') {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Container(
          key: const ValueKey('hiker-icon-search-shell'),
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: HikerStyleTokens.text, width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Stack(
                children: [
                  if (item.pic.isNotEmpty)
                    Positioned(
                      left: 10,
                      top: 10,
                      width: 24,
                      height: 24,
                      child: ClipOval(child: _HikerImage(url: item.pic)),
                    ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48),
                      child: Center(
                        child: HikerStyledText(
                          item.raw['hideSearchPlaceholder'] == true
                              ? ''
                              : item.title.isEmpty
                              ? '搜索'
                              : item.title,
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: HikerStyleTokens.text,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    right: 10,
                    top: 0,
                    bottom: 0,
                    width: 28,
                    child: Center(child: _HikerScanIcon()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (type == 'icon_1_left_pic') {
      return _TapSurface(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 11),
          child: Row(
            children: [
              const SizedBox(width: 10),
              SizedBox(
                width: 60,
                height: 60,
                child: _HikerImage(url: item.pic),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HikerStyledText(
                        item.title,
                        maxLines: 2,
                        style: const TextStyle(fontSize: 16),
                      ),
                      if (item.desc.isNotEmpty &&
                          item.desc != '*' &&
                          item.desc != 'null') ...[
                        const SizedBox(height: 10),
                        HikerStyledText(
                          item.desc,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final inline = const {
      'icon_2',
      'icon_2_round',
      'icon_small_3',
      'icon_3_fill',
      'icon_3_round_fill',
    }.contains(type);
    final round = type.contains('round');
    final circle = type == 'icon_5' || round;
    final imageSize = dense
        ? 20.0
        : type == 'icon_4_card'
        ? 44.0
        : type == 'icon_4' || type == 'icon_round_4'
        ? 42.0
        : type == 'icon_small_4' || type == 'icon_round_small_4'
        ? 32.0
        : type == 'icon_3_fill' || type == 'icon_3_round_fill'
        ? 24.0
        : type == 'icon_small_3'
        ? 28.0
        : type == 'icon_2_round'
        ? 32.0
        : type.startsWith('icon_2')
        ? 28.0
        : 32.0;
    final usesLoadFailedIcon = const {
      'icon_2',
      'icon_2_round',
      'icon_3_fill',
      'icon_3_round_fill',
    }.contains(type);
    final showsInitial = const {
      'icon_4',
      'icon_round_4',
      'icon_small_4',
      'icon_round_small_4',
      'icon_4_card',
      'icon_5',
      'icon_5_no_crop',
    }.contains(type);
    final initial = showsInitial ? _hikerInitialFromTitle(item.title) : '';
    final errorPlaceholderColor = showsInitial
        ? HikerStyleTokens.imageFailurePlaceholders[index.abs() % 6]
        : null;
    final image = item.pic.isEmpty
        ? showsInitial
              ? _HikerImage(
                  url: '',
                  placeholderText: initial,
                  placeholderTextStyle: type == 'icon_4_card'
                      ? const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        )
                      : const TextStyle(
                          color: Color(0xFF666666),
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                  errorPlaceholderColor: errorPlaceholderColor,
                )
              : usesLoadFailedIcon
              ? const _HikerImage(
                  url: '',
                  placeholder: _HikerImagePlaceholder.hikerLoadFailed,
                )
              : const SizedBox.shrink()
        : _HikerImage(
            url: item.pic,
            width: imageSize,
            height: imageSize,
            fit: type == 'icon_5_no_crop' ? BoxFit.contain : BoxFit.cover,
            placeholder: usesLoadFailedIcon
                ? _HikerImagePlaceholder.hikerLoadFailed
                : _HikerImagePlaceholder.tile,
            placeholderText: initial,
            errorPlaceholderColor: errorPlaceholderColor,
            placeholderTextStyle: type == 'icon_4_card'
                ? const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  )
                : const TextStyle(
                    color: Color(0xFF666666),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
          );
    final roundedImage = ClipRRect(
      borderRadius: BorderRadius.circular(circle ? 100 : 6),
      child: image,
    );
    if (inline) {
      final iconTwo = type.startsWith('icon_2');
      final fill = type.contains('fill');
      final smallThree = type == 'icon_small_3';
      return _TapSurface(
        onTap: onTap,
        filled: const {
          'icon_2',
          'icon_2_round',
          'icon_3_fill',
          'icon_3_round_fill',
          'icon_4_card',
        }.contains(type),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: iconTwo
                ? 60
                : fill
                ? 44
                : 32,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: iconTwo ? 2 : 0),
            child: Row(
              children: [
                if (iconTwo) const SizedBox(width: 5),
                if (fill) const SizedBox(width: 8),
                SizedBox.square(
                  dimension: imageSize,
                  child: roundedImage,
                ),
                SizedBox(
                  width: smallThree
                      ? 6
                      : iconTwo
                      ? 10
                      : 5,
                ),
                Expanded(
                  child: HikerStyledText(
                    item.title,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      color: fill
                          ? Theme.of(context).colorScheme.onSurface
                          : null,
                    ),
                  ),
                ),
                if (iconTwo) const SizedBox(width: 5),
              ],
            ),
          ),
        ),
      );
    }
    return _TapSurface(
      onTap: onTap,
      // 883 的 icon_4_card 只给图标本身加圆角，不给整格铺卡片底色。
      filled: false,
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(circle ? 100 : 8),
              child: SizedBox.square(
                dimension: imageSize,
                child: image,
              ),
            ),
            const SizedBox(height: 10),
            HikerStyledText(
              item.title,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _HikerScanIcon extends StatelessWidget {
  const _HikerScanIcon();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.square(
      key: ValueKey('hiker-icon-search-scan'),
      dimension: 20,
      child: CustomPaint(painter: _HikerScanPainter()),
    );
  }
}

class _HikerScanPainter extends CustomPainter {
  const _HikerScanPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = HikerStyleTokens.text
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const inset = 2.0;
    const arm = 5.0;
    final right = size.width - inset;
    final bottom = size.height - inset;
    final path = Path()
      ..moveTo(inset, inset + arm)
      ..lineTo(inset, inset)
      ..lineTo(inset + arm, inset)
      ..moveTo(right - arm, inset)
      ..lineTo(right, inset)
      ..lineTo(right, inset + arm)
      ..moveTo(inset, bottom - arm)
      ..lineTo(inset, bottom)
      ..lineTo(inset + arm, bottom)
      ..moveTo(right - arm, bottom)
      ..lineTo(right, bottom)
      ..lineTo(right, bottom - arm);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HikerScanPainter oldDelegate) => false;
}

class _TextIconItem extends StatelessWidget {
  const _TextIconItem({required this.item, required this.onTap});

  final HikerItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: HikerStyledText(
                item.title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 28,
              height: 28,
              child: item.pic.isEmpty
                  ? Icon(
                      Icons.chevron_right,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    )
                  : _HikerImage(url: item.pic),
            ),
          ],
        ),
      ),
    );
  }
}

class _HikerBuiltinImage {
  const _HikerBuiltinImage._(this.name);

  static const _svgIcons = <String, String>{
    'menu_back2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <path fill="#222222" d="M467.39,96.77L142.57,383.32a68.27,68.27 0,0 0,-23.11 51.2V887.47a68.27,68.27 0,0 0,68.27 68.27h648.53a68.27,68.27 0,0 0,68.27 -68.27V434.47a68.27,68.27 0,0 0,-23.02 -51.11L557.79,96.84a68.27,68.27 0,0 0,-90.4 -0.09zM187.73,434.52L512.55,147.93 836.27,434.47V887.47H187.73V434.52z"/>
  <path fill="#00b386" d="M546.13,597.33v221.87h-68.27V597.33a34.13,34.13 0,1 1,68.27 0z"/>
</svg>''',
    'menu_rules2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <path fill="#222222" d="M119.5,41.3l0,-0.2c-0.2,-2.3 -3.1,-9.7 -10.3,-27.3c-1.3,-3.2 -4.4,-5.3 -7.9,-5.3H26.9c-3.4,0 -6.5,2.1 -7.9,5.2L15,23.6c-4.6,11.2 -6.4,16.2 -6.4,17.8c0,7.1 3.1,13.7 8.2,18.3v51.3l0,0.4c0.2,4.5 4,8.1 8.5,8.1h77.5l0.4,0c4.5,-0.2 8.1,-4 8.1,-8.5V59.6C116.4,55 119.5,48.4 119.5,41.3zM17.3,41.1l0.2,-0.6c0.3,-0.9 0.8,-2.1 1.3,-3.6l1.2,-3.1c1.7,-4.2 4,-9.8 6.9,-16.8l0,0h74.3l2.9,7.1c1.9,4.7 3.4,8.5 4.5,11.4l0.7,1.9c0.2,0.6 0.4,1.1 0.6,1.6l0.6,1.6l0.3,0.9c-0.1,4.9 -2.4,9.4 -6.2,12.4c-0.1,0.1 -0.3,0.2 -0.4,0.3c-0.6,0.4 -1.1,0.8 -1.8,1.1c-2.1,1.2 -4.7,1.8 -7.7,1.8c-4.7,0 -9.2,-2.1 -12.2,-5.7c-1.5,-1.8 -4.2,-2 -6,-0.5c-0.2,0.2 -0.4,0.3 -0.5,0.5c-3,3.6 -7.4,5.7 -12.1,5.7c-4.7,0 -9.1,-2.1 -12.1,-5.7c-1.5,-1.8 -4.2,-2 -6,-0.5c-0.1,0.1 -0.2,0.2 -0.3,0.3l-0.2,0.3c-3,3.6 -7.5,5.7 -12.2,5.7c-2.9,0 -5.4,-0.6 -7.5,-1.7l-0.5,-0.3c-0.3,-0.2 -0.7,-0.4 -1,-0.6c-0.3,-0.3 -0.7,-0.6 -1.1,-0.8c-3.6,-2.9 -5.7,-7.2 -5.9,-11.8l0,-0.2L17.3,41.1zM25.3,110.9V64.6c2.4,0.8 5.1,1.2 7.9,1.2l0.8,0c5.2,-0.2 10.2,-2 14.3,-5.2l0.5,-0.4l0.4,0.4c4.3,3.3 9.5,5.1 15,5.2l0.7,0c5.2,-0.2 10.1,-2 14.2,-5.2l0.4,-0.3l0.5,0.4c4.3,3.3 9.6,5.2 15.1,5.1c2.8,0 5.4,-0.4 7.8,-1.2v46.4H25.3z"/>
  <path fill="#00b386" d="M68.3,81.1v21.3h-8.5V81.1c0,-2.4 1.9,-4.3 4.3,-4.3C66.4,76.8 68.3,78.7 68.3,81.1C68.3,81.1 68.3,81.1 68.3,81.1z"/>
</svg>''',
    'menu_backup2': '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <path fill="#515151" d="M476.72,112.5L121.63,279.83a68.27,68.27 0,0 0,1.69 124.28l355.09,155.65a68.27,68.27 0,0 0,54.82 0l355.09,-155.7a68.27,68.27 0,0 0,1.67 -124.28l-355.09,-167.25a68.27,68.27 0,0 0,-58.2 0zM150.73,341.57l355.09,-167.3 355.07,167.25 -355.09,155.7 -355.07,-155.65zM860.84,685.35a34.13,34.13 0,0 1,28.96 61.78l-2.41,1.13 -368.81,155.68a34.13,34.13 0,0 1,-23.67 1.08l-2.87,-1.08 -368.79,-155.65a34.13,34.13 0,0 1,24.06 -63.83l2.49,0.94 355.5,150.05 355.53,-150.1z"/>
  <path fill="#00b386" d="M853.33,512l-341.49,153.63L170.67,512.34v55.21c0,13.47 7.75,25.65 19.71,30.92l286.19,126.98a78.8,78.8 0,0 0,35.28 8.4c12.05,0 24.08,-2.8 35.29,-8.4l286.5,-127.25A33.74,33.74 0,0 0,853.33 567.28V512z"/>
</svg>''',
  };

  static const _photoAssets = <String, String>{
    'home_bg': 'assets/images/bg/01.webp',
    'card_bg': 'assets/images/bg/02.webp',
    'home_pic1': 'assets/images/bg/03.webp',
    'home_pic2': 'assets/images/bg/04.webp',
    'home_pic3': 'assets/images/bg/05.webp',
    'home_pic4': 'assets/images/bg/06.webp',
    'home_late': 'assets/images/bg/07.webp',
    'test_pic': 'assets/images/bg/08.webp',
  };

  static const _svgAssets = <String, String>{
    'icon_load_failed': 'assets/hiker/icon_load_failed.svg',
  };

  static const _icons = <String, IconData>{
    'account': Icons.account_circle_outlined,
    'bookmark': Icons.bookmark_border_rounded,
    'bookmark2': Icons.bookmarks_outlined,
    'collection': Icons.favorite_border_rounded,
    'code': Icons.code_rounded,
    'down': Icons.keyboard_arrow_down_rounded,
    'down5': Icons.keyboard_arrow_down_rounded,
    'download': Icons.download_rounded,
    'edit': Icons.edit_outlined,
    'file': Icons.insert_drive_file_outlined,
    'fodler': Icons.folder_outlined,
    'folder': Icons.folder_outlined,
    'fire': Icons.local_fire_department_rounded,
    'history': Icons.history_rounded,
    'history2': Icons.history_rounded,
    'home': Icons.home_outlined,
    'home_home': Icons.home_outlined,
    'hot': Icons.local_fire_department_rounded,
    'left5': Icons.chevron_left_rounded,
    'left6': Icons.chevron_left_rounded,
    'music': Icons.music_note_rounded,
    'music3': Icons.music_note_rounded,
    'menu_back2': Icons.home_outlined,
    'menu_rules2': Icons.inventory_2_outlined,
    'menu_backup2': Icons.layers_outlined,
    'right5': Icons.chevron_right_rounded,
    'right6': Icons.chevron_right_rounded,
    'rule_type_all': Icons.apps_rounded,
    'rule_type_live': Icons.live_tv_rounded,
    'search': Icons.search_rounded,
    'search5': Icons.search_rounded,
    'search6': Icons.search_rounded,
    'setting': Icons.settings_outlined,
    'share': Icons.share_outlined,
    'share5': Icons.share_outlined,
    'top': Icons.keyboard_arrow_up_rounded,
    'up': Icons.keyboard_arrow_up_rounded,
    'video': Icons.play_circle_outline_rounded,
    'video2': Icons.play_circle_outline_rounded,
  };

  final String name;

  static _HikerBuiltinImage? resolve(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'hiker' ||
        (uri.host != 'images' && uri.host != 'image')) {
      return null;
    }
    final name = uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return name.isEmpty ? null : _HikerBuiltinImage._(name);
  }

  Widget build(BuildContext context) {
    final catalogAsset = HikerBuiltinImageCatalog.assets[name];
    if (catalogAsset != null) {
      if (catalogAsset.endsWith('.svg')) {
        return SizedBox.square(
          key: ValueKey('hiker-builtin-image-$name'),
          dimension: 36,
          child: SvgPicture.asset(
            catalogAsset,
            key: ValueKey('hiker-builtin-svg-$name'),
            fit: BoxFit.contain,
          ),
        );
      }
      return _HikerBuiltinAssetImage(
        key: ValueKey('hiker-builtin-image-$name'),
        name: name,
        asset: catalogAsset,
        fit: BoxFit.cover,
      );
    }
    if (name == 'placeholder') {
      return const SizedBox.shrink(
        key: ValueKey('hiker-builtin-image-placeholder'),
      );
    }
    final photo = _photoAssets[name];
    if (photo != null) {
      return _HikerBuiltinAssetImage(
        key: ValueKey('hiker-builtin-image-$name'),
        name: name,
        asset: photo,
        fit: BoxFit.cover,
      );
    }
    final asset = _svgAssets[name];
    if (asset != null) {
      return SizedBox.square(
        key: ValueKey('hiker-builtin-image-$name'),
        dimension: 36,
        child: SvgPicture.asset(
          asset,
          key: ValueKey('hiker-builtin-svg-$name'),
          fit: BoxFit.contain,
        ),
      );
    }
    final svg = _svgIcons[name];
    if (svg != null) {
      return SizedBox.square(
        key: ValueKey('hiker-builtin-image-$name'),
        dimension: 22,
        child: SvgPicture.string(svg, fit: BoxFit.contain),
      );
    }
    return _icon(context);
  }

  Widget _icon(BuildContext context) {
    final icon = _icons[name] ?? _iconByName(name);
    return SizedBox.square(
      key: ValueKey('hiker-builtin-image-$name'),
      dimension: 22,
      child: Center(
        child: Icon(icon, color: HikerStyleTokens.text, size: 22),
      ),
    );
  }

  static IconData _iconByName(String value) {
    final name = value.toLowerCase();
    if (name.contains('search')) return Icons.search_rounded;
    if (name.contains('right')) return Icons.chevron_right_rounded;
    if (name.contains('left')) return Icons.chevron_left_rounded;
    if (name.contains('down')) return Icons.keyboard_arrow_down_rounded;
    if (name.contains('up') || name.contains('top')) {
      return Icons.keyboard_arrow_up_rounded;
    }
    if (name.contains('setting')) return Icons.settings_outlined;
    if (name.contains('folder') || name.contains('fodler')) {
      return Icons.folder_outlined;
    }
    if (name.contains('backup')) return Icons.layers_outlined;
    if (name.contains('back')) return Icons.home_outlined;
    if (name.contains('rules') || name.contains('rule')) {
      return Icons.inventory_2_outlined;
    }
    if (name.contains('file')) return Icons.insert_drive_file_outlined;
    if (name.contains('music')) return Icons.music_note_rounded;
    if (name.contains('video') || name.contains('play')) {
      return Icons.play_circle_outline_rounded;
    }
    if (name.contains('download')) return Icons.download_rounded;
    if (name.contains('code')) return Icons.code_rounded;
    return Icons.widgets_outlined;
  }
}

/// 本地资源图片专用加载器。
///
/// Flutter 会把资源解码阶段的异步错误保留在 ImageCache.pendingImages 中；
/// 后续相同资源会继续拿到已经失败的 completer，直到进程重启。这里只淘汰
/// 当前失败资源，并用有限次数退避重试，不清理其他正常图片的缓存。
class _HikerBuiltinAssetImage extends StatefulWidget {
  const _HikerBuiltinAssetImage({
    super.key,
    required this.name,
    required this.asset,
    required this.fit,
  });

  final String name;
  final String asset;
  final BoxFit fit;

  @override
  State<_HikerBuiltinAssetImage> createState() =>
      _HikerBuiltinAssetImageState();
}

class _HikerBuiltinAssetImageState extends State<_HikerBuiltinAssetImage> {
  static const _retryDelays = <Duration>[
    Duration(milliseconds: 80),
    Duration(milliseconds: 240),
    Duration(milliseconds: 600),
  ];

  late AssetImage _provider;
  late ImageConfiguration _configuration;
  Timer? _retryTimer;
  int _attempt = 0;
  int _generation = 0;
  bool _retryPending = false;

  @override
  void initState() {
    super.initState();
    _provider = AssetImage(widget.asset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configuration = createLocalImageConfiguration(context);
  }

  @override
  void didUpdateWidget(covariant _HikerBuiltinAssetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset == widget.asset) return;
    _cancelRetry();
    _provider = AssetImage(widget.asset);
    _attempt = 0;
    _generation++;
  }

  @override
  void dispose() {
    _cancelRetry();
    _generation++;
    super.dispose();
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryPending = false;
  }

  void _scheduleRetry() {
    if (_retryPending || _attempt >= _retryDelays.length) return;
    _retryPending = true;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || !_retryPending) return;
      _retryTimer = Timer(_retryDelays[_attempt], () {
        _retryFailedAsset(generation);
      });
    });
  }

  Future<void> _retryFailedAsset(int generation) async {
    if (!mounted || generation != _generation || !_retryPending) return;
    final failedProvider = _provider;
    await failedProvider.evict(configuration: _configuration);
    if (!mounted || generation != _generation || !_retryPending) return;
    setState(() {
      _retryTimer = null;
      _retryPending = false;
      _attempt++;
      _provider = AssetImage(widget.asset);
    });
  }

  Widget _handleError(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    if (_attempt >= _retryDelays.length) {
      return _HikerBuiltinImageUnavailable(
        key: ValueKey('hiker-builtin-image-${widget.name}-unavailable'),
      );
    }
    _scheduleRetry();
    return SizedBox.shrink(
      key: ValueKey('hiker-builtin-image-${widget.name}-retrying'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      key: ValueKey(
        'hiker-builtin-image-${widget.name}-request-$_attempt',
      ),
      image: _provider,
      fit: widget.fit,
      errorBuilder: _handleError,
    );
  }
}

/// 有限重试全部失败后的明确提示；正常加载永远不会显示。
///
/// 大图区域使用低饱和灰底和文字，避免白色标题在空白背景上消失；
/// 小图标仍只显示简洁的损坏图片图标，不改变原有占位尺寸。
class _HikerBuiltinImageUnavailable extends StatelessWidget {
  const _HikerBuiltinImageUnavailable({super.key});

  static const _panelColor = Color(0xFF5F6368);
  static const _foregroundColor = Color(0xE6FFFFFF);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showPanel =
            constraints.hasBoundedWidth &&
            constraints.hasBoundedHeight &&
            constraints.maxWidth >= 112 &&
            constraints.maxHeight >= 56;
        if (!showPanel) {
          return Semantics(
            image: true,
            label: '图片暂不可用',
            child: const SizedBox.square(
              dimension: 22,
              child: Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  size: 18,
                  color: Color(0x995F6368),
                ),
              ),
            ),
          );
        }
        return Semantics(
          image: true,
          label: '图片暂不可用',
          child: const ColoredBox(
            color: _panelColor,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 17,
                    color: _foregroundColor,
                  ),
                  SizedBox(width: 6),
                  Text(
                    '图片暂不可用',
                    maxLines: 1,
                    style: TextStyle(
                      color: _foregroundColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _hikerInitialFromTitle(String value) {
  final text = hikerPlainText(value).trim();
  if (text.isEmpty) return '';
  final first = String.fromCharCode(text.runes.first);
  try {
    final bytes = const GbkCodec(allowInvalid: true).encode(first);
    if (bytes.length == 2) {
      int signedByte(int byte) => byte >= 128 ? byte - 256 : byte;
      final code =
          ((signedByte(bytes[0]) + 256) * 256 + (signedByte(bytes[1]) + 256)) -
          65536;
      for (final entry in _hikerPinyinInitialBounds.reversed) {
        if (code >= entry.$1) return entry.$2;
      }
    }
  } catch (_) {
    // Non-GBK characters fall back to the original first character.
  }
  return first.toUpperCase();
}

// PinyinUtil.java 中 pyvalue/pystr 按首字母分组后的边界表。
const _hikerPinyinInitialBounds = <(int, String)>[
  (-20319, 'A'),
  (-20283, 'B'),
  (-19775, 'C'),
  (-19218, 'D'),
  (-18710, 'E'),
  (-18526, 'F'),
  (-18239, 'G'),
  (-17922, 'H'),
  (-17417, 'J'),
  (-16474, 'K'),
  (-16212, 'L'),
  (-15640, 'M'),
  (-15165, 'N'),
  (-14922, 'O'),
  (-14914, 'P'),
  (-14630, 'Q'),
  (-14149, 'R'),
  (-14090, 'S'),
  (-13318, 'T'),
  (-12838, 'W'),
  (-12556, 'X'),
  (-11847, 'Y'),
  (-11055, 'Z'),
];
