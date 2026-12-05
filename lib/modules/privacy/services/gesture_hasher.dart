import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

abstract final class GestureHasher {
  static const int minPoints = 4;
  static const int maxPoints = 9;
  static const int currentHashVersion = 1;

  static String generateSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool isValidPattern(List<int> pattern) {
    if (pattern.length < minPoints || pattern.length > maxPoints) {
      return false;
    }
    if (pattern.any((dot) => dot < 0 || dot > maxPoints - 1)) {
      return false;
    }
    return pattern.toSet().length == pattern.length;
  }

  static String hashPattern(List<int> pattern, String salt) {
    final payload = 'v$currentHashVersion:$salt:${pattern.join('.')}:$salt';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static bool constantTimeEquals(String first, String second) {
    if (first.length != second.length) return false;
    var difference = 0;
    for (var index = 0; index < first.length; index++) {
      difference |= first.codeUnitAt(index) ^ second.codeUnitAt(index);
    }
    return difference == 0;
  }
}
