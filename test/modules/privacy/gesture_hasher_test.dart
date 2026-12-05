import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/privacy/services/gesture_hasher.dart';

void main() {
  test('手势规则拒绝少于四个点、越界点和重复点', () {
    expect(GestureHasher.isValidPattern(<int>[0, 1, 2]), isFalse);
    expect(GestureHasher.isValidPattern(<int>[0, 1, 2, 9]), isFalse);
    expect(GestureHasher.isValidPattern(<int>[0, 1, 1, 2]), isFalse);
    expect(GestureHasher.isValidPattern(<int>[0, 1, 2, 3]), isTrue);
  });

  test('相同手势和盐得到稳定哈希，换盐或换手势得到不同哈希', () {
    const salt = '0123456789abcdef0123456789abcdef';
    final first = GestureHasher.hashPattern(<int>[0, 1, 2, 5], salt);
    final repeated = GestureHasher.hashPattern(<int>[0, 1, 2, 5], salt);
    final otherPattern = GestureHasher.hashPattern(<int>[0, 1, 2, 6], salt);
    final otherSalt = GestureHasher.hashPattern(
      <int>[0, 1, 2, 5],
      'fedcba9876543210fedcba9876543210',
    );

    expect(first, repeated);
    expect(first, isNot(otherPattern));
    expect(first, isNot(otherSalt));
  });

  test('常量时间比较仅对相同字符串返回 true', () {
    expect(GestureHasher.constantTimeEquals('abc', 'abc'), isTrue);
    expect(GestureHasher.constantTimeEquals('abc', 'abd'), isFalse);
    expect(GestureHasher.constantTimeEquals('abc', 'ab'), isFalse);
  });
}
