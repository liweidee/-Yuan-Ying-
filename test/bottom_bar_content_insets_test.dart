import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/common/widgets/bottom_bar_content_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';

void main() {
  testWidgets('scope resolves through a nested Scaffold', (tester) async {
    double? resolvedInset;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: const SizedBox(height: 70),
          body: BottomBarContentInsets(
            style: NavigationBarStyle.capsule,
            child: Builder(
              builder: (context) {
                resolvedInset = BottomBarContentInsets.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    expect(resolvedInset, NavigationBarStyle.capsule.baseHeight);
  });

  testWidgets('list content receives the bottom bar inset', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: const SizedBox(height: 70),
          body: BottomBarContentInsets(
            style: NavigationBarStyle.capsule,
            child: Builder(
              builder: (context) => Scaffold(
                body: Builder(
                  builder: (context) => ListView(
                    padding: BottomBarContentInsets.addToPadding(
                      context,
                      EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(
      (listView.padding! as EdgeInsets).bottom,
      NavigationBarStyle.capsule.baseHeight + Style.bottomContentSpacing,
    );
  });

  testWidgets('last item can scroll above an extended bottom bar',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: const SizedBox(
            key: ValueKey('bottom-bar'),
            height: 70,
          ),
          body: BottomBarContentInsets(
            style: NavigationBarStyle.capsule,
            child: Builder(
              builder: (context) => ListView.builder(
                padding: BottomBarContentInsets.addToPadding(
                  context,
                  EdgeInsets.zero,
                ),
                itemExtent: 100,
                itemCount: 20,
                itemBuilder: (context, index) => SizedBox(
                  key: ValueKey('item-$index'),
                  height: 100,
                  child: Text('item $index'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byType(ListView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();

    final bottomBarTop =
        tester.getTopLeft(find.byKey(const ValueKey('bottom-bar'))).dy;
    final lastItemBottom =
        tester.getBottomRight(find.byKey(const ValueKey('item-19'))).dy;
    expect(lastItemBottom, lessThanOrEqualTo(bottomBarTop));
  });
}
