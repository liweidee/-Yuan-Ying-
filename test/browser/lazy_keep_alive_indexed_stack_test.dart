import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/common/widgets/lazy_keep_alive_indexed_stack.dart';

void main() {
  testWidgets('访问过的页面在切换后保留状态', (tester) async {
    var index = 0;

    Widget buildStack() {
      return MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: LazyKeepAliveIndexedStack(
                index: index,
                persistentKeys: {const ValueKey('a')},
                children: const [
                  _CounterPage(key: ValueKey('a')),
                  _CounterPage(key: ValueKey('b')),
                  _CounterPage(key: ValueKey('c')),
                ],
              ),
              bottomNavigationBar: Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Expanded(
                      child: TextButton(
                        onPressed: () => setState(() => index = i),
                        child: Text('tab$i'),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
    }

    await tester.pumpWidget(buildStack());
    await tester.tap(find.text('tab0'));
    await tester.pump();
    await tester.tap(find.text('increment'));
    await tester.pump();
    expect(find.text('count:1'), findsOneWidget);

    await tester.tap(find.text('tab1'));
    await tester.pump();
    expect(find.text('count:0'), findsOneWidget);

    await tester.tap(find.text('tab0'));
    await tester.pump();
    expect(find.text('count:1'), findsOneWidget);
  });

  testWidgets('非持久页面离开后仍按原行为重新创建', (tester) async {
    var index = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: LazyKeepAliveIndexedStack(
                index: index,
                persistentKeys: {const ValueKey('a')},
                children: const [
                  _CounterPage(key: ValueKey('a')),
                  _CounterPage(key: ValueKey('b')),
                ],
              ),
              bottomNavigationBar: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => index = 0),
                    child: const Text('a'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => index = 1),
                    child: const Text('b'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('increment'));
    await tester.pump();
    expect(find.text('count:1'), findsOneWidget);

    await tester.tap(find.text('a'));
    await tester.pump();
    await tester.tap(find.text('increment'));
    await tester.pump();

    await tester.tap(find.text('b'));
    await tester.pump();
    expect(find.text('count:0'), findsOneWidget);
  });
}

class _CounterPage extends StatefulWidget {
  const _CounterPage({super.key});

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text('count:$count'),
        TextButton(
          onPressed: () => setState(() => count++),
          child: const Text('increment'),
        ),
      ],
    );
  }
}
