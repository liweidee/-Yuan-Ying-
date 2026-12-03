// lib/modules/agent_llm/services/capabilities/live_capability.dart

import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';
import 'package:yuanying/modules/live/services/live_config_service.dart';

/// 直播配置管理能力。
class LiveCapability extends AgentCapability {
  @override
  String get id => 'live';

  @override
  String get displayName => '直播配置';

  @override
  String get summary => '获取、添加、修改、删除和切换直播配置';

  @override
  void register(AgentToolRegistry registry) {
    registry
      ..register(_buildList())
      ..register(_buildAdd())
      ..register(_buildUpdate())
      ..register(_buildDelete())
      ..register(_buildSelect());
  }

  AgentTool _buildList() {
    return AgentTool(
      name: 'live_config_list',
      description: '获取直播配置列表和当前选中项',
      parameters: _emptySchema(),
      execute: (args) async => _success(LiveConfigService.list()),
    );
  }

  AgentTool _buildAdd() {
    return AgentTool(
      name: 'live_config_add',
      description: '新增直播配置',
      usageGuide: '''
【参数】
- name：必填，配置名称
- url：必填，直播源或 M3U 地址
- ua / epg / logo：可选
- select：新增后是否立即切换，默认 false
''',
      parameters: _schema(
        <String, dynamic>{
          'name': _string('直播配置名称'),
          'url': _string('直播源或 M3U 地址'),
          'ua': _string('User-Agent'),
          'epg': _string('EPG 地址'),
          'logo': _string('Logo 地址'),
          'select': _bool('是否立即切换'),
        },
        required: const <String>['name', 'url'],
      ),
      execute: (args) async {
        final config = await LiveConfigService.add(
          name: args['name']?.toString() ?? '',
          url: args['url']?.toString() ?? '',
          ua: args['ua']?.toString(),
          epg: args['epg']?.toString(),
          logo: args['logo']?.toString(),
        );
        if (_isTrue(args['select'])) {
          await LiveConfigService.select(config.key);
        }
        return _success(config.toJson());
      },
    );
  }

  AgentTool _buildUpdate() {
    return AgentTool(
      name: 'live_config_update',
      description: '修改直播配置',
      usageGuide: '''
【参数】
- key：必填，从 live_config_list 获取
- name / url / ua / epg / logo：至少提供一个
''',
      parameters: _schema(
        <String, dynamic>{
          'key': _string('直播配置 key'),
          'name': _string('新名称'),
          'url': _string('新直播源地址'),
          'ua': _string('User-Agent；空字符串表示清除'),
          'epg': _string('EPG 地址；空字符串表示清除'),
          'logo': _string('Logo 地址；空字符串表示清除'),
        },
        required: const <String>['key'],
      ),
      execute: (args) async {
        final config = await LiveConfigService.update(
          key: args['key']?.toString() ?? '',
          name: args['name']?.toString(),
          url: args['url']?.toString(),
          ua: args['ua']?.toString(),
          epg: args['epg']?.toString(),
          logo: args['logo']?.toString(),
        );
        return _success(config.toJson());
      },
    );
  }

  AgentTool _buildDelete() {
    return AgentTool(
      name: 'live_config_delete',
      description: '删除直播配置',
      usageGuide: '''
【参数】
- key：必填
- confirm：必须显式传 true
''',
      parameters: _schema(
        <String, dynamic>{
          'key': _string('直播配置 key'),
          'confirm': _bool('确认删除，必须为 true'),
        },
        required: const <String>['key', 'confirm'],
      ),
      execute: (args) async {
        if (!_isTrue(args['confirm'])) {
          return _failure('删除直播配置需要 confirm=true');
        }
        final key = args['key']?.toString() ?? '';
        await LiveConfigService.delete(key);
        return _success(<String, dynamic>{'deletedKey': key});
      },
    );
  }

  AgentTool _buildSelect() {
    return AgentTool(
      name: 'live_config_select',
      description: '切换当前直播配置',
      parameters: _schema(
        <String, dynamic>{'key': _string('直播配置 key')},
        required: const <String>['key'],
      ),
      execute: (args) async {
        final key = args['key']?.toString() ?? '';
        await LiveConfigService.select(key);
        return _success(<String, dynamic>{'selectedKey': key});
      },
    );
  }

  Map<String, dynamic> _emptySchema() => <String, dynamic>{
    'type': 'object',
    'properties': <String, dynamic>{},
  };

  Map<String, dynamic> _schema(
    Map<String, dynamic> properties, {
    List<String> required = const <String>[],
  }) {
    return <String, dynamic>{
      'type': 'object',
      'properties': properties,
      if (required.isNotEmpty) 'required': required,
    };
  }

  Map<String, dynamic> _string(String description) => <String, dynamic>{
    'type': 'string',
    'description': description,
  };

  Map<String, dynamic> _bool(String description) => <String, dynamic>{
    'type': 'boolean',
    'description': description,
  };

  bool _isTrue(Object? value) =>
      value == true || value?.toString().toLowerCase() == 'true';

  Map<String, dynamic> _success(Object? data) => <String, dynamic>{
    'is_success': true,
    'verified_data': data,
  };

  Map<String, dynamic> _failure(String message) => <String, dynamic>{
    'is_success': false,
    'error_msg': message,
  };
}
