import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Windows 二次启动按唯一窗口类恢复已有实例', () {
    final mainSource = File(
      p.join('windows', 'runner', 'main.cpp'),
    ).readAsStringSync();
    final windowSource = File(
      p.join('windows', 'runner', 'win32_window.cpp'),
    ).readAsStringSync();

    expect(
      windowSource,
      contains('YUANYING_FLUTTER_RUNNER_WIN32_WINDOW'),
    );
    expect(
      mainSource,
      contains(
        'FindWindow(L"YUANYING_FLUTTER_RUNNER_WIN32_WINDOW", nullptr)',
      ),
    );
    expect(mainSource, contains('ShowWindow(hwnd, SW_RESTORE)'));
    expect(mainSource, contains('SetForegroundWindow(hwnd)'));
  });

  test('Windows 托盘图标存在并已声明为 Windows 资源', () {
    final icon = File(
      p.join('assets', 'images', 'logo', 'ico', 'app_icon.ico'),
    );
    final pubspec = File('pubspec.yaml').readAsStringSync();

    expect(icon.existsSync(), isTrue);
    expect(icon.lengthSync(), greaterThan(0));
    expect(pubspec, contains('path: assets/images/logo/ico/'));
    expect(pubspec, contains('platforms: [windows]'));
  });
}
