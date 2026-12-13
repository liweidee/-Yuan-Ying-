import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yuanying/core/routes/app_pages.dart';
import 'package:yuanying/modules/webview/views/webview_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows WebView 命名路由加载真实 URL 而不是 about:blank',
    (
      tester,
    ) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<!doctype html><html><head><title>WEBVIEW_REAL_URL</title></head>'
          '<body><h1>真实网页已加载</h1></body></html>',
        );
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/real-page';

      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('WEBVIEW_ROUTE_HOME')),
          builder: FlutterSmartDialog.init(),
          getPages: [
            GetPage(name: AppPages.webview, page: () => const WebviewPage()),
          ],
        ),
      );

      final open = Get.toNamed(
        AppPages.webview,
        arguments: {'url': url, 'title': '真实网页'},
      );
      await _pumpUntilFound(tester, find.text('WEBVIEW_REAL_URL'));
      expect(find.text('WEBVIEW_REAL_URL'), findsOneWidget);

      Get.back();
      await tester.pump();
      await tester.pump();
      await open;
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}
