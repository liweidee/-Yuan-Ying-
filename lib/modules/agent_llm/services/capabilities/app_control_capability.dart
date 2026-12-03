// lib/modules/agent_llm/services/capabilities/app_control_capability.dart

import 'package:get/get.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';

/// 源影应用导航控制。动作名称和参数按本项目路由适配。
class AppControlCapability extends AgentCapability {
  @override
  String get id => 'app_control';

  @override
  String get displayName => '应用控制';

  @override
  String get summary => '打开首页、搜索、收藏、历史、设置和实验室页面';

  @override
  void register(AgentToolRegistry registry) {
    registry.register(_buildOpenPage());
  }

  AgentTool _buildOpenPage() {
    return AgentTool(
      name: 'open_app_page',
      description: '打开源影应用内页面',
      usageGuide: '''
【什么时候用】
- 用户要求打开首页、搜索、收藏、历史、设置、AI 助手或 Linux 沙盒
- 用户要求搜索影视时优先使用 search_video；需要显式打开搜索页才用本工具

【参数】
- page：home / search / favorite / history / settings / agent / sandbox
- keyword：page=search 时可选的搜索关键词
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'page': <String, dynamic>{
            'type': 'string',
            'description':
                'home / search / favorite / history / settings / agent / sandbox',
          },
          'keyword': <String, dynamic>{
            'type': 'string',
            'description': '搜索关键词，仅 page=search 时使用',
          },
        },
        'required': <String>['page'],
      },
      execute: (args) async {
        final page = args['page']?.toString().trim().toLowerCase() ?? '';
        switch (page) {
          case 'home':
            Get.offAllNamed('/');
          case 'search':
            final keyword = args['keyword']?.toString().trim() ?? '';
            Get.toNamed(
              AppPages.search,
              arguments: keyword.isEmpty
                  ? null
                  : <String, dynamic>{'keyword': keyword},
            );
          case 'favorite':
            Get.toNamed(AppPages.favorite);
          case 'history':
            Get.toNamed(AppPages.history);
          case 'settings':
            Get.toNamed(AppPages.setting);
          case 'agent':
            Get.toNamed(AppPages.agentUi);
          case 'sandbox':
            Get.toNamed(AppPages.sandbox);
          default:
            return <String, dynamic>{
              'is_success': false,
              'error_msg': '不支持的页面：$page',
            };
        }
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{'page': page},
        };
      },
    );
  }
}
