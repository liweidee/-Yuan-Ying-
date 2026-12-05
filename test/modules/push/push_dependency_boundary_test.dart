import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('首页推送与手机推送保持依赖隔离', () {
    final homePush = File(
      p.join('lib', 'modules', 'push', 'views', 'push_dialog.dart'),
    ).readAsStringSync();
    final homePage = File(
      p.join('lib', 'modules', 'home', 'views', 'home_page.dart'),
    ).readAsStringSync();
    final phoneInbox = File(
      p.join('lib', 'modules', 'push', 'services', 'phone_push_inbox.dart'),
    ).readAsStringSync();

    expect(homePush, isNot(contains('phone_push_')));
    expect(homePush, isNot(contains('PhonePush')));
    expect(homePage, isNot(contains('phone_push_')));
    expect(phoneInbox, isNot(contains('push_dialog.dart')));
  });
}
