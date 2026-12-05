import 'dart:async';

import 'package:flutter/services.dart' show TextEditingValue;
import 'package:flutter/widgets.dart'
    show EditableTextState, FocusManager, SelectionChangedCause, TextSelection;
import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/push/models/phone_push_command.dart';
import 'package:yuanying/modules/push/models/push_route_plan.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_config.dart';
import 'package:yuanying/modules/push/services/phone_push_pending_live_config.dart';
import 'package:yuanying/modules/push/services/push_route_executor.dart';
import 'package:yuanying/modules/push/services/push_route_planner.dart';
import 'package:yuanying/services/magnet/magnet_models.dart';
import 'package:yuanying/services/magnet/magnet_plugin_gate.dart';
import 'package:yuanying/services/search_filter_service.dart';
import 'package:yuanying/t4/services/source_manager.dart';

class PhonePushResult {
  const PhonePushResult({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  const PhonePushResult.ok([this.message = '已发送到源影'])
    : statusCode = 200,
      code = 'ok';

  const PhonePushResult.badRequest(this.code, this.message) : statusCode = 400;

  const PhonePushResult.conflict(this.code, this.message) : statusCode = 409;

  const PhonePushResult.unprocessable(this.code, this.message)
    : statusCode = 422;

  const PhonePushResult.unavailable(this.code, this.message) : statusCode = 503;

  final int statusCode;
  final String code;
  final String message;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// 手机推送的主 isolate UI 出口。
///
/// HTTP 服务只负责解析请求；所有校验、路由和输入框写入都在这里串行执行，
/// 避免多次推送同时导航，也避免服务层直接依赖 Get、FocusManager 等 UI API。
class PhonePushInbox {
  PhonePushInbox._();

  static final PhonePushInbox instance = PhonePushInbox._();

  final PushRouteExecutor _executor = const PushRouteExecutor();
  Future<void> _tail = Future<void>.value();
  int _sequence = 0;

  Future<PhonePushResult> handle(PhonePushCommand command) {
    final completer = Completer<PhonePushResult>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await _handle(command));
      } catch (error) {
        completer.complete(
          PhonePushResult.unavailable('dispatch_failed', '本机处理失败：$error'),
        );
      }
    });
    return completer.future;
  }

  Future<PhonePushResult> _handle(PhonePushCommand command) async {
    return switch (command.action) {
      PhonePushActionKind.push => _handlePush(command),
      PhonePushActionKind.search => _handleSearch(command),
      PhonePushActionKind.setting => _handleSetting(command),
      PhonePushActionKind.live => _handleLive(command),
      PhonePushActionKind.input => _handleInput(command),
    };
  }

  Future<PhonePushResult> _handlePush(PhonePushCommand command) async {
    final isMagnet = MagnetUri.isMagnet(command.content);
    if (isMagnet &&
        (command.mode == PhonePushMode.auto ||
            command.mode == PhonePushMode.magnet)) {
      final availability = MagnetPluginGate.check();
      if (availability.state == MagnetPluginState.unsupportedPlatform) {
        return const PhonePushResult.unprocessable(
          'magnet_unsupported',
          '本机磁力播放仅支持 Android',
        );
      }
      if (!await MagnetPluginGate.ensureReady()) {
        return const PhonePushResult.unprocessable(
          'magnet_not_ready',
          '磁力插件尚未就绪',
        );
      }
    }

    final tag = _nextTag('phone_push');
    final planResult = PushRoutePlanner.planPlayback(
      rawContent: command.content,
      mode: command.mode,
      controllerTag: tag,
      pushAgentSite: _findPushAgent(),
      allowLocalFile: false,
    );
    if (!planResult.isSuccess) {
      final code = planResult.errorCode ?? 'invalid_push';
      final message = planResult.errorMessage ?? '推送内容无效';
      if (code == 'push_agent_missing' ||
          code == 'push_agent_invalid' ||
          code == 'magnet_unsupported' ||
          code == 'magnet_not_ready') {
        return PhonePushResult.unprocessable(code, message);
      }
      return PhonePushResult.badRequest(code, message);
    }

    if (Get.key.currentState == null) {
      return const PhonePushResult.unavailable(
        'navigator_unavailable',
        '源影界面尚未就绪',
      );
    }
    final dispatched = await _executor.execute(planResult.plan!);
    if (!dispatched) {
      return const PhonePushResult.unavailable(
        'navigator_unavailable',
        '无法打开播放页面，请保持源影运行',
      );
    }
    return const PhonePushResult.ok('已发送，源影正在打开');
  }

  Future<PhonePushResult> _handleSearch(PhonePushCommand command) async {
    if (!Get.isRegistered<SearchFilterService>()) {
      return const PhonePushResult.unavailable(
        'search_not_ready',
        '搜索服务尚未就绪',
      );
    }
    final filterService = Get.find<SearchFilterService>();
    final sources = filterService.enabledSourceKeyList;
    if (sources.isEmpty) {
      return const PhonePushResult.unprocessable(
        'no_search_source',
        '当前没有可搜索的源',
      );
    }
    final dispatched = await _executor.execute(
      PushRoutePlan(
        route: AppPages.searchResult,
        arguments: {
          'keyword': command.content,
          'sources': sources,
          'onlyDefault': filterService.onlyDefaultSource.value,
        },
      ),
    );
    return dispatched
        ? const PhonePushResult.ok('已发送搜索请求')
        : const PhonePushResult.unavailable(
            'navigator_unavailable',
            '源影界面尚未就绪',
          );
  }

  Future<PhonePushResult> _handleSetting(PhonePushCommand command) async {
    PhonePushPendingConfig.put(command.name, command.content);
    final dispatched = await _executor.execute(
      const PushRoutePlan(
        route: AppPages.siteConfig,
        arguments: {'fromPhonePush': true},
      ),
    );
    if (dispatched) {
      return const PhonePushResult.ok('已打开接口配置');
    }
    PhonePushPendingConfig.discard();
    return const PhonePushResult.unavailable(
      'navigator_unavailable',
      '源影界面尚未就绪',
    );
  }

  Future<PhonePushResult> _handleLive(PhonePushCommand command) async {
    PhonePushPendingLiveConfig.put(
      name: command.name,
      url: command.content,
      ua: command.ua,
      epg: command.epg,
      logo: command.logo,
    );
    final dispatched = await _executor.execute(
      const PushRoutePlan(
        route: AppPages.liveConfig,
        arguments: {'fromPhonePush': true},
      ),
    );
    if (dispatched) {
      return const PhonePushResult.ok('已打开直播配置');
    }
    PhonePushPendingLiveConfig.discard();
    return const PhonePushResult.unavailable(
      'navigator_unavailable',
      '源影界面尚未就绪',
    );
  }

  PhonePushResult _handleInput(PhonePushCommand command) {
    final focus = FocusManager.instance.primaryFocus;
    final editable = focus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (editable == null) {
      return const PhonePushResult.conflict(
        'no_focused_input',
        '本机没有处于焦点的输入框',
      );
    }
    final controller = editable.widget.controller;
    final base = controller.text;
    final selection = controller.selection;
    final end = selection.isValid && selection.extentOffset >= 0
        ? selection.extentOffset
        : base.length;
    final start =
        selection.isValid &&
            selection.baseOffset >= 0 &&
            selection.baseOffset <= end
        ? selection.baseOffset
        : base.length;
    final nextText = base.replaceRange(start, end, command.content);
    editable.userUpdateTextEditingValue(
      TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: start + command.content.length,
        ),
      ),
      SelectionChangedCause.keyboard,
    );
    return const PhonePushResult.ok('已输入到本机');
  }

  Map<String, dynamic>? _findPushAgent() {
    if (!Get.isRegistered<SourceManager>()) return null;
    final sourceManager = Get.find<SourceManager>();
    final cached = sourceManager.pushAgentSite;
    if (cached != null) return cached;

    for (final site in sourceManager.sites) {
      final key = site['key']?.toString() ?? '';
      final name = site['name']?.toString().toLowerCase() ?? '';
      final type = site['type'];
      final isPushAgent = type == 4 || type?.toString() == '4';
      if (isPushAgent && (key == 'push_agent' || name.contains('push_agent'))) {
        return site;
      }
    }
    return null;
  }

  String _nextTag(String prefix) {
    _sequence++;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_sequence';
  }
}
