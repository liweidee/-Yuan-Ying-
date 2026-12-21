import 'package:flutter/material.dart';
import 'package:yuanying/modules/hiker/services/hiker_builtin_image_catalog.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_network_image.dart';

/// 规则库、顶部小程序 Tab 与收藏/历史卡片共用的小程序图标。
class HikerRuleIcon extends StatelessWidget {
  const HikerRuleIcon({
    super.key,
    required this.icon,
    this.size = 42,
  });

  final String icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final value = icon.trim();
    final radius = BorderRadius.circular(size * 0.24);
    Widget fallback({Color? color}) {
      final foreground = color ?? colors.primary;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: foreground.withValues(alpha: 0.14),
          borderRadius: radius,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            Icons.extension_rounded,
            color: foreground,
            size: size * 0.55,
          ),
        ),
      );
    }

    if (value.startsWith('#')) {
      final color = _parseColor(value);
      if (color != null) return fallback(color: color);
    }

    final loadableFile =
        value.startsWith('hiker://files/') || value.startsWith('file://');
    if (value.startsWith('http://') ||
        value.startsWith('https://') ||
        loadableFile) {
      return SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: radius,
          child: HikerNetworkImage(
            url: value,
            width: size,
            height: size,
            fit: BoxFit.cover,
            loadingBuilder: (_) => fallback(),
            errorBuilder: (_) => fallback(),
          ),
        ),
      );
    }

    final builtinName = _builtinName(value);
    final asset = builtinName == null
        ? null
        : HikerBuiltinImageCatalog.assets[builtinName];
    if (asset != null) {
      return ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        ),
      );
    }
    return fallback();
  }

  static String? _builtinName(String value) {
    if (value.isEmpty) return null;
    if (value.startsWith('hiker://images/')) {
      return value.substring('hiker://images/'.length).split('?').first;
    }
    if (!value.contains('://') && !value.contains('/')) return value;
    return null;
  }

  static Color? _parseColor(String value) {
    final hex = value.replaceFirst('#', '');
    if (hex.length != 6 && hex.length != 8) return null;
    final parsed = int.tryParse(
      hex.length == 6 ? 'ff$hex' : hex,
      radix: 16,
    );
    return parsed == null ? null : Color(parsed);
  }
}
