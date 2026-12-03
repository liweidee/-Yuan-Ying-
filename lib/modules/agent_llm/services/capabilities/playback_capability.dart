// lib/modules/agent_llm/services/capabilities/playback_capability.dart

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/agent_llm/models/playback_context.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';
import 'package:yuanying/modules/agent_llm/utils/keyword_matcher.dart';
import 'package:yuanying/modules/agent_llm/utils/message_utils.dart';
import 'package:yuanying/modules/video/controllers/video_controller.dart';
import 'package:yuanying/plugin/pl_player/controller.dart';
import 'package:yuanying/t4/services/source_manager.dart';

/// 点播能力：搜索 / 打开详情 / 查询播放状态 / 查询壳子状态。
///
/// 对齐 DsPlayer 的「找片 & 播放」大类。
class PlaybackCapability extends AgentCapability {
  @override
  String get id => 'playback';

  @override
  String get displayName => '点播';

  @override
  String get summary => '搜索影视、打开详情页、查询播放状态';

  @override
  void register(AgentToolRegistry registry) {
    registry
      ..register(_buildSearchVideo())
      ..register(_buildOpenVideo())
      ..register(_buildGetPlayerState())
      ..register(_buildGetAppState())
      ..register(_buildPlayPause())
      ..register(_buildSeek())
      ..register(_buildPlaybackSpeed())
      ..register(_buildPlaybackVolume())
      ..register(_buildEpisodeControl());
  }

  // ============================================================
  // search_video
  // ============================================================

  AgentTool _buildSearchVideo() {
    return AgentTool(
      name: 'search_video',
      description: '在影视源中按关键词搜索视频，并跳转到搜索结果页',
      usageGuide: '''
【什么时候用】
- 用户说"搜一下 xxx" / "找 xxx" / "有没有 xxx" / "帮我搜 xxx"
- 用户想找某部影视作品，但还没指定具体线路或集数
- 未来如果用户说"全网找"，应改用 search_video_all（尚未实现）

【什么时候不用】
- 用户已经在播放中，说"下一集" / "换线路" → 应该用播放控制工具（未来）
- 用户想打开一个已知的 vodId → 用 open_video

【示例】
- "搜一下战狼2" → keyword="战狼2"
- "帮我找流浪地球" → keyword="流浪地球"
- "有没有沙丘2的资源" → keyword="沙丘2"

【参数提取规则】
- keyword 只填影视名，不带"电影"、"电视剧"、"资源"、"在线"等修饰词
- 不要包含"搜"、"找"、"看"等动词
''',
      parameters: {
        'type': 'object',
        'properties': {
          'keyword': {
            'type': 'string',
            'description': '搜索关键词（影视名）',
          },
        },
        'required': ['keyword'],
      },
      execute: (args) async {
        final kw = args['keyword']?.toString().trim() ?? '';
        if (kw.isEmpty) {
          return {'ok': false, 'error': 'keyword 不能为空'};
        }
        Get.toNamed(AppPages.search, arguments: {'keyword': kw});
        return {'ok': true, 'action': '已打开搜索页', 'keyword': kw};
      },
      // 保险：模型不支持 tools 时靠这个命中
      fallbackIntentMatcher: (messages) {
        final text = extractLastUserText(messages);
        return KeywordMatcher.matchSearch(text);
      },
    );
  }

  // ============================================================
  // open_video
  // ============================================================

  AgentTool _buildOpenVideo() {
    return AgentTool(
      name: 'open_video',
      description: '打开指定视频的详情页',
      usageGuide: '''
【什么时候用】
- 用户明确给出了 vodId（比如从搜索结果里选了一条）要打开详情页
- 用户说"看《XXX》" 但已经通过上一步 search_video 拿到了 vodId

【什么时候不用】
- 用户只说"搜《XXX》"，还没确定具体哪一条 → 用 search_video
- 用户说"播放第 N 个" → 需要列表上下文，当前版本不支持

【示例】
- "打开战狼2" → vodId="12345"（需模型从上下文推断）
- "看这条" → vodId="从上下文推断"

【参数规则】
- vodId 必填，siteKey 可选（不填则使用当前源）
''',
      parameters: {
        'type': 'object',
        'properties': {
          'vodId': {
            'type': 'string',
            'description': '视频 ID',
          },
          'siteKey': {
            'type': 'string',
            'description': '视频源 key（可选，不填则使用当前源）',
          },
        },
        'required': ['vodId'],
      },
      execute: (args) async {
        final vodId = args['vodId']?.toString().trim() ?? '';
        if (vodId.isEmpty) {
          return {'ok': false, 'error': 'vodId 不能为空'};
        }
        final siteKey = args['siteKey']?.toString().trim() ?? '';
        Map<String, dynamic>? site;
        if (siteKey.isNotEmpty && Get.isRegistered<SourceManager>()) {
          site = Get.find<SourceManager>().sites.firstWhereOrNull(
            (s) => s['key']?.toString() == siteKey,
          );
        }
        String pwd = 'tinydust';
        if (site != null) {
          final ext = site['ext'];
          if (ext is Map && ext['pwd'] != null) {
            pwd = ext['pwd'].toString();
          }
        }
        Get.toNamed(
          AppPages.detail,
          arguments: {
            'vodId': vodId,
            'pwd': pwd,
            if (site != null) 'site': site,
          },
        );
        return {
          'ok': true,
          'action': '已打开详情页',
          'vodId': vodId,
          'siteKey': siteKey,
        };
      },
      // open_video 依赖上下文中的 vodId，不适合关键词兜底
      fallbackIntentMatcher: null,
    );
  }

  // ============================================================
  // get_player_state
  // ============================================================

  AgentTool _buildGetPlayerState() {
    return AgentTool(
      name: 'get_player_state',
      description: '获取当前播放器状态（是否播放、位置、时长、视频标题、当前集名、来源）',
      usageGuide: '''
【什么时候用】
- 用户问"我在看什么" / "播到哪了" / "第几集"
- 用户在做播放控制类指令（下一集、快进）但模型需要确认当前状态
- 用户说"当前源是什么"（需要结合状态推断）

【什么时候不用】
- 用户说"搜一下 xxx" → 用 search_video
- 用户在未播放任何内容时问"我在看什么" → 仍可调用，会返回 playing=false

【示例】
- "我在看什么" → 无参数
- "播到哪了" → 无参数
''',
      parameters: {'type': 'object', 'properties': {}},
      execute: (args) async {
        final ctx = PlaybackContextRegistry.instance.current;
        final state = <String, dynamic>{
          'playing': false,
          'position': 0,
          'duration': 0,
          'vodId': '',
          'vodName': '',
          'episodeName': '',
          'siteKey': '',
          'siteName': '',
        };
        try {
          final pc = PlPlayerController.getInstance();
          state['playing'] = pc.playerStatus.value.isPlaying;
          state['position'] = pc.position.inSeconds;
          state['duration'] = pc.duration.value.inSeconds;
        } catch (e) {
          debugPrint('[PlaybackCapability] get_player_state 读播放器失败: $e');
        }
        if (ctx != null) {
          state['vodId'] = ctx.vodId;
          state['vodName'] = ctx.vodName;
          state['episodeName'] = ctx.episodeName;
          state['siteKey'] = ctx.siteKey;
          state['siteName'] = ctx.siteName;
        }
        return {'ok': true, 'state': state};
      },
      fallbackIntentMatcher: (messages) {
        final text = extractLastUserText(messages);
        return KeywordMatcher.matchPlayerState(text);
      },
    );
  }

  // ============================================================
  // get_app_state（对齐 DsPlayer 的 app_dump）
  // ============================================================

  AgentTool _buildGetAppState() {
    return AgentTool(
      name: 'get_app_state',
      description: '获取当前壳子状态（所在页面、是否在播放、播放详情）',
      usageGuide: '''
【什么时候用】
- 模型不确定用户现在在哪一页时
- 用户问"我现在在哪" / "在干什么"
- 执行多步操作前需要确认状态

【什么时候不用】
- 状态已经由 system prompt 的【当前壳子状态】提供时，不需要再调
- 大多数情况下不需要主动调，system prompt 已经包含状态

【示例】
- "我现在在哪" → 无参数
''',
      parameters: {'type': 'object', 'properties': {}},
      execute: (args) async {
        final route = Get.currentRoute;
        final ctx = PlaybackContextRegistry.instance.current;
        return {
          'ok': true,
          'route': route,
          if (ctx != null) ...{
            'vodName': ctx.vodName,
            'episodeName': ctx.episodeName,
            'siteKey': ctx.siteKey,
            'siteName': ctx.siteName,
          },
        };
      },
      // get_app_state 是显式查询工具，不设兜底
      fallbackIntentMatcher: null,
    );
  }

  AgentTool _buildPlayPause() {
    return AgentTool(
      name: 'control_playback',
      description: '播放、暂停或切换当前视频的播放状态',
      usageGuide: '''
【什么时候用】
- 用户说播放、继续、暂停、暂停一下、继续播

【参数】
- action：play / pause / toggle

【规则】
- 必须在当前存在播放器时使用
- 根据工具返回结果告知用户，不要假装操作成功
''',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'action': <String, dynamic>{
            'type': 'string',
            'description': 'play / pause / toggle',
          },
        },
        'required': <String>['action'],
      },
      execute: (args) async {
        final action = args['action']?.toString().toLowerCase() ?? '';
        final controller = PlPlayerController.getInstance();
        switch (action) {
          case 'play':
            await controller.play();
          case 'pause':
            await controller.pause();
          case 'toggle':
            if (controller.playerStatus.value.isPlaying) {
              await controller.pause();
            } else {
              await controller.play();
            }
          default:
            return <String, dynamic>{
              'is_success': false,
              'error_msg': 'action 仅支持 play / pause / toggle',
            };
        }
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'playing': controller.playerStatus.value.isPlaying,
          },
        };
      },
    );
  }

  AgentTool _buildSeek() {
    return AgentTool(
      name: 'seek_playback',
      description: '将当前视频跳转到指定秒数',
      usageGuide: '''
【什么时候用】
- 用户说跳到第几分钟、快进到 120 秒、回到开头

【参数】
- positionSec：目标秒数，必须大于等于 0
''',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'positionSec': <String, dynamic>{
            'type': 'number',
            'description': '目标播放位置，单位秒',
          },
        },
        'required': <String>['positionSec'],
      },
      execute: (args) async {
        final seconds = int.tryParse('${args['positionSec']}') ?? -1;
        if (seconds < 0) {
          return <String, dynamic>{
            'is_success': false,
            'error_msg': 'positionSec 必须是大于等于 0 的整数',
          };
        }
        final controller = PlPlayerController.getInstance();
        await controller.seekTo(Duration(seconds: seconds));
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'position': controller.position.inSeconds,
          },
        };
      },
    );
  }

  AgentTool _buildPlaybackSpeed() {
    return AgentTool(
      name: 'set_playback_speed',
      description: '设置当前视频播放倍速',
      usageGuide: '''
【参数】
- speed：倍速，建议范围 0.5～3.0
''',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'speed': <String, dynamic>{
            'type': 'number',
            'description': '0.5～3.0',
          },
        },
        'required': <String>['speed'],
      },
      execute: (args) async {
        final raw = double.tryParse('${args['speed']}');
        if (raw == null) {
          return <String, dynamic>{
            'is_success': false,
            'error_msg': 'speed 必须是数字',
          };
        }
        final speed = raw.clamp(0.5, 3.0).toDouble();
        final controller = PlPlayerController.getInstance();
        await controller.setPlaybackSpeed(speed);
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{'speed': speed},
        };
      },
    );
  }

  AgentTool _buildPlaybackVolume() {
    return AgentTool(
      name: 'set_playback_volume',
      description: '设置当前视频音量',
      usageGuide: '''
【参数】
- volume：0～100，0 为静音，100 为最大
''',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'volume': <String, dynamic>{
            'type': 'number',
            'description': '0～100',
          },
        },
        'required': <String>['volume'],
      },
      execute: (args) async {
        final raw = double.tryParse('${args['volume']}');
        if (raw == null) {
          return <String, dynamic>{
            'is_success': false,
            'error_msg': 'volume 必须是数字',
          };
        }
        final volume = raw.clamp(0, 100).toDouble() / 100;
        final controller = PlPlayerController.getInstance();
        await controller.setVolume(volume);
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'volume': (volume * 100).round(),
          },
        };
      },
    );
  }

  AgentTool _buildEpisodeControl() {
    return AgentTool(
      name: 'control_episode',
      description: '切换当前视频的上一集或下一集',
      usageGuide: '''
【什么时候用】
- 用户说下一集、上一集、往前一集、继续下一集

【参数】
- action：next / previous

【规则】
- 必须先有当前播放上下文
- 已是第一集或最后一集时如实告知
''',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'action': <String, dynamic>{
            'type': 'string',
            'description': 'next / previous',
          },
        },
        'required': <String>['action'],
      },
      execute: (args) async {
        final action = args['action']?.toString().toLowerCase() ?? '';
        if (action != 'next' && action != 'previous' && action != 'prev') {
          return <String, dynamic>{
            'is_success': false,
            'error_msg': 'action 仅支持 next / previous',
          };
        }
        final context = PlaybackContextRegistry.instance.current;
        if (context == null) {
          return <String, dynamic>{
            'is_success': false,
            'error_msg': '当前没有播放上下文',
          };
        }
        final detail = context.controllerTag.isNotEmpty
            ? Get.find<DetailController>(tag: context.controllerTag)
            : Get.find<DetailController>();
        final success = switch (action) {
          'next' => await detail.playNext(),
          'previous' || 'prev' => await detail.playPrev(),
          _ => false,
        };
        return <String, dynamic>{
          'is_success': success,
          if (!success) 'error_msg': '无法切换到目标剧集',
          'verified_data': <String, dynamic>{
            'vodName': context.vodName,
            'episodeName':
                PlaybackContextRegistry.instance.current?.episodeName,
          },
        };
      },
    );
  }
}
