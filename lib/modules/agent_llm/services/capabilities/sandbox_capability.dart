// lib/modules/agent_llm/services/capabilities/sandbox_capability.dart

import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capabilities/agent_capability.dart';
import 'package:yuanying/modules/agent_llm/services/tool_dispatcher.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_service.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_service_state.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_pref.dart';
import 'package:yuanying/modules/sandbox/services/rootfs_manager.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_jobs.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_runtime_installer.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_runtime_service.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_service_manager.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_service_store.dart';

/// 实验室 Linux 沙盒能力。
///
/// 提示词和参数按源影自己的多发行版沙盒设计，不沿用 DsPlayer 的单环境
/// 假设。所有命令均在 PRoot 内执行，不向模型开放宿主 Shell。
class SandboxCapability extends AgentCapability {
  @override
  String get id => 'sandbox';

  @override
  String get displayName => 'Linux 沙盒';

  @override
  String get summary => '查看、安装和执行 PRoot Linux 沙盒任务';

  @override
  void register(AgentToolRegistry registry) {
    registry
      ..register(_buildStatus())
      ..register(_buildExec())
      ..register(_buildInstall())
      ..register(_buildJob())
      ..register(_buildRuntimeStatus())
      ..register(_buildRuntimeInstall())
      ..register(_buildServiceList())
      ..register(_buildServiceCreate())
      ..register(_buildServiceLogs())
      ..register(_buildServiceControl());
  }

  AgentTool _buildStatus() {
    return AgentTool(
      name: 'sandbox_status',
      description: '查询源影 Linux 沙盒状态、可用发行版和最近作业',
      usageGuide: '''
【什么时候用】
- 用户询问 Linux 沙盒是否安装、PRoot 是否可用、当前发行版
- 执行沙盒命令或安装前先确认环境

【返回】
- supported：当前平台是否支持
- prootReady：PRoot 插件是否可用
- installedDistros：已安装的 Alpine / Ubuntu
- currentDistro：当前环境
- jobs：最近作业摘要
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{},
      },
      execute: (args) async {
        return <String, dynamic>{
          'is_success': true,
          'verified_data': await SandboxRuntimeService.status(),
        };
      },
    );
  }

  AgentTool _buildExec() {
    return AgentTool(
      name: 'sandbox_exec',
      description: '在源影 PRoot Linux 沙盒中执行一条 shell 命令',
      usageGuide: '''
【什么时候用】
- 安装软件、编译项目、检查 Linux 版本、运行脚本
- 普通单条命令、含管道或多步命令均可在沙盒内执行

【什么时候不用】
- 只在宿主应用内查询状态时，优先使用源影应用工具
- 交互式 TUI、需要图形界面的程序不支持

【参数】
- command：必填，在沙盒内交给 /bin/sh -c
- distro：可选，alpine / ubuntu；不填使用当前环境
- cwd：可选，默认 /root
- timeoutSec：可选，默认 60，范围 1-600

【规则】
- 超时或用户取消后命令可能被终止
- 返回 jobId、exitCode、output、timedOut
- exitCode 非 0 表示命令失败，应依据输出修正后重试
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'command': <String, dynamic>{
            'type': 'string',
            'description': '要在沙盒内执行的 shell 命令',
          },
          'distro': <String, dynamic>{
            'type': 'string',
            'description': 'alpine 或 ubuntu；不填使用当前环境',
          },
          'cwd': <String, dynamic>{
            'type': 'string',
            'description': '沙盒内工作目录，默认 /root',
          },
          'timeoutSec': <String, dynamic>{
            'type': 'number',
            'description': '超时秒数，默认 60，范围 1-600',
          },
        },
        'required': <String>['command'],
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final command = args['command']?.toString().trim() ?? '';
        if (command.isEmpty) {
          return _failure('command 不能为空');
        }
        final distro = await _resolveDistro(args['distro']?.toString());
        final cwd = args['cwd']?.toString().trim() ?? '/root';
        if (!cwd.startsWith('/')) {
          return _failure('cwd 必须是沙盒内绝对路径');
        }
        final timeoutSec = (int.tryParse('${args['timeoutSec']}') ?? 60)
            .clamp(1, 600)
            .toInt();
        late final SandboxJob job;
        try {
          job = await SandboxRuntimeService.execute(
            distroId: distro,
            command: command,
            cwd: cwd,
            timeout: Duration(seconds: timeoutSec),
            onJobCreated: (created) {
              ToolDispatcher.setActiveCancelHandler(() async {
                await created.cancel();
              });
            },
          );
        } finally {
          ToolDispatcher.setActiveCancelHandler(null);
        }
        return <String, dynamic>{
          'is_success': job.status == 'done' && job.exitCode == 0,
          if (job.status != 'done') 'error_msg': job.error ?? job.status,
          'verified_data': <String, dynamic>{
            'jobId': job.id,
            'exitCode': job.exitCode,
            'timedOut': job.error?.contains('超时') == true,
            'output': job.output.join('\n'),
          },
        };
      },
      timeout: const Duration(seconds: 620),
    );
  }

  AgentTool _buildInstall() {
    return AgentTool(
      name: 'sandbox_install',
      description: '安装 Alpine 或 Ubuntu Linux 沙盒环境，立即返回可轮询的作业',
      usageGuide: '''
【什么时候用】
- sandbox_status 显示目标发行版尚未安装
- 用户明确要求安装 Alpine / Ubuntu 沙盒

【规则】
- 安装是分钟级任务，本工具立即返回 jobId
- 后续必须使用 sandbox_job 轮询，不要假装已经安装完成
- 已安装相同发行版时不要重复覆盖，先告知用户
- 不支持通过该工具卸载 rootfs
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'distro': <String, dynamic>{
            'type': 'string',
            'description': 'alpine（默认）或 ubuntu',
          },
          'mirror': <String, dynamic>{
            'type': 'string',
            'description': 'auto / huawei / tuna / official，默认 auto',
          },
        },
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final distro = args['distro']?.toString().trim() ?? 'alpine';
        if (!kDistros.any((item) => item.id == distro)) {
          return _failure('distro 仅支持 alpine / ubuntu');
        }
        if (await RootfsManager.instance.isInstalled(distro)) {
          return <String, dynamic>{
            'is_success': true,
            'verified_data': <String, dynamic>{
              'alreadyInstalled': true,
              'distro': distro,
            },
          };
        }
        final job = await SandboxRuntimeService.submitInstall(
          distroId: distro,
          mirror: args['mirror']?.toString(),
        );
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'jobId': job.id,
            'status': job.status,
            'distro': distro,
          },
        };
      },
    );
  }

  AgentTool _buildJob() {
    return AgentTool(
      name: 'sandbox_job',
      description: '查询或取消沙盒作业',
      usageGuide: '''
【什么时候用】
- sandbox_install 返回 jobId 后轮询安装状态
- 用户要求停止正在执行的沙盒命令或安装

【参数】
- jobId：必填
- action：status（默认）/ cancel
- includeOutput：是否返回输出，默认 true
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'jobId': <String, dynamic>{
            'type': 'string',
            'description': '作业 ID',
          },
          'action': <String, dynamic>{
            'type': 'string',
            'description': 'status 或 cancel',
          },
          'includeOutput': <String, dynamic>{
            'type': 'boolean',
            'description': '是否包含输出，默认 true',
          },
        },
        'required': <String>['jobId'],
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final jobId = args['jobId']?.toString().trim() ?? '';
        final job = SandboxJobs.get(jobId);
        if (job == null) {
          return _failure('作业不存在或已被清理：$jobId');
        }
        if (args['action']?.toString() == 'cancel') {
          final canceled = await SandboxJobs.cancel(job);
          return <String, dynamic>{
            'is_success': canceled,
            if (!canceled) 'error_msg': '作业已结束或无法取消',
            'verified_data': <String, dynamic>{
              'jobId': job.id,
              'status': job.status,
              'killed': canceled,
            },
          };
        }
        final includeOutput = args['includeOutput']?.toString() != 'false';
        return <String, dynamic>{
          'is_success': true,
          'verified_data': job.toJson(includeOutput: includeOutput),
        };
      },
    );
  }

  AgentTool _buildServiceList() {
    return AgentTool(
      name: 'sandbox_service_list',
      description: '列出源影 Linux 沙盒中注册的常驻服务及运行状态',
      usageGuide: '''
【什么时候用】
- 用户询问沙盒服务、端口、运行状态
- 启动或停止服务前先获取服务 id

【返回】
- id / name / distroId / port / status / pid / lastError
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{},
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final services = SandboxServiceStore.getAll();
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'services': <Map<String, dynamic>>[
              for (final service in services) _serviceJson(service),
            ],
          },
        };
      },
    );
  }

  AgentTool _buildRuntimeStatus() {
    return AgentTool(
      name: 'sandbox_runtime_status',
      description: '探测沙盒内 Python、Node.js、PHP 的安装版本',
      usageGuide: '''
【什么时候用】
- 用户想知道沙盒是否已经安装 Python / Node / PHP
- 运行项目前确认语言运行时是否齐全

【返回】
- python / node / php 的主次版本号；未安装为 null
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'distro': <String, dynamic>{
            'type': 'string',
            'description': 'alpine / ubuntu；不填使用当前环境',
          },
        },
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final distro = await _resolveDistro(args['distro']?.toString());
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'distro': distro,
            'runtimes': await SandboxRuntimeInstaller.probe(distro),
          },
        };
      },
    );
  }

  AgentTool _buildRuntimeInstall() {
    return AgentTool(
      name: 'sandbox_runtime_install',
      description: '一键安装沙盒内 Python、Node.js、PHP 运行环境',
      usageGuide: '''
【什么时候用】
- 用户明确要求一键准备 Python / Node / PHP
- sandbox_runtime_status 显示缺少常用运行时

【规则】
- 这是长任务，立即返回 jobId
- 后续使用 sandbox_job 轮询
- 安装失败时读取输出并检查软件源/网络
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'distro': <String, dynamic>{
            'type': 'string',
            'description': 'alpine / ubuntu；不填使用当前环境',
          },
        },
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final distro = await _resolveDistro(args['distro']?.toString());
        final job = SandboxRuntimeInstaller.submitInstall(distro);
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'jobId': job.id,
            'status': job.status,
            'distro': distro,
          },
        };
      },
    );
  }

  AgentTool _buildServiceLogs() {
    return AgentTool(
      name: 'sandbox_service_logs',
      description: '读取沙盒常驻服务的最近运行日志',
      usageGuide: '''
【什么时候用】
- 服务启动失败、探活失败、运行没有输出
- 用户询问服务日志

【参数】
- serviceId：列表中的 id，也兼容唯一名称
- lines：返回末尾行数，默认 200，最大 500
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'serviceId': <String, dynamic>{
            'type': 'string',
            'description': '服务 id 或唯一名称',
          },
          'lines': <String, dynamic>{
            'type': 'number',
            'description': '返回末尾行数，默认 200',
          },
        },
        'required': <String>['serviceId'],
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final service = _findService(args['serviceId']?.toString());
        if (service == null) {
          return _failure('服务不存在');
        }
        final lines = (int.tryParse('${args['lines']}') ?? 200)
            .clamp(1, 500)
            .toInt();
        final all = SandboxServiceManager.instance.stateOf(service.id).logs;
        final start = all.length > lines ? all.length - lines : 0;
        return <String, dynamic>{
          'is_success': true,
          'verified_data': <String, dynamic>{
            'serviceId': service.id,
            'name': service.name,
            'status': SandboxServiceManager.instance.statusOf(service.id).label,
            'logs': all.sublist(start),
          },
        };
      },
    );
  }

  AgentTool _buildServiceCreate() {
    return AgentTool(
      name: 'sandbox_service_create',
      description: '把一条沙盒命令注册为常驻服务',
      usageGuide: '''
【什么时候用】
- 已通过 sandbox_exec 验证命令可以正常运行
- 用户要求把命令保存成可启停、可看日志的沙盒服务

【参数】
- name：服务名称，必须唯一
- command：沙盒内 command
- distro：所属发行版，可选
- port：有 HTTP/TCP 服务时填写，用于探活
- autoStart：是否随沙盒页启动，默认 false
- keepAlive：是否进入 Android 前台保活，默认 true
- startNow：创建后是否立即启动，默认 false

【规则】
- 创建前必须先用 sandbox_exec 验证命令
- 长驻程序必须以前台模式运行，不要 daemon 到后台后立刻退出
- 不要在命令末尾使用 &，否则管理器无法跟踪进程
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'name': <String, dynamic>{
            'type': 'string',
            'description': '唯一服务名称',
          },
          'command': <String, dynamic>{
            'type': 'string',
            'description': '沙盒内启动命令',
          },
          'distro': <String, dynamic>{
            'type': 'string',
            'description': 'alpine / ubuntu；不填使用当前环境',
          },
          'port': <String, dynamic>{
            'type': 'number',
            'description': '可选服务端口',
          },
          'autoStart': <String, dynamic>{
            'type': 'boolean',
            'description': '是否自动启动，默认 false',
          },
          'keepAlive': <String, dynamic>{
            'type': 'boolean',
            'description': '是否后台保活，默认 true',
          },
          'startNow': <String, dynamic>{
            'type': 'boolean',
            'description': '是否创建后立即启动，默认 false',
          },
        },
        'required': <String>['name', 'command'],
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final name = args['name']?.toString().trim() ?? '';
        final command = args['command']?.toString().trim() ?? '';
        if (name.isEmpty || command.isEmpty) {
          return _failure('name 和 command 不能为空');
        }
        if (SandboxServiceStore.getAll().any((item) => item.name == name)) {
          return _failure('服务名称已存在：$name');
        }
        final distro = await _resolveDistro(args['distro']?.toString());
        final rawPort = args['port']?.toString().trim() ?? '';
        final portValue = int.tryParse(rawPort);
        if (rawPort.isNotEmpty &&
            (portValue == null || portValue <= 0 || portValue > 65535)) {
          return _failure('port 必须在 1-65535 之间');
        }
        final port = portValue != null && portValue > 0 && portValue <= 65535
            ? portValue
            : null;
        final service = SandboxService(
          id: 'sbx-${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          distroId: distro,
          command: command,
          port: port,
          remark: '由 AI 创建',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          autostart: args['autoStart']?.toString() == 'true',
          keepAlive: args['keepAlive']?.toString() != 'false',
        );
        await SandboxServiceStore.addOrUpdate(service);
        if (args['startNow']?.toString() == 'true') {
          try {
            await _startService(service);
          } catch (error) {
            return _failure('服务已创建，但启动失败：$error');
          }
        }
        return <String, dynamic>{
          'is_success': true,
          'verified_data': _serviceJson(service),
        };
      },
    );
  }

  AgentTool _buildServiceControl() {
    return AgentTool(
      name: 'sandbox_service_control',
      description: '启动、停止或重启一个沙盒常驻服务',
      usageGuide: '''
【什么时候用】
- 用户明确要求启动、停止或重启沙盒服务

【参数】
- serviceId：服务 id 或唯一名称
- action：start / stop / restart

【规则】
- 启动使用服务记录的发行版；旧服务未记录时使用当前环境
- 停止或重启失败时依据服务日志排查
- 不要用该工具删除服务或卸载 rootfs
''',
      parameters: const <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'serviceId': <String, dynamic>{
            'type': 'string',
            'description': '服务 id 或唯一名称',
          },
          'action': <String, dynamic>{
            'type': 'string',
            'description': 'start / stop / restart',
          },
        },
        'required': <String>['serviceId', 'action'],
      },
      execute: (args) async {
        if (!SandboxPref.aiControlEnabled) {
          return _controlDisabled();
        }
        final service = _findService(args['serviceId']?.toString());
        if (service == null) {
          return _failure('服务不存在');
        }
        final action = args['action']?.toString().trim().toLowerCase() ?? '';
        try {
          switch (action) {
            case 'start':
              await _startService(service);
            case 'stop':
              await SandboxServiceManager.instance.stop(service.id);
            case 'restart':
              await SandboxServiceManager.instance.stop(service.id);
              await _startService(service);
            default:
              return _failure('action 仅支持 start / stop / restart');
          }
        } catch (error) {
          return _failure('服务操作失败：$error');
        }
        return <String, dynamic>{
          'is_success': true,
          'verified_data': _serviceJson(service),
        };
      },
    );
  }

  Future<String> _resolveDistro(String? requested) async {
    final value = requested?.trim() ?? '';
    final distro = value.isEmpty
        ? await RootfsManager.instance.currentInstalledDistro()
        : value;
    if (distro == null || distro.isEmpty) {
      throw StateError('没有可用的沙盒环境，请先安装 Alpine 或 Ubuntu');
    }
    if (!kDistros.any((item) => item.id == distro)) {
      throw ArgumentError('不支持的发行版：$distro');
    }
    if (!await RootfsManager.instance.isInstalled(distro)) {
      throw StateError('沙盒环境未安装：$distro');
    }
    return distro;
  }

  Future<void> _startService(SandboxService service) async {
    final distro =
        service.distroId ??
        await RootfsManager.instance.currentInstalledDistro();
    if (distro == null || distro.isEmpty) {
      throw StateError('没有可用的沙盒环境');
    }
    if (!await RootfsManager.instance.isInstalled(distro)) {
      throw StateError('服务所属环境未安装：$distro');
    }
    await SandboxServiceManager.instance.start(
      service,
      distroId: distro,
      healthType: service.port != null && service.port! > 0
          ? SandboxHealthType.tcp
          : SandboxHealthType.process,
    );
  }

  SandboxService? _findService(String? idOrName) {
    final value = idOrName?.trim() ?? '';
    if (value.isEmpty) return null;
    final services = SandboxServiceStore.getAll();
    for (final service in services) {
      if (service.id == value) return service;
    }
    final named = services.where((service) => service.name == value).toList();
    return named.length == 1 ? named.single : null;
  }

  Map<String, dynamic> _serviceJson(SandboxService service) {
    final state = SandboxServiceManager.instance.stateOf(service.id);
    return <String, dynamic>{
      'id': service.id,
      'name': service.name,
      'distroId': service.distroId,
      'port': service.port,
      'status': state.status.label,
      'pid': state.pid,
      'lastError': state.lastError,
      'autostart': service.autostart,
      'keepAlive': service.keepAlive,
    };
  }

  Map<String, dynamic> _controlDisabled() {
    return _failure('AI 沙盒控制未开启，请先在 Linux 沙盒页打开“允许 AI 控制”');
  }

  Map<String, dynamic> _failure(String message) {
    return <String, dynamic>{
      'is_success': false,
      'error_msg': message,
    };
  }
}
