class PhonePushPendingConfig {
  PhonePushPendingConfig._();

  static (String, String)? _pending;

  static void put(String name, String url) {
    _pending = (name.isEmpty ? '手机推送接口' : name, url);
  }

  static (String, String)? peek() => _pending;

  static void discard() {
    _pending = null;
  }

  static (String, String)? consume() {
    final value = _pending;
    _pending = null;
    return value;
  }
}
