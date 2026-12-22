import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_home_search_sheet.dart';

void main() {
  testWidgets('搜索弹窗分组栏固定两端并在全部分组选择后自动定位', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rules = [
      for (var index = 0; index < 8; index++)
        HikerRule(
          raw: {
            'title': '规则$index',
            'url': 'https://example.com/$index',
            'group': '分组$index',
            'searchFind': 'js:setResult([])',
          },
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showHikerHomeSearchSheet(
                  context: context,
                  rules: rules,
                ),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();

    final modeToggle = find.byKey(
      const ValueKey('hiker-home-search-mode-toggle'),
    );
    final allGroups = find.byKey(
      const ValueKey('hiker-home-search-all-groups'),
    );
    final groupScroll = find.byKey(
      const ValueKey('hiker-home-search-group-scroll'),
    );
    expect(modeToggle, findsOneWidget);
    expect(allGroups, findsOneWidget);
    expect(groupScroll, findsOneWidget);
    expect(
      find.descendant(
        of: allGroups,
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsOneWidget,
    );
    final submit = find.byKey(const ValueKey('hiker-home-search-submit'));
    final input = find.byKey(const ValueKey('hiker-home-search-input-frame'));
    final close = find.byKey(const ValueKey('hiker-home-search-close'));
    expect(tester.getSize(submit).height, tester.getSize(input).height);
    expect(tester.getSize(submit).height, 44);
    final inputSurface = find.descendant(
      of: input,
      matching: find.byType(InputDecorator),
    );
    final submitSurface = find.byKey(
      const ValueKey('hiker-home-search-submit-surface'),
    );
    final inputRect = tester.getRect(inputSurface);
    final submitRect = tester.getRect(submitSurface);
    // 输入框允许按自身自然高度绘制，但中心线必须与右侧按钮中心严格一致。
    expect(submitRect.center.dy, closeTo(inputRect.center.dy, 0.01));
    final hintRect = tester.getRect(
      find.descendant(
        of: inputSurface,
        matching: find.text('搜索影视、短剧、小说或工具'),
      ),
    );
    expect(hintRect.center.dy, closeTo(inputRect.center.dy, 3));
    await tester.enterText(
      find.byKey(const ValueKey('hiker-home-search-keyword')),
      '测试输入',
    );
    await tester.pump();
    final editableRect = tester.getRect(
      find.descendant(
        of: inputSurface,
        matching: find.byType(EditableText),
      ),
    );
    expect(editableRect.center.dy, closeTo(inputRect.center.dy, 3));
    expect(tester.getSize(close), const Size.square(44));
    expect(tester.getSize(modeToggle).height, 40);
    final allGroupTab = find.byKey(
      const ValueKey('hiker-home-search-group-all'),
    );
    expect(tester.getSize(allGroupTab).height, 38);
    expect(
      find.descendant(of: submit, matching: find.byIcon(Icons.search_rounded)),
      findsNothing,
    );
    final bottomSheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(
      (bottomSheet.shape as RoundedRectangleBorder).borderRadius,
      Style.mdRadius,
    );
    final sourceGrid = tester.widget<GridView>(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(GridView),
      ),
    );
    final sourceDelegate =
        sourceGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(sourceDelegate.crossAxisCount, 2);
    expect(sourceDelegate.mainAxisExtent, 52);
    final modeRect = tester.getRect(modeToggle);
    final allGroupsRect = tester.getRect(allGroups);
    final scrollRect = tester.getRect(groupScroll);
    expect(modeRect.right, lessThanOrEqualTo(scrollRect.left));
    expect(scrollRect.right, lessThanOrEqualTo(allGroupsRect.left));

    await tester.tap(allGroups);
    await tester.pumpAndSettle();
    expect(find.text('全部分组'), findsOneWidget);
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(
      (dialog.shape as RoundedRectangleBorder).borderRadius,
      Style.lgRadius,
    );
    final choiceSearch = find.byKey(const ValueKey('hiker-choice-search'));
    final dialogGrid = find.descendant(
      of: find.byType(Dialog),
      matching: find.byKey(const ValueKey('hiker-choice-grid')),
    );
    expect(choiceSearch, findsOneWidget);
    await tester.enterText(
      find.descendant(of: choiceSearch, matching: find.byType(TextField)),
      '分组7',
    );
    await tester.pump();
    expect(
      find.descendant(of: dialogGrid, matching: find.text('分组7')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialogGrid, matching: find.text('分组0')),
      findsNothing,
    );
    await tester.tap(
      find.descendant(
        of: dialogGrid,
        matching: find.text('分组7'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('全部分组'), findsNothing);
    expect(
      find.byKey(const ValueKey('hiker-home-search-rule-规则7')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hiker-home-search-rule-规则0')),
      findsNothing,
    );
    final selectedTab = find.byKey(
      const ValueKey('hiker-home-search-group-分组7'),
    );
    final selectedRect = tester.getRect(selectedTab);
    final updatedScrollRect = tester.getRect(groupScroll);
    expect(selectedRect.left, greaterThanOrEqualTo(updatedScrollRect.left - 1));
    expect(selectedRect.right, lessThanOrEqualTo(updatedScrollRect.right + 1));
    expect(tester.getRect(allGroups), allGroupsRect);

    await tester.tap(modeToggle);
    await tester.pump();
    expect(find.text('已选 8'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-home-search-rule-规则7')),
      findsOneWidget,
    );
  });

  testWidgets('搜索弹窗内超过 24 个分组仍使用中央弹窗、可滚动且不叠加底部面板', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rules = [
      for (var index = 0; index < 60; index++)
        HikerRule(
          raw: {
            'title': '规则$index',
            'url': 'https://example.com/$index',
            'group': '分组$index',
            'searchFind': 'js:setResult([])',
          },
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showHikerHomeSearchSheet(
                  context: context,
                  rules: rules,
                ),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('hiker-home-search-all-groups')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byKey(const ValueKey('hiker-choice-grid')),
      ),
      findsOneWidget,
    );
    final dialogGrid = find.descendant(
      of: find.byType(Dialog),
      matching: find.byKey(const ValueKey('hiker-choice-grid')),
    );
    final dialogGridScroll = find.descendant(
      of: dialogGrid,
      matching: find.byType(Scrollable),
    );
    final lastGroup = find.descendant(
      of: dialogGrid,
      matching: find.text('分组59'),
    );
    await tester.scrollUntilVisible(
      lastGroup,
      220,
      scrollable: dialogGridScroll,
    );
    await Scrollable.ensureVisible(
      tester.element(lastGroup),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      lastGroup,
    );
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hiker-home-search-rule-规则59')),
      findsOneWidget,
    );
  });
}
