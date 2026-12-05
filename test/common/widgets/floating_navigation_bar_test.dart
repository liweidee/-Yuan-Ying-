import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/common/widgets/floating_navigation_bar.dart';

void main() {
  Widget buildBar({bool glassEffect = true}) {
    return MaterialApp(
      home: Scaffold(
        bottomNavigationBar: FloatingNavigationBar(
          glassEffect: glassEffect,
          destinations: List.generate(
            12,
            (index) => FloatingNavigationDestination(
              icon: const Icon(Icons.apps_outlined),
              label: '入口$index',
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('floating navigation uses clipped glass by default', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar());

    final bar = find.byType(FloatingNavigationBar);
    expect(
      find.descendant(of: bar, matching: find.byType(ClipPath)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
  });

  testWidgets('floating navigation can explicitly disable glass', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar(glassEffect: false));

    expect(find.byType(BackdropFilter), findsNothing);
  });
}
