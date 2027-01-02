import 'dart:math';

class PanAccount {
  final String id;
  final String provider;
  final String customName;
  final String nickname;
  final Map<String, dynamic> auth;
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool needsLogin;

  const PanAccount({
    required this.id,
    required this.provider,
    this.customName = '',
    this.nickname = '',
    required this.auth,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.needsLogin = false,
  });

  String get displayName => customName.trim().isNotEmpty
      ? customName.trim()
      : nickname.trim().isNotEmpty
      ? nickname.trim()
      : provider;

  PanAccount copyWith({
    String? customName,
    String? nickname,
    Map<String, dynamic>? auth,
    int? revision,
    DateTime? updatedAt,
    bool? needsLogin,
  }) => PanAccount(
    id: id,
    provider: provider,
    customName: customName ?? this.customName,
    nickname: nickname ?? this.nickname,
    auth: auth ?? this.auth,
    revision: revision ?? this.revision,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    needsLogin: needsLogin ?? this.needsLogin,
  );

  factory PanAccount.fromJson(Map<dynamic, dynamic> json) {
    final rawAuth = json['auth'];
    return PanAccount(
      id: json['id']?.toString() ?? '',
      provider: json['provider']?.toString() ?? '',
      customName: json['customName']?.toString() ?? '',
      nickname: json['nickname']?.toString() ?? '',
      auth: rawAuth is Map
          ? Map<String, dynamic>.from(rawAuth)
          : const <String, dynamic>{},
      revision: json['revision'] is num ? (json['revision'] as num).toInt() : 0,
      createdAt:
          _date(json['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt:
          _date(json['updatedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      needsLogin: json['needsLogin'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'customName': customName,
    'nickname': nickname,
    'auth': auth,
    'revision': revision,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'needsLogin': needsLogin,
  };

  static DateTime? _date(dynamic value) {
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return null;
  }
}

String newPanAccountId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
