import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/common/widgets/adaptive_top_bar_surface.dart';

void main() {
  Widget probe({required bool wallpaperActive}) {
    return MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          viewPadding: EdgeInsets.only(top: 47),
        ),
        child: Scaffold(
          body: AdaptiveTopBarSurface(
            wallpaperActive: wallpaperActive,
            child: const SizedBox(
              key: ValueKey('top_bar_content'),
              height: 40,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('壁纸模式由顶部栏自己消费状态栏安全区', (tester) async {
    await tester.pumpWidget(probe(wallpaperActive: true));

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('top_bar_content'))).dy,
      51,
    );
  });

  testWidgets('普通模式保持实色顶部栏且不重复安全区', (tester) async {
    await tester.pumpWidget(probe(wallpaperActive: false));

    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('top_bar_content'))).dy,
      4,
    );
  });
}
