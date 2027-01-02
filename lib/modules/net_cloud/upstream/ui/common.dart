import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import '../core/json.dart';
import '../core/operation_progress.dart';
import '../data/http.dart';
import '../diagnostics/app_log.dart';
import '../domain/file_types.dart';
import '../domain/models.dart';
import '../download/mobile_data_download_guard.dart';
import '../app_services.dart';
import '../../services/net_cloud_visual_policy.dart';
import 'app_theme.dart';
import 'desktop_mouse_back.dart';
import 'operation_progress_view.dart';
export '../domain/file_types.dart';
export '../download/mobile_data_download_guard.dart'
    show DownloadConfirmationCancelled;
export 'app_theme.dart' show themeAccent, themeCompanion, themeOnAccent;

Color secondary(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;
Color fill(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerLow;
Color border(BuildContext context) =>
    Theme.of(context).colorScheme.outlineVariant;
Color backgroundSurface(
  BuildContext context, {
  Color? color,
  Color? fallback,
}) {
  final theme = Theme.of(context);
  final surface = color ?? theme.colorScheme.surface;
  if (!NetCloudVisualPolicy.wallpaperActive) return fallback ?? surface;
  if (fallback == Colors.transparent) return Colors.transparent;
  return surface.withValues(alpha: 0.86);
}

String formatBytes(num bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 2)} ${units[unit]}';
}

String formatDate(int stamp) {
  if (stamp <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(stamp);
  String two(int n) => '$n'.padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

String errorText(Object error) => error is AppException
    ? error.message
    : error is FileSystemException
    ? '文件读写失败，请检查目录权限和可用空间'
    : '操作失败，请稍后重试';

void message(BuildContext context, String text, {VoidCallback? onTap}) {
  if (!context.mounted) return;
  if (onTap == null) {
    SmartDialog.showToast(
      text,
      displayTime: const Duration(seconds: 2),
    );
    return;
  }
  SmartDialog.showToast(
    text,
    displayTime: const Duration(seconds: 4),
    consumeEvent: true,
    builder: (_) => _CloudActionToast(text: text, onTap: onTap),
  );
}

class _CloudActionToast extends StatelessWidget {
  const _CloudActionToast({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$text，点击查看',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {
            unawaited(SmartDialog.dismiss(status: SmartStatus.toast));
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(maxWidth: 520),
            margin: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 30,
            ),
            padding: const EdgeInsets.fromLTRB(15, 10, 14, 10),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: .94),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .12),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.checkmark_circle_fill,
                  size: 18,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  '查看',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool allowCloudAction(
  BuildContext context,
  CloudAccessControl control,
  CloudPlatform platform,
) {
  if (control.cloudEnabled(platform)) return true;
  message(context, '${platform.shortName}网盘暂时停用');
  return false;
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String action = '确定',
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: destructive
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  )
                : null,
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> askText(
  BuildContext context,
  String title, {
  String initial = '',
  String? hint,
  bool secret = false,
  bool numeric = false,
  int lines = 1,
  bool barrierDismissible = true,
}) => showDialog<String>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (_) => _TextDialog(
    title: title,
    initial: initial,
    hint: hint,
    secret: secret,
    numeric: numeric,
    lines: lines,
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.secret,
    required this.numeric,
    required this.lines,
  });

  final String title;
  final String initial;
  final String? hint;
  final bool secret;
  final bool numeric;
  final int lines;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 360,
      child: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: widget.secret,
        keyboardType: widget.numeric ? TextInputType.number : null,
        minLines: widget.lines > 1 ? widget.lines : null,
        maxLines: widget.lines > 1 ? widget.lines : 1,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('确定'),
      ),
    ],
  );
}

Future<T?> busy<T>(
  BuildContext context,
  Future<T> Function() action, {
  String label = '正在处理…',
  bool cancellable = true,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true),
      scope = RequestScope(),
      progress = OperationProgress();
  var cancelled = false;
  final operationClock = Stopwatch()..start();
  DiagnosticLog.event('ui.operation_start', fields: {'operation': label});
  late final DialogRoute<void> route;
  route = DialogRoute(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        constraints: const BoxConstraints(maxWidth: 400),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 360,
            maxHeight: MediaQuery.sizeOf(context).height * .55,
          ),
          child: SizedBox(
            width: 352,
            child: SingleChildScrollView(
              child: OperationProgressView(progress: progress, label: label),
            ),
          ),
        ),
        actions: [
          if (cancellable)
            TextButton(
              onPressed: () {
                cancelled = true;
                progress.close(cancelled: true);
                scope.cancel();
                navigator.removeRoute(route);
              },
              child: const Text('取消'),
            ),
        ],
      ),
    ),
  );
  unawaited(route.completed.then((_) => progress.dispose()));
  unawaited(navigator.push(route));
  try {
    final value = await scope.run(() => progress.run(action));
    return cancelled ? null : value;
  } on DownloadConfirmationCancelled {
    cancelled = true;
    progress.close(cancelled: true);
    return null;
  } catch (e, stack) {
    if (!cancelled) {
      DiagnosticLog.error(
        'ui.operation_failed',
        e,
        stack,
        fields: {'operation': label},
      );
    }
    if (!cancelled && context.mounted) message(context, errorText(e));
    return null;
  } finally {
    progress.close();
    DiagnosticLog.event(
      'ui.operation_end',
      fields: {
        'operation': label,
        'cancelled': cancelled,
        'elapsedMs': operationClock.elapsedMilliseconds,
      },
    );
    if (route.isActive) navigator.removeRoute(route);
  }
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.maxWidth = 1120,
    this.extendBodyUnderBottomSafeArea = false,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double? maxWidth;

  /// 是否让内容视口延伸到底部系统安全区下方。
  ///
  /// 仅用于由内部滚动列表自行处理尾部 padding 的页面；登录、验证码、
  /// 账号表单等非滚动页面必须保持默认 false，继续消费底部安全区。
  final bool extendBodyUnderBottomSafeArea;

  @override
  Widget build(BuildContext context) => DesktopMouseBack(
    child: Scaffold(
      backgroundColor: NetCloudVisualPolicy.wallpaperActive
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        backgroundColor: NetCloudVisualPolicy.wallpaperActive
            ? Colors.transparent
            : null,
        surfaceTintColor: Colors.transparent,
        title: Text(title),
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        bottom: !extendBodyUnderBottomSafeArea,
        child: maxWidth == null
            ? child
            : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth!),
                  child: child,
                ),
              ),
      ),
    ),
  );
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel(
    this.title,
    this.detail, {
    super.key,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String title;
  final String detail;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: secondary(context)),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: secondary(context)),
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 18), child: action),
        ],
      ),
    ),
  );
}

class FileGlyph extends StatelessWidget {
  const FileGlyph(
    this.name, {
    super.key,
    this.directory = false,
    this.size = 32,
  });

  final String name;
  final bool directory;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kind = fileKind(name, directory: directory);
    final (icon, color) = switch (kind) {
      FileKind.folder => (CupertinoIcons.folder_fill, const Color(0xffffbe3d)),
      FileKind.android => (Icons.android, const Color(0xff3ddc84)),
      FileKind.image => (CupertinoIcons.photo, const Color(0xffaf52de)),
      FileKind.video => (CupertinoIcons.play_rectangle, themeAccent(context)),
      FileKind.audio => (CupertinoIcons.music_note_2, const Color(0xfff06c96)),
      FileKind.archive => (CupertinoIcons.archivebox, const Color(0xffc29756)),
      FileKind.pdf => (CupertinoIcons.doc_richtext, const Color(0xffff5a55)),
      _ => (CupertinoIcons.doc_text, const Color(0xff8e8e93)),
    };
    return Icon(icon, color: color, size: size);
  }
}

class PlatformMark extends StatelessWidget {
  const PlatformMark({super.key, this.platform, this.icon, this.size = 40});

  final CloudPlatform? platform;
  final String? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = icon ?? platform?.icon;
    if (name == null) {
      return Icon(CupertinoIcons.link, size: size, color: themeAccent(context));
    }
    if (name == 'webdav') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: fill(context),
          borderRadius: BorderRadius.circular(size * .2),
        ),
        child: Icon(
          Icons.dns_outlined,
          size: size * .65,
          color: themeAccent(context),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .2),
      child: Image.asset(
        'lib/modules/net_cloud/assets/platforms/$name.${name == '123' ? 'webp' : 'png'}',
        width: size,
        height: size,
        fit: BoxFit.contain,
      ),
    );
  }
}
