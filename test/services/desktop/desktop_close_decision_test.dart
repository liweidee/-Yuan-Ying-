import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/services/desktop/desktop_close_decision.dart';
import 'package:yuanying/services/desktop/desktop_tray_service.dart';

void main() {
  group('DesktopCloseDecision', () {
    test('开关开启且托盘可用时隐藏到托盘', () {
      expect(
        DesktopCloseDecision.decide(
          closeToTray: true,
          trayAvailable: true,
          exiting: false,
          windowVisible: true,
        ),
        DesktopCloseAction.hideToTray,
      );
    });

    test('开关关闭时正常退出', () {
      expect(
        DesktopCloseDecision.decide(
          closeToTray: false,
          trayAvailable: true,
          exiting: false,
          windowVisible: true,
        ),
        DesktopCloseAction.exitApp,
      );
    });

    test('托盘初始化失败时回退正常退出', () {
      expect(
        DesktopCloseDecision.decide(
          closeToTray: true,
          trayAvailable: false,
          exiting: false,
          windowVisible: true,
        ),
        DesktopCloseAction.exitApp,
      );
    });

    test('退出过程中不再隐藏', () {
      expect(
        DesktopCloseDecision.decide(
          closeToTray: true,
          trayAvailable: true,
          exiting: true,
          windowVisible: false,
        ),
        DesktopCloseAction.exitApp,
      );
    });

    test('窗口已经隐藏时忽略再次关闭', () {
      expect(
        DesktopCloseDecision.decide(
          closeToTray: true,
          trayAvailable: true,
          exiting: false,
          windowVisible: false,
        ),
        DesktopCloseAction.ignore,
      );
    });
  });

  test('托盘插件不可用时初始化安全失败且保持不可用', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final ready = await DesktopTrayService.instance.enable();
    expect(ready, isFalse);
    expect(DesktopTrayService.instance.available, isFalse);
    await DesktopTrayService.instance.disable();
  });
}
