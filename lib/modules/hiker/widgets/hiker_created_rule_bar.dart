import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';

/// 新增或导入完成后的非模态底部结果条。
class HikerCreatedRuleBar extends StatelessWidget {
  const HikerCreatedRuleBar({
    super.key,
    required this.message,
    this.subtitle = '已加入小程序列表',
    this.actionLabel = '打开',
    required this.onIgnore,
    required this.onOpen,
  });

  factory HikerCreatedRuleBar.created({
    Key? key,
    required String ruleTitle,
    required VoidCallback onIgnore,
    required VoidCallback onOpen,
  }) {
    final title = ruleTitle.trim().isEmpty ? '新小程序' : ruleTitle.trim();
    return HikerCreatedRuleBar(
      key: key,
      message: '已新增“$title”',
      onIgnore: onIgnore,
      onOpen: onOpen,
    );
  }

  static const Duration visibleDuration = Duration(seconds: 6);
  static const double maxWidth = 440;
  static const double horizontalMargin = 12;

  final String message;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onIgnore;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      container: true,
      label: '$message，$subtitle',
      child: Material(
        key: const ValueKey('hiker-created-rule-bar'),
        color: colors.surface,
        elevation: 10,
        shadowColor: colors.shadow.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? 0.42 : 0.24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colors.primary.withValues(alpha: 0.2),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 7, 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_rounded,
                  size: 19,
                  color: colors.onPrimary,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 10.5,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                key: const ValueKey('hiker-created-rule-open'),
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: colors.onPrimary,
                  backgroundColor: colors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(actionLabel),
              ),
              IconButton(
                key: const ValueKey('hiker-created-rule-ignore'),
                onPressed: onIgnore,
                tooltip: '关闭',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 36,
                ),
                iconSize: 17,
                color: colors.onSurfaceVariant,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

abstract final class HikerCreatedRuleBarLayout {
  static const double desktopBottomGap = 12;
  static const double barBottomGap = 8;

  static double bottomInset(
    BuildContext context, {
    bool? usesMobileBottomNavigation,
  }) {
    final media = MediaQuery.of(context);
    final main = Get.isRegistered<MainController>()
        ? Get.find<MainController>()
        : null;
    final mobileNav =
        usesMobileBottomNavigation ??
        (main == null
            ? media.padding.bottom > media.viewPadding.bottom
            : main.useBottomNav.value);
    return resolveBottomInset(
      bodyBottomPadding: media.padding.bottom,
      systemBottomPadding: media.viewPadding.bottom,
      usesMobileBottomNavigation: mobileNav,
    );
  }

  static double resolveBottomInset({
    required double bodyBottomPadding,
    required double systemBottomPadding,
    required bool usesMobileBottomNavigation,
  }) {
    if (usesMobileBottomNavigation) {
      return math.max(bodyBottomPadding, systemBottomPadding) + barBottomGap;
    }
    return systemBottomPadding + desktopBottomGap;
  }
}
