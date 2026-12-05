class PhonePushPendingLiveConfigData {
  const PhonePushPendingLiveConfigData({
    required this.name,
    required this.url,
    this.ua = '',
    this.epg = '',
    this.logo = '',
  });

  final String name;
  final String url;
  final String ua;
  final String epg;
  final String logo;
}

class PhonePushPendingLiveConfig {
  PhonePushPendingLiveConfig._();

  static PhonePushPendingLiveConfigData? _pending;

  static void put({
    required String name,
    required String url,
    String ua = '',
    String epg = '',
    String logo = '',
  }) {
    _pending = PhonePushPendingLiveConfigData(
      name: name.isEmpty ? '手机推送直播源' : name,
      url: url,
      ua: ua,
      epg: epg,
      logo: logo,
    );
  }

  static PhonePushPendingLiveConfigData? peek() => _pending;

  static void discard() {
    _pending = null;
  }

  static PhonePushPendingLiveConfigData? consume() {
    final value = _pending;
    _pending = null;
    return value;
  }
}
