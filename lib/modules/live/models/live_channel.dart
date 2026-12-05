// lib/modules/live/models/live_channel.dart
class LiveChannel {
  final String name;
  final List<String> urls;
  final String group;
  final String? logo;
  final String? tvgId;
  final String? tvgName;
  int currentUrlIndex;

  LiveChannel({
    required this.name,
    required List<String> urls,
    this.group = '未分组',
    this.logo,
    this.tvgId,
    this.tvgName,
    this.currentUrlIndex = 0,
  }) : urls = urls.where((url) => url.trim().isNotEmpty).toList();

  /// 兼容旧调用方；新逻辑统一使用 [urls] 和 [currentUrl]。
  String get url => currentUrl;

  String get currentUrl =>
      urls.isEmpty ? '' : urls[currentUrlIndex.clamp(0, urls.length - 1)];

  /// 轮换到下一条线路；已经到末条时返回 false。
  bool rotateUrl() {
    if (currentUrlIndex + 1 >= urls.length) return false;
    currentUrlIndex++;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'urls': urls,
    'url': currentUrl,
    'group': group,
    'logo': logo,
    'tvgId': tvgId,
    'tvgName': tvgName,
  };

  factory LiveChannel.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['urls'];
    final urls = rawUrls is List
        ? rawUrls.map((url) => url.toString()).toList()
        : <String>[if (json['url'] is String) json['url'] as String];
    return LiveChannel(
      name: json['name']?.toString() ?? '',
      urls: urls,
      group: json['group']?.toString() ?? '未分组',
      logo: json['logo']?.toString(),
      tvgId: json['tvgId']?.toString(),
      tvgName: json['tvgName']?.toString(),
    );
  }
}
