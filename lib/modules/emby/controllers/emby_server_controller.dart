import 'package:get/get.dart';
import 'package:uuid/uuid.dart';
import 'package:yuanying/core/constants/storage_keys.dart';
import 'package:yuanying/modules/emby/models/emby_server_model.dart';
import 'package:yuanying/modules/emby/services/emby_api_service.dart';
import 'package:yuanying/utils/storage_manager.dart';

class EmbyServerController extends GetxController {
  final RxList<EmbyServer> servers = <EmbyServer>[].obs;
  final RxString currentServerId = ''.obs;
  late final EmbyApiService apiService;

  final Map<String, Future<String?>> _refreshInFlight = {};
  final Map<String, String> _supersededTokens = {};

  EmbyServerController() {
    apiService = EmbyApiService(onUnauthorized: refreshSessionForRequest);
  }

  EmbyServer? get currentServer {
    if (currentServerId.isNotEmpty &&
        servers.any((s) => s.id == currentServerId.value)) {
      return servers.firstWhere((s) => s.id == currentServerId.value);
    }
    if (servers.isNotEmpty) {
      final def = servers.firstWhere(
        (s) => s.isDefault,
        orElse: () => servers.first,
      );
      currentServerId.value = def.id;
      return def;
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    _loadFromStorage();
  }

  void _loadFromStorage() {
    final list =
        StorageManager.getSetting<List<dynamic>>(EmbyStorageKeys.servers) ?? [];
    servers.assignAll(
      list.map((e) => EmbyServer.fromJson(Map<String, dynamic>.from(e))),
    );
    final savedId =
        StorageManager.getSetting<String>(EmbyStorageKeys.currentServerId) ??
            '';
    if (servers.any((s) => s.id == savedId)) {
      currentServerId.value = savedId;
    } else if (servers.isNotEmpty) {
      currentServerId.value = servers.first.id;
      _saveCurrentId();
    }
    servers.refresh();
  }

  void _saveToStorage() {
    StorageManager.setSetting(
      EmbyStorageKeys.servers,
      servers.map((s) => s.toJson()).toList(),
    );
  }

  void _saveCurrentId() {
    StorageManager.setSetting(
      EmbyStorageKeys.currentServerId,
      currentServerId.value,
    );
  }

  Future<void> addServer(String name, String baseUrl) async {
    var url = baseUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    final server = EmbyServer(
      id: const Uuid().v4(),
      name: name.trim(),
      baseUrl: url,
      isDefault: servers.isEmpty,
    );
    servers.add(server);
    _saveToStorage();
    if (servers.length == 1) {
      currentServerId.value = server.id;
      _saveCurrentId();
    }
    servers.refresh();
  }

  Future<void> deleteServer(String id) async {
    servers.removeWhere((s) => s.id == id);
    _saveToStorage();
    if (currentServerId.value == id) {
      currentServerId.value = servers.isNotEmpty ? servers.first.id : '';
      _saveCurrentId();
    }
    servers.refresh();
    await StorageManager.deleteSetting('${EmbyStorageKeys.tokenPrefix}$id');
    _refreshInFlight.remove(id);
    _supersededTokens.removeWhere((_, serverId) => serverId == id);
  }

  Future<void> setDefault(String id) async {
    for (final s in servers) {
      s.isDefault = s.id == id;
    }
    currentServerId.value = id;
    _saveToStorage();
    _saveCurrentId();
    servers.refresh();
  }

  Future<void> updateServerCredentials(
    String id,
    String userId,
    String username, {
    String? password,
  }) async {
    final index = servers.indexWhere((s) => s.id == id);
    if (index != -1) {
      servers[index] = servers[index].copyWith(
        userId: userId,
        username: username,
        password: password,
        authExpired: false,
      );
      _saveToStorage();
      servers.refresh();
    }
  }

  // ----- Token 管理 -----
  String? getToken(String serverId) {
    return StorageManager.getSetting<String>(
      '${EmbyStorageKeys.tokenPrefix}$serverId',
    );
  }

  Future<void> saveToken(String serverId, String token) async {
    await StorageManager.setSetting(
      '${EmbyStorageKeys.tokenPrefix}$serverId',
      token,
    );
  }

  Future<void> deleteToken(String serverId) async {
    await StorageManager.deleteSetting(
      '${EmbyStorageKeys.tokenPrefix}$serverId',
    );
  }

  // ----- 便捷方法：检查是否已登录 -----
  bool isLoggedIn(String serverId) => getToken(serverId) != null;

  bool isAuthExpired(String serverId) {
    final index = servers.indexWhere((s) => s.id == serverId);
    return index != -1 && servers[index].authExpired;
  }

  Future<bool> login({
    required String serverId,
    required String username,
    required String password,
  }) async {
    final index = servers.indexWhere((s) => s.id == serverId);
    if (index == -1) return false;

    final result = await apiService.authenticateByName(
      baseUrl: servers[index].baseUrl,
      username: username,
      password: password,
    );
    final token = result['AccessToken']?.toString();
    final user = result['User'];
    if (token == null || token.isEmpty || user is! Map) return false;

    final userId = user['Id']?.toString();
    final resolvedUsername = user['Name']?.toString() ?? username;
    if (userId == null || userId.isEmpty) return false;

    await saveToken(serverId, token);
    await updateServerCredentials(
      serverId,
      userId,
      resolvedUsername,
      password: password,
    );
    return true;
  }

  /// API 请求收到未授权时调用。同一账号的并发请求共享一次重新登录。
  Future<String?> refreshSessionForRequest(
    String requestUrl,
    String rejectedToken,
  ) async {
    final serverId = _findServerId(requestUrl, rejectedToken);
    if (serverId == null) return null;
    _rememberSupersededToken(rejectedToken, serverId);

    final currentToken = getToken(serverId);
    if (currentToken != null &&
        currentToken.isNotEmpty &&
        currentToken != rejectedToken) {
      return currentToken;
    }

    final running = _refreshInFlight[serverId];
    if (running != null) return running;

    final refresh = _reauthenticate(serverId, rejectedToken);
    _refreshInFlight[serverId] = refresh;
    try {
      return await refresh;
    } finally {
      if (identical(_refreshInFlight[serverId], refresh)) {
        _refreshInFlight.remove(serverId);
      }
    }
  }

  Future<String?> _reauthenticate(
    String serverId,
    String rejectedToken,
  ) async {
    final index = servers.indexWhere((s) => s.id == serverId);
    if (index == -1) return null;
    final server = servers[index];
    final username = server.username?.trim();
    final password = server.password;

    if (username == null || username.isEmpty || password == null) {
      await _markAuthExpired(serverId);
      return null;
    }

    try {
      final result = await apiService.authenticateByName(
        baseUrl: server.baseUrl,
        username: username,
        password: password,
      );
      final token = result['AccessToken']?.toString();
      final user = result['User'];
      if (token == null || token.isEmpty || user is! Map) {
        await _markAuthExpired(serverId);
        return null;
      }

      final userId = user['Id']?.toString();
      final resolvedUsername = user['Name']?.toString() ?? username;
      if (userId == null || userId.isEmpty) {
        await _markAuthExpired(serverId);
        return null;
      }

      await saveToken(serverId, token);
      await updateServerCredentials(
        serverId,
        userId,
        resolvedUsername,
        password: password,
      );
      _rememberSupersededToken(rejectedToken, serverId);
      return token;
    } catch (_) {
      await _markAuthExpired(serverId);
      return null;
    }
  }

  String? _findServerId(String requestUrl, String rejectedToken) {
    final supersededBy = _supersededTokens[rejectedToken];
    if (supersededBy != null &&
        servers.any((server) => server.id == supersededBy)) {
      return supersededBy;
    }

    for (final server in servers) {
      if (getToken(server.id) == rejectedToken) return server.id;
    }

    final normalizedRequest = _withoutTrailingSlash(requestUrl);
    final matching = servers.where((server) {
      final baseUrl = _withoutTrailingSlash(server.baseUrl);
      return normalizedRequest == baseUrl ||
          normalizedRequest.startsWith('$baseUrl/');
    }).toList();
    return matching.length == 1 ? matching.single.id : null;
  }

  void _rememberSupersededToken(String rejectedToken, String serverId) {
    _supersededTokens[rejectedToken] = serverId;
    if (_supersededTokens.length > 32) {
      _supersededTokens.remove(_supersededTokens.keys.first);
    }
  }

  Future<void> _markAuthExpired(String serverId) async {
    final index = servers.indexWhere((s) => s.id == serverId);
    if (index == -1) return;
    servers[index] = servers[index].copyWith(authExpired: true);
    _saveToStorage();
    servers.refresh();
  }

  String _withoutTrailingSlash(String value) {
    final withoutQuery = value.split('#').first.split('?').first;
    return withoutQuery.endsWith('/')
        ? withoutQuery.substring(0, withoutQuery.length - 1)
        : withoutQuery;
  }

  // ----- 退出登录（清除 Token 和用户信息，但保留服务器配置） -----
  Future<void> logout(String serverId) async {
    // 1. 删除 Token
    await deleteToken(serverId);

    // 2. 清除该服务器的用户绑定信息（userId / username）
    final index = servers.indexWhere((s) => s.id == serverId);
    if (index != -1) {
      servers[index] = EmbyServer(
        id: servers[index].id,
        name: servers[index].name,
        baseUrl: servers[index].baseUrl,
        userId: null, // 清除
        username: null, // 清除
        authExpired: false,
        isDefault: servers[index].isDefault,
      );
      _saveToStorage();
      servers.refresh();
    }
  }
}
