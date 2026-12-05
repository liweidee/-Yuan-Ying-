import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/common/widgets/marquee.dart';
import 'package:yuanying/modules/web_tab/widgets/web_tab_topbar.dart';

void main() {
  Widget buildBar({
    required bool wallpaperActive,
    double topPadding = 0,
  }) {
    return MaterialApp(
      builder: (context, child) {
        final media = MediaQueryData.fromView(View.of(context));
        return MediaQuery(
          data: media.copyWith(
            padding: EdgeInsets.only(top: topPadding),
            viewPadding: EdgeInsets.only(top: topPadding),
          ),
          child: child!,
        );
      },
      home: Scaffold(
        body: WebTabTopBar(
          sourceName: '测试源',
          pageTitle: '测试页面',
          pageUrl: 'https://example.com',
          isLoading: false,
          progress: 0,
          onSwitchSource: () {},
          onReload: () {},
          onFullscreen: () {},
          onMenu: () {},
          wallpaperActive: wallpaperActive,
        ),
      ),
    );
  }

  testWidgets('wallpaper mode uses a full top glass bar', (tester) async {
    await tester.pumpWidget(buildBar(wallpaperActive: true));
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(MarqueeText), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
  });

  testWidgets('wallpaper mode reserves the status bar safe area', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildBar(wallpaperActive: true, topPadding: 44),
    );
    final size = tester.getSize(find.byType(WebTabTopBar));
    expect(size.height, greaterThan(80));
  });

  testWidgets('normal mode renders without a backdrop blur', (tester) async {
    await tester.pumpWidget(buildBar(wallpaperActive: false));
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
