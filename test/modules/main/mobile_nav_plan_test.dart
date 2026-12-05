import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

void main() {
  test('8 total entries fit without a more item', () {
    final plan = resolveMobileNavPlan(
      navigationBars: navigationBarDisplayOrder,
      selectedIndex: 2,
    );

    expect(plan.entries, hasLength(maxMobileNavSlots));
    expect(plan.entries.any((entry) => entry.isMore), isFalse);
    expect(plan.entries.last.type, NavigationBarType.setting);
    expect(plan.selectedDisplayIndex, 2);
  });

  test('overflow uses 6 tabs, more, then setting', () {
    final bars = <NavigationBarType>[
      ...navigationBarDisplayOrder.where(
        (type) => type != NavigationBarType.setting,
      ),
      NavigationBarType.home,
      NavigationBarType.setting,
    ];
    final plan = resolveMobileNavPlan(
      navigationBars: bars,
      selectedIndex: 0,
    );

    expect(plan.entries, hasLength(maxMobileNavSlots));
    expect(plan.entries[6].isMore, isTrue);
    expect(plan.entries.last.type, NavigationBarType.setting);
    expect(plan.overflowEntries, hasLength(2));
  });

  test('selected hidden entry highlights more', () {
    final bars = <NavigationBarType>[
      ...navigationBarDisplayOrder.where(
        (type) => type != NavigationBarType.setting,
      ),
      NavigationBarType.home,
      NavigationBarType.setting,
    ];
    final plan = resolveMobileNavPlan(
      navigationBars: bars,
      selectedIndex: 7,
    );

    expect(plan.entries[plan.selectedDisplayIndex].isMore, isTrue);
  });

  test('setting remains the last entry when selected', () {
    final plan = resolveMobileNavPlan(
      navigationBars: navigationBarDisplayOrder,
      selectedIndex: navigationBarDisplayOrder.length - 1,
    );

    expect(plan.entries.last.type, NavigationBarType.setting);
    expect(
      plan.selectedDisplayIndex,
      plan.entries.length - 1,
    );
  });

  test('configured 7 slots keep the last sorted entry visible', () {
    final plan = resolveMobileNavPlan(
      navigationBars: navigationBarDisplayOrder,
      selectedIndex: 0,
      maxSlots: 7,
    );

    expect(plan.entries, hasLength(7));
    expect(plan.entries[5].isMore, isTrue);
    expect(plan.entries.last.type, NavigationBarType.setting);
    expect(plan.overflowEntries, hasLength(2));
  });

  test('configured 5 slots reserve more and the last sorted entry', () {
    final plan = resolveMobileNavPlan(
      navigationBars: navigationBarDisplayOrder,
      selectedIndex: 0,
      maxSlots: 5,
    );

    expect(plan.entries, hasLength(5));
    expect(plan.entries[3].isMore, isTrue);
    expect(plan.entries.last.type, NavigationBarType.setting);
    expect(plan.overflowEntries, hasLength(4));
  });

  test('setting can be sorted before other entries', () {
    final bars = <NavigationBarType>[
      NavigationBarType.setting,
      ...navigationBarDisplayOrder.where(
        (type) => type != NavigationBarType.setting,
      ),
    ];
    final plan = resolveMobileNavPlan(
      navigationBars: bars,
      selectedIndex: 0,
    );

    expect(plan.entries.first.type, NavigationBarType.setting);
    expect(plan.selectedDisplayIndex, 0);
  });
}
