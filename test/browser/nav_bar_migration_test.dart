import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

void main() {
  test('默认顺序把浏览放在 Web 后', () {
    final order = resolveNavigationBarOrder(
      savedSort: null,
      seenIndices: null,
    );
    expect(
      order,
      [
        NavigationBarType.home,
        NavigationBarType.live,
        NavigationBarType.web,
        NavigationBarType.browser,
        NavigationBarType.localFile,
        NavigationBarType.download,
        NavigationBarType.lab,
        NavigationBarType.setting,
      ],
    );
  });

  test('旧用户排序保留，并补入浏览', () {
    final legacy = [
      NavigationBarType.home,
      NavigationBarType.web,
      NavigationBarType.live,
      NavigationBarType.setting,
      NavigationBarType.localFile,
      NavigationBarType.download,
      NavigationBarType.lab,
    ];
    final order = resolveNavigationBarOrder(
      savedSort: legacy.map((e) => e.index).toList(),
      seenIndices: legacy.map((e) => e.index).toSet(),
    );
    expect(order.take(4), [
      NavigationBarType.home,
      NavigationBarType.web,
      NavigationBarType.browser,
      NavigationBarType.live,
    ]);
  });

  test('没有 seen 快照的旧用户也会得到浏览入口', () {
    final legacy = [
      NavigationBarType.home,
      NavigationBarType.live,
      NavigationBarType.web,
      NavigationBarType.localFile,
      NavigationBarType.download,
      NavigationBarType.lab,
      NavigationBarType.setting,
    ];
    final order = resolveNavigationBarOrder(
      savedSort: legacy.map((e) => e.index).toList(),
      seenIndices: null,
    );
    expect(order, contains(NavigationBarType.browser));
  });

  test('用户主动隐藏浏览后不会被自动补回', () {
    final visible = [
      NavigationBarType.home,
      NavigationBarType.live,
      NavigationBarType.web,
      NavigationBarType.localFile,
      NavigationBarType.download,
      NavigationBarType.lab,
      NavigationBarType.setting,
    ];
    final seen = NavigationBarType.values.map((e) => e.index).toSet();
    final order = resolveNavigationBarOrder(
      savedSort: visible.map((e) => e.index).toList(),
      seenIndices: seen,
    );
    expect(order, isNot(contains(NavigationBarType.browser)));
  });

  test('脏数据中的重复下标只保留一次', () {
    final order = resolveNavigationBarOrder(
      savedSort: [0, 0, 2, 2, 7],
      seenIndices: NavigationBarType.values.map((e) => e.index).toSet(),
    );
    expect(order.toSet().length, order.length);
    expect(order, [
      NavigationBarType.home,
      NavigationBarType.web,
      NavigationBarType.browser,
    ]);
  });
}
