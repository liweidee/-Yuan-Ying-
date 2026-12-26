String detectWebMediaType(String url) {
  final lower = url.toLowerCase();
  if (lower.contains('.m3u8')) return 'm3u8';
  if (lower.contains('.mpd')) return 'mpd';
  if (lower.contains('.mp4')) return 'mp4';
  if (lower.contains('.flv')) return 'flv';
  if (lower.contains('.m4v')) return 'm4v';
  if (lower.contains('.mkv')) return 'mkv';
  if (lower.contains('.mov')) return 'mov';
  if (lower.contains('.webm')) return 'webm';
  if (lower.contains('.ts')) return 'ts';
  if (lower.contains('.mp3')) return 'mp3';
  if (lower.contains('.m4a')) return 'm4a';
  if (lower.contains('.aac')) return 'aac';
  if (lower.contains('.flac')) return 'flac';
  if (lower.contains('.wav')) return 'wav';
  if (lower.contains('.ogg')) return 'ogg';
  if (lower.contains('.opus')) return 'opus';
  if (lower.contains('/audio/') || lower.contains('mime=audio')) return 'audio';
  return 'video';
}

bool isWebMediaUrl(String url) {
  final lower = url.toLowerCase();
  if (lower.startsWith('blob:') ||
      lower.startsWith('data:') ||
      lower.startsWith('javascript:')) {
    return false;
  }
  return RegExp(
        r'\.(m3u8|mpd|mp4|flv|m4v|mkv|mov|webm|ts|mp3|m4a|aac|flac|wav|ogg|opus)(\?|#|$)',
      ).hasMatch(lower) ||
      lower.contains('videoplayback') ||
      lower.contains('mime=video%2f') ||
      lower.contains('mime=audio%2f') ||
      lower.contains('/video/stream') ||
      lower.contains('/audio/');
}

bool isAudioWebMediaUrl(String url) {
  final lower = url.toLowerCase();
  return RegExp(r'\.(mp3|m4a|aac|flac|wav|ogg|opus)(\?|#|$)').hasMatch(lower) ||
      lower.contains('/audio/') ||
      lower.contains('mime=audio');
}

int webMediaTypePriority(String type) {
  return switch (type) {
    'm3u8' => 100,
    'mpd' => 90,
    'mp4' => 80,
    'flv' => 70,
    'm4v' => 65,
    'mkv' => 60,
    'mov' => 55,
    'webm' => 50,
    'video' => 40,
    'mp3' || 'm4a' || 'aac' || 'flac' || 'wav' || 'ogg' || 'opus' => 35,
    'audio' => 30,
    'ts' => 10,
    _ => 0,
  };
}

List<Map<String, dynamic>> prioritizeSniffedMedia(
  Iterable<Map<String, dynamic>> videos,
) {
  final indexed = videos.indexed.toList();
  final hasManifest = indexed.any((entry) {
    final type = detectWebMediaType(entry.$2['url'] ?? '');
    return type == 'm3u8' || type == 'mpd';
  });
  final filtered =
      indexed.where((entry) {
        if (!hasManifest) return true;
        return detectWebMediaType(entry.$2['url'] ?? '') != 'ts';
      }).toList()..sort((left, right) {
        final leftPriority = webMediaTypePriority(
          detectWebMediaType(left.$2['url'] ?? ''),
        );
        final rightPriority = webMediaTypePriority(
          detectWebMediaType(right.$2['url'] ?? ''),
        );
        final priority = rightPriority.compareTo(leftPriority);
        return priority != 0 ? priority : left.$1.compareTo(right.$1);
      });
  return filtered.map((entry) => entry.$2).toList();
}

/// 将 WebView/JavaScript 捕获的请求头转换为可安全传递的字符串映射。
///
/// 同名请求头大小写不敏感，后者覆盖前者；空值和含控制字符的值会被丢弃。
/// 这里只负责清洗，不记录或输出请求头，避免 Cookie、Authorization 泄露。
Map<String, String> normalizeWebRequestHeaders(Object? raw) {
  if (raw is! Map || raw.isEmpty) return <String, String>{};

  final result = <String, String>{};
  for (final entry in raw.entries) {
    final name = entry.key.toString().trim();
    if (name.isEmpty) continue;

    final value = entry.value
        .toString()
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (value.isEmpty) continue;

    String? existingKey;
    for (final key in result.keys) {
      if (key.toLowerCase() == name.toLowerCase()) {
        existingKey = key;
        break;
      }
    }
    result[existingKey ?? name] = value;
  }
  return result;
}
