part of 'hiker_list_renderer.dart';

class _CardPairGroup extends StatelessWidget {
  const _CardPairGroup({
    super.key,
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          children: [
            Expanded(child: first),
            const SizedBox(height: 15),
            Expanded(child: second),
          ],
        ),
      ),
    );
  }
}

String _hikerImageReferer(HikerItem item) {
  final explicit = item.extra.referer.trim();
  final explicitUri = Uri.tryParse(explicit);
  if (explicitUri != null &&
      (explicitUri.scheme == 'http' || explicitUri.scheme == 'https') &&
      explicitUri.hasAuthority) {
    return explicit;
  }
  return '';
}

class _AvatarItem extends StatelessWidget {
  const _AvatarItem({
    required this.item,
    required this.index,
    required this.onTap,
  });

  final HikerItem item;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _TapSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            ClipOval(
              child: SizedBox(
                key: const ValueKey('hiker-avatar-image'),
                width: 28,
                height: 28,
                child: _HikerImage(
                  url: item.pic,
                  placeholderText: _hikerInitialFromTitle(item.title),
                  errorPlaceholderColor: HikerStyleTokens
                      .imageFailurePlaceholders[index.abs() % 6],
                  placeholderTextStyle: const TextStyle(
                    color: Color(0xFF666666),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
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
            if (item.desc.isNotEmpty) ...[
              const SizedBox(width: 10),
              HikerStyledText(
                item.desc,
                maxLines: 1,
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TapSurface extends StatelessWidget {
  const _TapSurface({
    required this.onTap,
    required this.child,
    this.filled = false,
    this.fillColor,
    this.cornerRadius,
  });

  final VoidCallback onTap;
  final Widget child;
  final bool filled;
  final Color? fillColor;
  final double? cornerRadius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = cornerRadius ?? (filled ? 10 : 0);
    return Material(
      color:
          fillColor ??
          (filled
              ? colors.surfaceContainerHighest.withValues(alpha: 0.22)
              : Colors.transparent),
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class HikerImageContext extends InheritedWidget {
  const HikerImageContext({
    super.key,
    required this.pageUrl,
    required this.userAgent,
    required super.child,
  });

  final String pageUrl;
  final String userAgent;

  static HikerImageContext? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<HikerImageContext>();
  }

  @override
  bool updateShouldNotify(HikerImageContext oldWidget) {
    return pageUrl != oldWidget.pageUrl || userAgent != oldWidget.userAgent;
  }
}

enum _HikerImagePlaceholder { tile, hikerLoadFailed }

class _HikerImage extends StatelessWidget {
  const _HikerImage({
    required this.url,
    this.width,
    this.height,
    this.aspectRatio,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.placeholder = _HikerImagePlaceholder.tile,
    this.placeholderText = '',
    this.placeholderTextStyle,
    this.errorPlaceholderColor,
    this.showErrorIcon = false,
    this.fallbackReferer = '',
  });

  final String url;
  final double? width;
  final double? height;
  final double? aspectRatio;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final _HikerImagePlaceholder placeholder;
  final String placeholderText;
  final TextStyle? placeholderTextStyle;
  final Color? errorPlaceholderColor;
  final bool showErrorIcon;
  final String fallbackReferer;

  @override
  Widget build(BuildContext context) {
    Widget image;
    final builtin = _HikerBuiltinImage.resolve(url);
    if (builtin != null) {
      image = builtin.build(context);
    } else if (url.isEmpty || url == '*') {
      image = _withImagePlaceholder(
        context,
        _imageErrorContent(context),
      );
    } else {
      final imageContext = HikerImageContext.maybeOf(context);
      final spec = HikerImageSpec.parse(
        url,
        fallbackReferer: fallbackReferer.trim().isEmpty
            ? imageContext?.pageUrl ?? ''
            : fallbackReferer,
        fallbackUserAgent: imageContext?.userAgent ?? '',
      );
      if (spec.url.startsWith('data:')) {
        final comma = spec.url.indexOf(',');
        final metadata = comma < 0
            ? ''
            : spec.url.substring(5, comma).toLowerCase();
        if (comma >= 0) {
          try {
            final bytes = metadata.contains(';base64')
                ? base64Decode(spec.url.substring(comma + 1))
                : utf8.encode(
                    Uri.decodeComponent(spec.url.substring(comma + 1)),
                  );
            image = Image.memory(
              bytes,
              width: width,
              height: height,
              fit: fit,
              alignment: alignment,
              frameBuilder: _withLoadingPlaceholder,
              errorBuilder: (_, _, _) => _imageError(context),
            );
          } on FormatException {
            image = _imageError(context);
          }
        } else {
          image = _imageError(context);
        }
      } else {
        final resolved = spec.url.startsWith('//')
            ? 'https:${spec.url}'
            : spec.url;
        final provider = HeaderNetworkImage(resolved, headers: spec.headers);
        image = Image(
          image: provider,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          frameBuilder: _withLoadingPlaceholder,
          errorBuilder: (_, error, _) {
            final host = Uri.tryParse(resolved)?.host ?? 'invalid';
            debugPrint('[Hiker][image] $host 加载失败: $error');
            return _imageError(context);
          },
        );
      }
      image = _withImagePlaceholder(context, image);
    }
    if (width != null || height != null) {
      image = SizedBox(width: width, height: height, child: image);
    }
    if (aspectRatio != null) {
      return AspectRatio(aspectRatio: aspectRatio!, child: image);
    }
    return image;
  }

  Widget _withImagePlaceholder(BuildContext context, Widget child) {
    final background = placeholder == _HikerImagePlaceholder.hikerLoadFailed
        ? SvgPicture.asset(
            'assets/hiker/icon_load_failed.svg',
            key: const ValueKey('hiker-icon-load-failed-placeholder'),
            fit: BoxFit.contain,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: HikerStyleTokens.imagePlaceholderFor(context),
              borderRadius: BorderRadius.circular(6),
            ),
          );
    return Stack(
      key: const ValueKey('hiker-image-placeholder'),
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: background),
        child,
      ],
    );
  }

  Widget _withLoadingPlaceholder(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (frame != null || placeholderText.isEmpty) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(child: _placeholderLabel()),
      ],
    );
  }

  Widget _placeholderLabel() {
    if (placeholderText.isEmpty) return const SizedBox.shrink();
    return Center(
      child: Text(
        placeholderText,
        maxLines: 1,
        style: placeholderTextStyle,
      ),
    );
  }

  Widget _imageError(BuildContext context) {
    if (errorPlaceholderColor != null) {
      return DecoratedBox(
        key: const ValueKey('hiker-image-error-background'),
        decoration: BoxDecoration(
          color: errorPlaceholderColor,
          borderRadius: BorderRadius.circular(6),
        ),
        child: _placeholderLabel(),
      );
    }
    if (placeholderText.isNotEmpty) return _placeholderLabel();
    return _imageErrorContent(context);
  }

  Widget _imageErrorContent(BuildContext context) {
    if (!showErrorIcon) return const SizedBox.shrink();
    return Center(
      child: Icon(
        Icons.image_outlined,
        size: 18,
        color: Theme.of(
          context,
        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }
}
