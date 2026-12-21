part of 'hiker_host_bridge.dart';

/// Hiker Host Bridge 的持久 Item、临时变量、全局 Map 与 Cookie 状态。
class HikerHostStateStore {
  HikerHostStateStore({required this.settingsBox});

  final Box<dynamic> settingsBox;
  static final Map<String, Map<String, String>> _cookies = {};
  static final Map<String, Object?> _globalMap = {};

  Object? getStored(String key, Object? fallback) {
    return settingsBox.get(key) ?? fallback;
  }

  Future<void> setStored(String key, Object? value) async {
    if (value == null) {
      await settingsBox.delete(key);
    } else {
      await settingsBox.put(key, value);
    }
  }

  String getVariable(String key, Object? fallback) {
    return HikerRuntimeVariables.get(key, fallback);
  }

  void putVariable(String key, Object? value) {
    HikerRuntimeVariables.put(key, value);
  }

  void clearVariable(String key) {
    HikerRuntimeVariables.clear(key);
  }

  List<String> listMyVarKeys(String ruleTitle) {
    return HikerRuntimeVariables.keysWithPrefix(
      'hiker.var.my.$ruleTitle@',
    );
  }

  bool hasGlobal(String key) => _globalMap.containsKey(key);

  Object? getGlobal(String key) => _globalMap[key];

  Object? putGlobal(String key, Object? value) {
    _globalMap[key] = value;
    return value;
  }

  Object? removeGlobal(String key) => _globalMap.remove(key);

  List<Map<String, Object?>> globalEntries() {
    return [
      for (final entry in _globalMap.entries)
        {'key': entry.key, 'value': entry.value},
    ];
  }

  void storeCookie(String host, String rawCookie) {
    final first = rawCookie.split(';').first.trim();
    final separator = first.indexOf('=');
    if (separator <= 0) return;
    final name = first.substring(0, separator).trim();
    final value = first.substring(separator + 1).trim();
    if (name.isEmpty) return;
    _cookies.putIfAbsent(host, () => {})[name] = value;
  }

  String cookieHeader(String host) {
    final jar = _cookies[host];
    if (jar == null || jar.isEmpty) return '';
    return jar.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
  }
}
