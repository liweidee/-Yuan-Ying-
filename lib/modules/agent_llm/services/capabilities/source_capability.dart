// lib/modules/agent_llm/services/capabilities/source_capability.dart

import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_control_service.dart';
import 'package:yuanying/modules/manual_source/services/source_run_service.dart';
import 'package:yuanying/modules/setting/services/site_config_service.dart';

/// 接口配置与手动源管理能力。
class SourceCapability extends AgentCapability {
  @override
  String get id => 'source';

  @override
  String get displayName => '源与接口配置';

  @override
  String get summary => '管理接口配置和手动爬虫源';

  @override
  void register(AgentToolRegistry registry) {
    registry
      ..register(_buildSiteConfigList())
      ..register(_buildSiteConfigAdd())
      ..register(_buildSiteConfigUpdate())
      ..register(_buildSiteConfigDelete())
      ..register(_buildSiteConfigSelect())
      ..register(_buildManualSourceList())
      ..register(_buildManualSourceRead())
      ..register(_buildManualSourceCreateLocal())
      ..register(_buildManualSourceWriteLocal())
      ..register(_buildDr3Run())
      ..register(_buildDr2Run())
      ..register(_buildCatRun())
      ..register(_buildManualSourceAdd())
      ..register(_buildManualSourceUpdate())
      ..register(_buildManualSourceSetEnabled())
      ..register(_buildManualSourceDelete());
  }

  AgentTool _buildSiteConfigList() {
    return AgentTool(
      name: 'site_config_list',
      description: '获取接口配置列表，支持按来源、配置类型和关键词筛选',
      usageGuide: '''
【参数】
- source：remote / local / local_file / manual，可选
- configType：tvbox / catvod，可选
- search：名称、地址或 key 关键词，可选

【说明】
- 这里的“接口配置”是应用首页可切换的整份源配置
- 手动源条目的列表使用 manual_source_list
''',
      parameters: _objectSchema(<String, dynamic>{
        'source': _stringSchema('remote / local / local_file / manual'),
        'configType': _stringSchema('tvbox / catvod'),
        'search': _stringSchema('搜索关键词'),
      }),
      execute: (args) async {
        final configs = SiteConfigService.list(
          source: args['source']?.toString(),
          configType: args['configType']?.toString(),
          search: args['search']?.toString(),
        );
        return _success(<String, dynamic>{
          'total': configs.length,
          'configs': configs,
        });
      },
    );
  }

  AgentTool _buildSiteConfigAdd() {
    return AgentTool(
      name: 'site_config_add',
      description: '新增一个影视源接口配置',
      usageGuide: '''
【参数】
- name：必填，接口显示名称
- api：必填，HTTP(S) 配置地址或存在的本地文件
- configType：tvbox（默认）/ catvod
- select：新增后是否立即切换，默认 false

【规则】
- 添加前检查 name 和 api
- 本工具只添加接口配置，不下载或执行源脚本
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'name': _stringSchema('接口名称'),
          'api': _stringSchema('HTTP(S) 配置地址或本地文件路径'),
          'configType': _stringSchema('tvbox / catvod'),
          'select': _boolSchema('是否立即切换，默认 false'),
        },
        required: const <String>['name', 'api'],
      ),
      execute: (args) async {
        final site = await SiteConfigService.add(
          name: args['name']?.toString() ?? '',
          api: args['api']?.toString() ?? '',
          configType: args['configType']?.toString() ?? 'tvbox',
        );
        if (_bool(args['select'])) {
          await SiteConfigService.select(site.key);
        }
        return _success(site.toJson());
      },
    );
  }

  AgentTool _buildSiteConfigUpdate() {
    return AgentTool(
      name: 'site_config_update',
      description: '修改已有接口配置的名称、地址或配置类型',
      usageGuide: '''
【参数】
- key：必填，从 site_config_list 获取
- name / api / configType：至少提供一个

【规则】
- 手动源固定配置和本地文件配置不会被改成远程地址
- 修改远程配置后不会自动切换，除非调用 site_config_select
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'key': _stringSchema('接口配置 key'),
          'name': _stringSchema('新名称'),
          'api': _stringSchema('新 HTTP(S) 地址'),
          'configType': _stringSchema('tvbox / catvod'),
        },
        required: const <String>['key'],
      ),
      execute: (args) async {
        final site = await SiteConfigService.update(
          key: args['key']?.toString() ?? '',
          name: args['name']?.toString(),
          api: args['api']?.toString(),
          configType: args['configType']?.toString(),
        );
        return _success(site.toJson());
      },
    );
  }

  AgentTool _buildSiteConfigDelete() {
    return AgentTool(
      name: 'site_config_delete',
      description: '删除一个接口配置',
      usageGuide: '''
【参数】
- key：必填
- confirm：必须显式传 true

【规则】
- 手动源固定入口不能删除
- 删除本地配置时同时清理关联配置包
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'key': _stringSchema('接口配置 key'),
          'confirm': _boolSchema('确认删除，必须为 true'),
        },
        required: const <String>['key', 'confirm'],
      ),
      execute: (args) async {
        if (!_bool(args['confirm'])) {
          return _failure('删除接口配置需要 confirm=true');
        }
        final key = args['key']?.toString() ?? '';
        final result = await SiteConfigService.delete(key);
        return _success(result);
      },
    );
  }

  AgentTool _buildSiteConfigSelect() {
    return AgentTool(
      name: 'site_config_select',
      description: '切换当前使用的接口配置',
      usageGuide: '参数 key 从 site_config_list 获取。',
      parameters: _objectSchema(
        <String, dynamic>{'key': _stringSchema('接口配置 key')},
        required: const <String>['key'],
      ),
      execute: (args) async {
        final key = args['key']?.toString() ?? '';
        await SiteConfigService.select(key);
        return _success(<String, dynamic>{'selectedKey': key});
      },
    );
  }

  AgentTool _buildManualSourceList() {
    return AgentTool(
      name: 'manual_source_list',
      description: '获取手动源列表，可按 py/dr2/dr3/cat/js/t4 等类型筛选',
      usageGuide: '''
【参数】
- type：py / dr2 / dr3 / js / cat / t4 / html / xbpq / xyq，可选
- search：名称、路径或 sourceKey，可选
- disabled：true 只看禁用，false 只看启用，省略表示全部
- limit：最多返回数量，默认 200，最大 500

【示例】
- 获取 PY 源列表 → type="py"
- 获取 CAT/JS 源列表 → type="cat" 或 type="js"
- 获取已禁用 CAT/JS 源 → type="cat", disabled=true
''',
      parameters: _objectSchema(<String, dynamic>{
        'type': _stringSchema(
          'py / dr2 / dr3 / js / cat / t4 / html / xbpq / xyq',
        ),
        'search': _stringSchema('搜索关键词'),
        'disabled': _boolSchema('筛选禁用或启用状态'),
        'limit': _numberSchema('返回数量上限，默认 200'),
      }),
      execute: (args) async {
        final disabled = _nullableBool(args['disabled']);
        final items = await ManualSourceControlService.list(
          type: args['type']?.toString(),
          search: args['search']?.toString(),
          disabled: disabled,
          limit: _int(args['limit'], 200),
        );
        return _success(<String, dynamic>{
          'total': items.length,
          'sources': <Map<String, dynamic>>[
            for (final item in items) ManualSourceControlService.toJson(item),
          ],
        });
      },
    );
  }

  AgentTool _buildManualSourceRead() {
    return AgentTool(
      name: 'manual_source_read',
      description: '读取一个本地手动源的文本源码全文',
      usageGuide: '''
【参数】
- sourceId：必填，从 manual_source_list 获取的 id 或 sourceKey
- maxBytes：可选，读取上限，默认 524288，最大 2097152

【规则】
- 只支持应用私有 spider 目录内已扫描到的文本源
- 在线源没有本地源码，不能使用本工具
- 修复源之前必须先读取当前全文
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'sourceId': _stringSchema('源 id 或 sourceKey'),
          'maxBytes': _numberSchema('最大读取字节数，默认 524288'),
        },
        required: const <String>['sourceId'],
      ),
      execute: (args) async {
        final data = await ManualSourceControlService.read(
          args['sourceId']?.toString() ?? '',
          maxBytes: _int(args['maxBytes'], 512 * 1024),
        );
        return _success(data);
      },
    );
  }

  AgentTool _buildManualSourceCreateLocal() {
    return AgentTool(
      name: 'manual_source_create_local',
      description: '在应用私有源目录中新建一个文本本地源',
      usageGuide: '''
【参数】
- type：必填，py / dr2 / dr3 / js / cat / html / xbpq / xyq
- name：必填，源显示名称
- content：必填，完整源码或配置文本
- fileName：可选，不含目录的文件名

【规则】
- 只创建文本文件，不处理图片、压缩包或二进制文件
- CAT 源使用 type=cat 或 type=js，保存到 js/ 目录并使用 catvod_ 源 key
- HTML 单文件仅支持 .html 或 .web.json
- 同名文件已存在时会自动追加数字后缀，不会覆盖
- 创建成功后会自动刷新手动源列表
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'type': _stringSchema(
            'py / dr2 / dr3 / js / cat / html / xbpq / xyq',
          ),
          'name': _stringSchema('源显示名称'),
          'content': _stringSchema('完整源码或配置文本'),
          'fileName': _stringSchema('可选文件名，不能包含目录'),
        },
        required: const <String>['type', 'name', 'content'],
      ),
      execute: (args) async {
        final item = await ManualSourceControlService.createLocal(
          type: args['type']?.toString() ?? '',
          name: args['name']?.toString() ?? '',
          content: args['content']?.toString() ?? '',
          fileName: args['fileName']?.toString(),
        );
        return _success(<String, dynamic>{
          'created': ManualSourceControlService.toJson(item),
          'sourceManagerRefreshed': true,
        });
      },
    );
  }

  AgentTool _buildManualSourceWriteLocal() {
    return AgentTool(
      name: 'manual_source_write_local',
      description: '覆盖修复一个已有的本地手动源文件',
      usageGuide: '''
【参数】
- sourceId：必填，从 manual_source_list 获取的 id 或 sourceKey
- content：必填，修复后的完整源码或配置文本

【规则】
- 写入前先用 manual_source_read 读取原文并确认目标
- 只覆盖应用私有 spider 目录内已扫描到的文本源
- 不允许通过本工具传入任意文件路径
- 写入成功后会自动刷新手动源列表
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'sourceId': _stringSchema('源 id 或 sourceKey'),
          'content': _stringSchema('修复后的完整源码或配置文本'),
        },
        required: const <String>['sourceId', 'content'],
      ),
      execute: (args) async {
        final item = await ManualSourceControlService.writeLocal(
          args['sourceId']?.toString() ?? '',
          content: args['content']?.toString() ?? '',
        );
        return _success(<String, dynamic>{
          'updated': ManualSourceControlService.toJson(item),
          'sourceManagerRefreshed': true,
        });
      },
    );
  }

  AgentTool _buildDr3Run() {
    return AgentTool(
      name: 'dr3_run',
      description: '在独立 DR3 运行时中试跑本地源或未保存的源代码',
      usageGuide: '''
【参数】
- method：必填，home / homeVod / category / search / detail / play / action
- sourceId：已扫描本地 DR3 源的 id 或 sourceKey
- content：未保存的 DR3 源代码全文
- args：可选数组，覆盖当前环节的默认参数

【默认参数】
- home / homeVod：[]；action：[]
- category：["1", 1, false, {}]
- search：["测试", false, 1]；detail：[""]
- play：["", "", []]

【规则】
- sourceId 与 content 必须二选一
- sourceId 只接受手动源列表中的本地 DR3 源
- 每次试跑使用独立 QJS 实例和隔离 key，不影响当前播放源
- 只支持文本源代码，不接收任意文件路径
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'method': _stringSchema(
            'home / homeVod / category / search / detail / play / action',
          ),
          'sourceId': _stringSchema('本地 DR3 源 id 或 sourceKey'),
          'content': _stringSchema('未保存的 DR3 源代码全文'),
          'args': _arraySchema('可选调用参数数组'),
        },
        required: const <String>['method'],
      ),
      timeout: const Duration(seconds: 190),
      execute: (args) async {
        final result = await SourceRunService.run(
          type: ManualSourceType.dr3,
          method: args['method']?.toString() ?? '',
          sourceId: args['sourceId']?.toString(),
          content: args['content']?.toString(),
          args: args['args'],
        );
        return _success(result);
      },
    );
  }

  AgentTool _buildDr2Run() {
    return AgentTool(
      name: 'dr2_run',
      description: '在独立 DR2 运行时中试跑本地源或未保存的源代码',
      usageGuide: '''
【参数】
- method：必填，home / homeVod / category / search / detail / play
- sourceId：已扫描本地 DR2 源的 id 或 sourceKey
- content：未保存的 DR2 源代码全文
- args：可选数组，覆盖当前环节的默认参数

【说明】
- DR2 引擎现有导出接口不提供 action，需要校验 action 时请使用 dr3_run
- sourceId 与 content 必须二选一
- 每次试跑使用独立 QJS 实例和隔离 key，不影响当前播放源
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'method': _stringSchema(
            'home / homeVod / category / search / detail / play',
          ),
          'sourceId': _stringSchema('本地 DR2 源 id 或 sourceKey'),
          'content': _stringSchema('未保存的 DR2 源代码全文'),
          'args': _arraySchema('可选调用参数数组'),
        },
        required: const <String>['method'],
      ),
      timeout: const Duration(seconds: 190),
      execute: (args) async {
        final result = await SourceRunService.run(
          type: ManualSourceType.dr2,
          method: args['method']?.toString() ?? '',
          sourceId: args['sourceId']?.toString(),
          content: args['content']?.toString(),
          args: args['args'],
        );
        return _success(result);
      },
    );
  }

  AgentTool _buildCatRun() {
    return AgentTool(
      name: 'cat_run',
      description: '在独立 CatVod/QJS 运行时中试跑本地 CAT(JS) 源或源代码',
      usageGuide: '''
【参数】
- method：必填，home / homeVod / category / search / detail / play
- sourceId：已扫描本地 CAT/JS 源 id 或 sourceKey
- content：未保存的 CatVod 源代码全文
- args：可选数组，覆盖当前环节的默认参数
- ext：可选 CatVod 初始化配置对象

【默认参数】
- home：[1]；homeVod：[]
- category：["1", 1, null, {}]
- search：["测试", 0, 1]
- detail：[""]；play：["", "", []]

【规则】
- sourceId 与 content 必须二选一
- sourceId 只接受手动源列表中的本地 CAT/JS 源
- 每次试跑使用独立 CatVod Worker，不影响当前播放源
- 需要 QJS 和 CatLib 两个插件均可用
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'method': _stringSchema(
            'home / homeVod / category / search / detail / play',
          ),
          'sourceId': _stringSchema('本地 CAT/JS 源 id 或 sourceKey'),
          'content': _stringSchema('未保存的 CatVod 源代码全文'),
          'args': _arraySchema('可选调用参数数组'),
          'ext': _jsonObjectSchema('可选 CatVod 初始化配置'),
        },
        required: const <String>['method'],
      ),
      timeout: const Duration(seconds: 190),
      execute: (args) async {
        final result = await SourceRunService.run(
          type: ManualSourceType.js,
          method: args['method']?.toString() ?? '',
          sourceId: args['sourceId']?.toString(),
          content: args['content']?.toString(),
          args: args['args'],
          initExt: args['ext'],
        );
        return _success(result);
      },
    );
  }

  AgentTool _buildManualSourceAdd() {
    return AgentTool(
      name: 'manual_source_add',
      description: '新增一个在线手动源',
      usageGuide: '''
【参数】
- type：py / dr2 / dr3 / js / cat / t4 / html / xbpq / xyq
- name：显示名称
- api：在线地址；DR2/DR3/XBPQ/XYQ 使用 ext 提供爬虫地址
- ext：爬虫文件或配置地址
- searchable / filterable / quickSearch：1 或 0

【规则】
- 只添加在线源，不上传本地脚本文件
- 地址必须通过源类型校验
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'type': _stringSchema(
            '源类型，CAT/JS 可使用 js、cat 或 catvod',
          ),
          'name': _stringSchema('显示名称'),
          'api': _stringSchema('在线地址'),
          'ext': _stringSchema('爬虫文件或配置地址'),
          'searchable': _numberSchema('1/0'),
          'filterable': _numberSchema('1/0'),
          'quickSearch': _numberSchema('1/0'),
        },
        required: const <String>['type', 'name'],
      ),
      execute: (args) async {
        final item = await ManualSourceControlService.addOnline(
          type: args['type']?.toString() ?? '',
          name: args['name']?.toString() ?? '',
          api: args['api']?.toString() ?? '',
          ext: args['ext']?.toString() ?? '',
          searchable: _flag(args['searchable']),
          filterable: _flag(args['filterable']),
          quickSearch: _flag(args['quickSearch']),
        );
        return _success(ManualSourceControlService.toJson(item));
      },
    );
  }

  AgentTool _buildManualSourceUpdate() {
    return AgentTool(
      name: 'manual_source_update',
      description: '修改在线手动源的名称、地址、扩展地址和搜索属性',
      usageGuide: '''
【参数】
- sourceId：必填，id 或 sourceKey
- name / api / ext / searchable / filterable / quickSearch：可选

【规则】
- 本地文件源只能修改搜索和筛选属性
- 不改变源类型；需要换类型时删除后重新添加
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'sourceId': _stringSchema('源 id 或 sourceKey'),
          'name': _stringSchema('新名称'),
          'api': _stringSchema('新在线地址'),
          'ext': _stringSchema('新扩展地址'),
          'searchable': _numberSchema('1/0'),
          'filterable': _numberSchema('1/0'),
          'quickSearch': _numberSchema('1/0'),
        },
        required: const <String>['sourceId'],
      ),
      execute: (args) async {
        final item = await ManualSourceControlService.update(
          args['sourceId']?.toString() ?? '',
          name: args['name']?.toString(),
          api: args['api']?.toString(),
          ext: args['ext']?.toString(),
          searchable: _nullableFlag(args['searchable']),
          filterable: _nullableFlag(args['filterable']),
          quickSearch: _nullableFlag(args['quickSearch']),
        );
        return _success(ManualSourceControlService.toJson(item));
      },
    );
  }

  AgentTool _buildManualSourceSetEnabled() {
    return AgentTool(
      name: 'manual_source_set_enabled',
      description: '启用或禁用一个手动源',
      usageGuide: '参数 sourceId 和 enabled 必填。',
      parameters: _objectSchema(
        <String, dynamic>{
          'sourceId': _stringSchema('源 id 或 sourceKey'),
          'enabled': _boolSchema('true 启用，false 禁用'),
        },
        required: const <String>['sourceId', 'enabled'],
      ),
      execute: (args) async {
        final enabled = _nullableBool(args['enabled']);
        if (enabled == null) return _failure('enabled 必须是布尔值');
        final item = await ManualSourceControlService.setDisabled(
          args['sourceId']?.toString() ?? '',
          disabled: !enabled,
        );
        return _success(ManualSourceControlService.toJson(item));
      },
    );
  }

  AgentTool _buildManualSourceDelete() {
    return AgentTool(
      name: 'manual_source_delete',
      description: '删除一个手动源',
      usageGuide: '''
【参数】
- sourceId：必填
- confirm：必须显式传 true

【规则】
- 本地文件源会同时删除对应文件
- HTML 源会删除同 basename 的文件组
''',
      parameters: _objectSchema(
        <String, dynamic>{
          'sourceId': _stringSchema('源 id 或 sourceKey'),
          'confirm': _boolSchema('确认删除，必须为 true'),
        },
        required: const <String>['sourceId', 'confirm'],
      ),
      execute: (args) async {
        if (!_bool(args['confirm'])) {
          return _failure('删除手动源需要 confirm=true');
        }
        final sourceId = args['sourceId']?.toString() ?? '';
        await ManualSourceControlService.delete(sourceId);
        return _success(<String, dynamic>{'deletedSource': sourceId});
      },
    );
  }

  Map<String, dynamic> _objectSchema(
    Map<String, dynamic> properties, {
    List<String> required = const <String>[],
  }) {
    return <String, dynamic>{
      'type': 'object',
      'properties': properties,
      if (required.isNotEmpty) 'required': required,
    };
  }

  Map<String, dynamic> _stringSchema(String description) => <String, dynamic>{
    'type': 'string',
    'description': description,
  };

  Map<String, dynamic> _numberSchema(String description) => <String, dynamic>{
    'type': 'number',
    'description': description,
  };

  Map<String, dynamic> _boolSchema(String description) => <String, dynamic>{
    'type': 'boolean',
    'description': description,
  };

  Map<String, dynamic> _arraySchema(String description) => <String, dynamic>{
    'type': 'array',
    'description': description,
  };

  Map<String, dynamic> _jsonObjectSchema(String description) =>
      <String, dynamic>{
        'type': 'object',
        'description': description,
      };

  bool _bool(Object? value) =>
      value == true || value?.toString().toLowerCase() == 'true';

  bool? _nullableBool(Object? value) {
    if (value == null || value.toString().isEmpty) return null;
    if (value == true || value.toString().toLowerCase() == 'true') return true;
    if (value == false || value.toString().toLowerCase() == 'false') {
      return false;
    }
    return null;
  }

  int _int(Object? value, int fallback) =>
      int.tryParse('${value ?? ''}') ?? fallback;

  int _flag(Object? value) => _nullableFlag(value) ?? 1;

  int? _nullableFlag(Object? value) {
    final parsed = int.tryParse('${value ?? ''}');
    return parsed == null ? null : (parsed == 0 ? 0 : 1);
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
