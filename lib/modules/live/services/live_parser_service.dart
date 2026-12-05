// lib/modules/live/services/live_parser_service.dart
import 'dart:convert';

import 'package:yuanying/modules/live/models/live_channel.dart';

class LiveParserService {
  static const ffmpegSchemePrefixes = [
    'rtp',
    'rtmp',
    'rtsp',
    'srt',
    'udp',
  ];

  static const sniffSchemePrefixes = ['webview://', 'video://'];

  static bool isSupportedUrl(String url) {
    if (url.startsWith('http')) return true;
    final lower = url.toLowerCase();
    return ffmpegSchemePrefixes.any(lower.startsWith) ||
        sniffSchemePrefixes.any(lower.startsWith);
  }

  static String stripSniffScheme(String url) {
    for (final prefix in sniffSchemePrefixes) {
      if (url.length > prefix.length && url.startsWith(prefix)) {
        final bare = url.substring(prefix.length);
        return bare.startsWith('http') ? bare : 'https://$bare';
      }
    }
    return url;
  }

  static bool isSniffUrl(String url) =>
      sniffSchemePrefixes.any((prefix) => url.startsWith(prefix));

  /// 解析 TVBox 标准 .txt 格式
  static List<LiveChannel> parseTvBoxTxt(String content) {
    final groups = <String, List<LiveChannel>>{};
    final order = <String>[];
    var currentGroup = '默认分组';

    for (final rawLine in content.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('//') || line.startsWith('#EXT')) continue;

      // 标准 TVBox 分组：央视,#genre#；兼容旧版 #genre#央视。
      if (line.endsWith(',#genre#')) {
        currentGroup = line
            .substring(0, line.length - ',#genre#'.length)
            .trim();
        if (currentGroup.isEmpty) currentGroup = '默认分组';
        continue;
      }
      if (line.startsWith('#genre#')) {
        final name = line.substring('#genre#'.length).trim();
        currentGroup = name.isEmpty ? '默认分组' : name;
        continue;
      }

      final separator = line.indexOf(',');
      if (separator <= 0) continue;
      final name = line.substring(0, separator).trim();
      final urls = line
          .substring(separator + 1)
          .split(RegExp(r'[，,]'))
          .map((url) => url.trim())
          .where(isSupportedUrl)
          .toList();
      if (name.isEmpty || urls.isEmpty) continue;
      _addToGroup(
        groups,
        order,
        currentGroup,
        LiveChannel(name: name, urls: urls, group: currentGroup),
      );
    }
    return _flatten(groups, order);
  }

  /// 解析标准 M3U 格式
  static List<LiveChannel> parseM3U(String content) {
    final groups = <String, List<LiveChannel>>{};
    final order = <String>[];
    String? currentName;
    String? currentGroup;
    String? currentTvgId;
    String? currentTvgName;
    String? currentLogo;

    for (final rawLine in content.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        // 频道名：最后一个逗号后的内容
        final nameMatch = RegExp(r',([^,]+)$').firstMatch(line);
        currentName = nameMatch?.group(1)?.trim() ?? '未知频道';

        // group-title
        final groupMatch = RegExp(r'group-title="([^"]+)"').firstMatch(line);
        currentGroup = groupMatch?.group(1)?.trim();

        // tvg-id
        final tvgIdMatch = RegExp(r'tvg-id="([^"]*)"').firstMatch(line);
        currentTvgId = tvgIdMatch?.group(1)?.trim();

        // tvg-name
        final tvgNameMatch = RegExp(r'tvg-name="([^"]*)"').firstMatch(line);
        currentTvgName = tvgNameMatch?.group(1)?.trim();

        // tvg-logo
        final logoMatch = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line);
        currentLogo = logoMatch?.group(1)?.trim();
      } else if (isSupportedUrl(line)) {
        if (currentName != null) {
          final groupName = currentGroup;
          final group = groupName != null && groupName.isNotEmpty
              ? groupName
              : '默认分组';
          _addToGroup(
            groups,
            order,
            group,
            LiveChannel(
              name: currentName,
              urls: [line],
              group: group,
              logo: (currentLogo != null && currentLogo.isNotEmpty)
                  ? currentLogo
                  : null,
              tvgId: (currentTvgId != null && currentTvgId.isNotEmpty)
                  ? currentTvgId
                  : null,
              tvgName: (currentTvgName != null && currentTvgName.isNotEmpty)
                  ? currentTvgName
                  : null,
            ),
          );
          currentName = null;
          currentGroup = null;
          currentTvgId = null;
          currentTvgName = null;
          currentLogo = null;
        }
      }
    }
    return _flatten(groups, order);
  }

  /// 解析 JSON：urls 数组格式及 lives/data 包装。
  static List<LiveChannel> parseJson(String content) {
    dynamic data;
    try {
      data = jsonDecode(content);
    } on FormatException {
      return const [];
    }
    if (data is Map) data = data['lives'] ?? data['data'];
    if (data is! List) return const [];

    final groups = <String, List<LiveChannel>>{};
    final order = <String>[];
    for (final item in data) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      final rawUrls = item['urls'];
      if (name.isEmpty || rawUrls is! List) continue;
      final urls = rawUrls
          .map((url) => url.toString().trim())
          .where((url) => url.isNotEmpty)
          .toList();
      if (urls.isEmpty) continue;
      final group = item['group']?.toString().trim() ?? '';
      final groupName = group.isEmpty ? '默认分组' : group;
      _addToGroup(
        groups,
        order,
        groupName,
        LiveChannel(name: name, urls: urls, group: groupName),
      );
    }
    return _flatten(groups, order);
  }

  /// 自动检测格式（根据内容特征）
  static String detectFormat(String content) {
    final trimmed = content.trimLeft();
    if (trimmed.startsWith('#EXTM3U') || trimmed.startsWith('#EXTINF:')) {
      return 'm3u';
    }
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) return 'json';
    // 默认按 txt 处理
    return 'txt';
  }

  /// 统一解析入口
  static List<LiveChannel> parse(String content, {String? format}) {
    format ??= detectFormat(content);
    if (format == 'm3u') {
      return _mergeCrossGroup(parseM3U(content));
    } else if (format == 'json') {
      final parsed = parseJson(content);
      if (parsed.isEmpty &&
          !content.trimLeft().startsWith('[') &&
          !content.trimLeft().startsWith('{')) {
        return _mergeCrossGroup(parseTvBoxTxt(content));
      }
      return _mergeCrossGroup(parsed);
    } else {
      return _mergeCrossGroup(parseTvBoxTxt(content));
    }
  }

  static void _addToGroup(
    Map<String, List<LiveChannel>> groups,
    List<String> order,
    String group,
    LiveChannel channel,
  ) {
    final channels = groups.putIfAbsent(group, () {
      order.add(group);
      return <LiveChannel>[];
    });
    for (final existing in channels) {
      if (existing.name == channel.name) {
        for (final url in channel.urls) {
          if (!existing.urls.contains(url)) existing.urls.add(url);
        }
        return;
      }
    }
    channels.add(channel);
  }

  static List<LiveChannel> _flatten(
    Map<String, List<LiveChannel>> groups,
    List<String> order,
  ) => [
    for (final group in order) ...groups[group]!,
  ];

  static List<LiveChannel> _mergeCrossGroup(List<LiveChannel> channels) {
    final merged = <String, LiveChannel>{};
    final result = <LiveChannel>[];
    for (final channel in channels) {
      final first = merged[channel.name];
      if (first == null) {
        merged[channel.name] = channel;
        result.add(channel);
        continue;
      }
      for (final url in channel.urls) {
        if (!first.urls.contains(url)) first.urls.add(url);
      }
    }
    return result;
  }
}
