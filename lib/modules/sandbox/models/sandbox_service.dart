// lib/modules/sandbox/models/sandbox_service.dart
class SandboxService {
  final String id;
  final String name;
  final String? distroId;

  /// 在沙盒内执行的命令，如 "cd /srv && node app.js --port 5757"
  final String command;

  /// 端口（选填）：填了之后做 TCP 探活 + 支持"打开 Web"
  final int? port;

  /// 备注
  final String? remark;

  final int createdAtMs;

  /// 自启动（App 冷启动时自动拉起）
  final bool autostart;

  /// 是否进入 Android 前台服务保活。
  ///
  /// 旧数据没有该字段时按 true 处理，保持既有行为。
  final bool keepAlive;

  const SandboxService({
    required this.id,
    required this.name,
    required this.command,
    this.distroId,
    this.port,
    this.remark,
    required this.createdAtMs,
    this.autostart = false,
    this.keepAlive = true,
  });

  factory SandboxService.fromJson(Map<String, dynamic> json) {
    return SandboxService(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      distroId: json['distroId']?.toString(),
      command: json['command']?.toString() ?? '',
      port: (json['port'] is num) ? (json['port'] as num).toInt() : null,
      remark: json['remark']?.toString(),
      createdAtMs: (json['createdAtMs'] is num)
          ? (json['createdAtMs'] as num).toInt()
          : 0,
      autostart: json['autostart'] == true,
      keepAlive: json['keepAlive'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'distroId': distroId,
    'command': command,
    'port': port,
    'remark': remark,
    'createdAtMs': createdAtMs,
    'autostart': autostart,
    'keepAlive': keepAlive,
  };

  SandboxService copyWith({
    String? name,
    String? command,
    String? distroId,
    int? port,
    String? remark,
    bool? autostart,
    bool? keepAlive,
  }) {
    return SandboxService(
      id: id,
      name: name ?? this.name,
      distroId: distroId ?? this.distroId,
      command: command ?? this.command,
      port: port ?? this.port,
      remark: remark ?? this.remark,
      createdAtMs: createdAtMs,
      autostart: autostart ?? this.autostart,
      keepAlive: keepAlive ?? this.keepAlive,
    );
  }
}
