/// 飞牛影视服务器配置模型
class FnosServer {
  final String id;
  final String name;
  final String baseUrl;
  final String? userId;
  final String? username;
  final String? password;
  final bool authExpired;
  bool isDefault;

  FnosServer({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.userId,
    this.username,
    this.password,
    this.authExpired = false,
    this.isDefault = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'userId': userId,
        'username': username,
        'password': password,
        'authExpired': authExpired,
        'isDefault': isDefault,
      };

  factory FnosServer.fromJson(Map<String, dynamic> json) => FnosServer(
        id: json['id'] as String,
        name: json['name'] as String,
        baseUrl: json['baseUrl'] as String,
        userId: json['userId'] as String?,
        username: json['username'] as String?,
        password: json['password'] as String?,
        authExpired: json['authExpired'] as bool? ?? false,
        isDefault: json['isDefault'] as bool? ?? false,
      );

  FnosServer copyWith({
    String? userId,
    String? username,
    String? password,
    bool? authExpired,
    bool? isDefault,
  }) =>
      FnosServer(
        id: id,
        name: name,
        baseUrl: baseUrl,
        userId: userId ?? this.userId,
        username: username ?? this.username,
        password: password ?? this.password,
        authExpired: authExpired ?? this.authExpired,
        isDefault: isDefault ?? this.isDefault,
      );
}
