// lib/modules/agent_llm/services/capabilities/danmaku_capability.dart

import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';
import 'package:yuanying/modules/setting/services/danmaku_config_service.dart';

/// 弹幕 API 配置能力。
class DanmakuCapability extends AgentCapability {
  @override
  String get id => 'danmaku';

  @override
  String get displayName => '弹幕配置';

  @override
  String get summary => '管理弹幕 API、当前接口和自动匹配开关';

  @override
  void register(AgentToolRegistry registry) {
    registry
      ..register(_buildList())
      ..register(_buildAdd())
      ..register(_buildUpdate())
      ..register(_buildDelete())
      ..register(_buildSelect())
      ..register(_buildAutoMatch());
  }

  AgentTool _buildList() {
    return AgentTool(
      name: 'danmaku_config_list',
      description: '获取弹幕 API 配置列表、当前接口和自动匹配状态',
      parameters: _emptySchema(),
      execute: (args) async => _success(DanmakuConfigService.list()),
    );
  }

  AgentTool _buildAdd() {
    return AgentTool(
      name: 'danmaku_config_add',
      description: '新增弹幕 API 配置',
      usageGuide: '''
【参数】
- name：必填，配置名称
- api：必填，HTTP(S) 弹幕接口地址
- select：新增后是否切换为当前接口，默认 false
''',
      parameters: _schema(
        <String, dynamic>{
          'name': _string('配置名称'),
          'api': _string('弹幕 API 的 HTTP(S) 地址'),
          'select': _bool('是否立即切换'),
        },
        required: const <String>['name', 'api'],
      ),
      execute: (args) async {
        final config = await DanmakuConfigService.add(
          name: args['name']?.toString() ?? '',
          api: args['api']?.toString() ?? '',
          select: _isTrue(args['select']),
        );
        return _success(config.toJson());
      },
    );
  }

  AgentTool _buildUpdate() {
    return AgentTool(
      name: 'danmaku_config_update',
      description: '修改已有弹幕 API 配置',
      usageGuide: '''
【参数】
- key：必填，从 danmaku_config_list 获取
- name / api：至少提供一个
''',
      parameters: _schema(
        <String, dynamic>{
          'key': _string('弹幕配置 key'),
          'name': _string('新名称'),
          'api': _string('新 HTTP(S) 地址'),
        },
        required: const <String>['key'],
      ),
      execute: (args) async {
        final config = await DanmakuConfigService.update(
          key: args['key']?.toString() ?? '',
          name: args['name']?.toString(),
          api: args['api']?.toString(),
        );
        return _success(config.toJson());
      },
    );
  }

  AgentTool _buildDelete() {
    return AgentTool(
      name: 'danmaku_config_delete',
      description: '删除弹幕 API 配置',
      usageGuide: '''
【参数】
- key：必填
- confirm：必须显式传 true

【规则】
- 删除当前接口后会自动切换到剩余第一条配置
''',
      parameters: _schema(
        <String, dynamic>{
          'key': _string('弹幕配置 key'),
          'confirm': _bool('确认删除，必须为 true'),
        },
        required: const <String>['key', 'confirm'],
      ),
      execute: (args) async {
        if (!_isTrue(args['confirm'])) {
          return _failure('删除弹幕 API 配置需要 confirm=true');
        }
        final key = args['key']?.toString() ?? '';
        await DanmakuConfigService.delete(key);
        return _success(<String, dynamic>{'deletedKey': key});
      },
    );
  }

  AgentTool _buildSelect() {
    return AgentTool(
      name: 'danmaku_config_select',
      description: '切换当前弹幕 API',
      parameters: _schema(
        <String, dynamic>{'key': _string('弹幕配置 key')},
        required: const <String>['key'],
      ),
      execute: (args) async {
        final key = args['key']?.toString() ?? '';
        await DanmakuConfigService.select(key);
        return _success(<String, dynamic>{'selectedKey': key});
      },
    );
  }

  AgentTool _buildAutoMatch() {
    return AgentTool(
      name: 'danmaku_auto_match_set',
      description: '开启或关闭播放时自动匹配弹幕',
      parameters: _schema(
        <String, dynamic>{
          'enabled': _bool('true 开启自动匹配，false 关闭'),
        },
        required: const <String>['enabled'],
      ),
      execute: (args) async {
        final enabled = _nullableBool(args['enabled']);
        if (enabled == null) return _failure('enabled 必须是布尔值');
        await DanmakuConfigService.setAutoMatch(enabled);
        return _success(<String, dynamic>{'autoMatch': enabled});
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

  bool? _nullableBool(Object? value) {
    if (value == true || value?.toString().toLowerCase() == 'true') return true;
    if (value == false || value?.toString().toLowerCase() == 'false') {
      return false;
    }
    return null;
  }

  Map<String, dynamic> _success(Object? data) => <String, dynamic>{
    'is_success': true,
    'verified_data': data,
  };

  Map<String, dynamic> _failure(String message) => <String, dynamic>{
    'is_success': false,
    'error_msg': message,
  };
}
