import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:path/path.dart' as path;
import 'package:qr/qr.dart';

class HikerQrService {
  const HikerQrService();

  static Uint8List createPng(String text, {int targetSize = 720}) {
    if (text.isEmpty) {
      throw const FormatException('二维码内容不能为空');
    }
    final qrCode = QrCode.fromData(
      data: text,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    const quietZone = 4;
    final moduleCount = qrImage.moduleCount + quietZone * 2;
    final moduleSize = math.max(
      1,
      math.min(16, (targetSize / moduleCount).floor()),
    );
    final size = moduleCount * moduleSize;
    final output = image.Image(
      width: size,
      height: size,
      numChannels: 4,
    );
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        output.setPixelRgba(x, y, 255, 255, 255, 255);
      }
    }
    for (var row = 0; row < qrImage.moduleCount; row++) {
      for (var column = 0; column < qrImage.moduleCount; column++) {
        if (!qrImage.isDark(row, column)) continue;
        final left = (column + quietZone) * moduleSize;
        final top = (row + quietZone) * moduleSize;
        for (var y = top; y < top + moduleSize; y++) {
          for (var x = left; x < left + moduleSize; x++) {
            output.setPixelRgba(x, y, 0, 0, 0, 255);
          }
        }
      }
    }
    return Uint8List.fromList(image.encodePng(output));
  }

  static Future<String> createFile(
    Directory root,
    String text, {
    int targetSize = 720,
  }) async {
    if (text.trim().isEmpty) return 'toast://二维码内容不能为空';
    try {
      await root.create(recursive: true);
      final target = File(
        path.join(
          root.path,
          '${DateTime.now().microsecondsSinceEpoch}.png',
        ),
      );
      await target.writeAsBytes(
        createPng(text, targetSize: targetSize),
        flush: true,
      );
      return target.uri.toString();
    } catch (_) {
      return 'toast://生成二维码文件失败';
    }
  }
}
