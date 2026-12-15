import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// NetworkImage 使用 `headers.add` 会与 HttpClient 默认 UA 叠加，部分 CDN
/// 会因重复 User-Agent 返回 403。这里按海阔/Glide 语义用 `set` 单值发送。
@immutable
class HeaderNetworkImage extends ImageProvider<HeaderNetworkImage> {
  const HeaderNetworkImage(
    this.url, {
    this.headers = const {},
    this.scale = 1.0,
  });

  final String url;
  final Map<String, String> headers;
  final double scale;

  @override
  Future<HeaderNetworkImage> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<HeaderNetworkImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    HeaderNetworkImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: key.url,
    );
  }

  Future<ui.Codec> _loadAsync(
    HeaderNetworkImage key,
    ImageDecoderCallback decode,
  ) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(key.url));
      key.headers.forEach(request.headers.set);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw Exception(
          'HTTP request failed, statusCode: ${response.statusCode}, ${key.url}',
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        throw Exception('NetworkImage is an empty file: ${key.url}');
      }
      return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } finally {
      client.close(force: true);
    }
  }

  @override
  bool operator ==(Object other) {
    return other is HeaderNetworkImage &&
        other.url == url &&
        other.scale == scale &&
        mapEquals(other.headers, headers);
  }

  @override
  int get hashCode =>
      Object.hash(url, scale, Object.hashAllUnordered(headers.entries));
}
