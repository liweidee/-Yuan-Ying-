/// 直链视频详情页的可选逐集解析器。
///
/// 参数是 [Episode.url] 中保存的稳定 sourceId；返回：
/// `{url: 真实视频地址, headers: Map<String, String>}`。
typedef DirectVideoEpisodeResolver =
    Future<Map<String, dynamic>?> Function(String sourceId);
